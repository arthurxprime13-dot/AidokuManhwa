import AidokuRunner
import Nuke
import SwiftUI
import UIKit

/// Loads gallery covers and sharpens them. Gallery pages and other sources keep their own loaders.
@MainActor
final class FavoriteCoverLoader {
    static let shared = FavoriteCoverLoader()
    private let cache = NSCache<NSURL, UIImage>()
    private var hits = 0
    private var decoded = 0
    private var sharpened = 0
    private var sharpenTime = 0
    private var failures = 0
    private var lastFailure = ""

    private init() {
        cache.totalCostLimit = 80 * 1024 * 1024
        cache.countLimit = 150
    }

    static let sharpenKey = "Gallery.sharpCovers"
    static var sharpens: Bool {
        UserDefaults.standard.object(forKey: sharpenKey) as? Bool ?? true
    }

    static func setSharpens(_ on: Bool) {
        shared.cache.removeAllObjects()
        UserDefaults.standard.set(on, forKey: sharpenKey)
    }

    /// Whether this is one of the website's covers, which are at most 250 pixels wide.
    static func owns(_ url: URL, source: AidokuRunner.Source?) -> Bool {
        guard source?.key == FavoriteSite.source, url.scheme == "https", url.user == nil, url.password == nil,
              let host = url.host?.lowercased() else { return false }
        return host == "s.exhentai.org" || host == "ehgt.org" || host.hasSuffix(".ehgt.org")
    }

    /// Only the Ex thumbnail host needs the separate session.
    static func handles(_ url: URL, source: AidokuRunner.Source?) -> Bool {
        owns(url, source: source) && url.host?.lowercased() == "s.exhentai.org"
    }

    func summary() -> String {
        var counts = "\(decoded) decoded · \(hits) cached · \(failures) failed"
        if sharpened > 0 { counts += "\n\(sharpened) sharpened · \(sharpenTime / sharpened) ms each" }
        return lastFailure.isEmpty ? counts : counts + "\nLast cover issue · " + lastFailure
    }

    /// A cover that's still in memory, so a view coming back on screen doesn't start empty.
    func cached(_ url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    /// The sharpened cover if there is one, or the website's.
    func load(_ url: URL, source: AidokuRunner.Source) async -> UIImage? {
        guard Self.owns(url, source: source) else { return nil }
        if let cached = self.cached(url) {
            hits += 1
            return cached
        }
        if let saved = await savedSharp(url) { return saved }
        guard !Task.isCancelled else { return nil }
        let request = await source.getModifiedImageRequest(url: url, context: nil)
        guard !Task.isCancelled, request.url == url else { return nil }
        guard let image = await fetch(request, separate: Self.handles(url, source: source)) else { return nil }
        remember(image, for: url)
        decoded += 1
        return image
    }

    /// A sharpened cover from an earlier visit.
    func savedSharp(_ url: URL) async -> UIImage? {
        guard Self.sharpens, let saved = await CoverSharpener.shared.saved(url) else { return nil }
        let image = UIImage(cgImage: saved.image)
        remember(image, for: url)
        hits += 1
        return image
    }

    /// The same cover at twice the size, or nil when it's sharp already or can't be sharpened.
    func sharpen(_ image: UIImage, url: URL) async -> UIImage? {
        guard Self.sharpens, let raster = image.cgImage, raster.width <= 320, raster.height <= 480 else { return nil }
        guard let output = await CoverSharpener.shared.sharpen(.init(image: raster)), Self.sharpens else { return nil }
        ActivityLog.note("Cover · sharpened \(raster.width)×\(raster.height) · \(output.ms) ms")
        sharpened += 1
        sharpenTime += output.ms
        let sharp = UIImage(cgImage: output.image)
        remember(sharp, for: url)
        Task.detached(priority: .utility) {
            await CoverSharpener.shared.save(output, for: url)
        }
        return sharp
    }

    func clear() async {
        cache.removeAllObjects()
        await CoverSharpener.shared.clear()
    }

    private func fetch(_ request: URLRequest, separate: Bool) async -> UIImage? {
        guard separate else {
            return try? await ImagePipeline.shared.image(for: ImageRequest(urlRequest: request))
        }
        let result = await FavoriteImageProbe.thumbnail(request)
        guard !Task.isCancelled else { return nil }
        guard let raster = result.image else {
            failures += 1
            lastFailure = result.message
            return nil
        }
        return UIImage(cgImage: raster)
    }

    private func remember(_ image: UIImage, for url: URL) {
        let cost = image.cgImage.map { $0.width * $0.height * 4 } ?? 0
        cache.setObject(image, forKey: url as NSURL, cost: cost)
    }
}

/// A gallery cover that shows the website's image first and swaps in the sharpened one.
struct FavoriteCoverImage: View {
    let source: AidokuRunner.Source
    let url: URL
    let width: CGFloat?
    let height: CGFloat?
    let contentMode: ContentMode
    let placeholder: String

    @State private var image: UIImage?
    @State private var shown: URL?
    @AppStorage(FavoriteCoverLoader.sharpenKey) private var sharpens = true

    private struct Request: Hashable {
        let url: URL
        let sharp: Bool
    }

    // The website's covers are already sharp enough for the small rows elsewhere.
    private var needsSharp: Bool { (width ?? .infinity) >= 90 }

    var body: some View {
        let current = shown == url ? image : FavoriteCoverLoader.shared.cached(url)
        Group {
            if contentMode == .fill {
                Color.clear.overlay { filled(current) }
            } else {
                (current.map { Image(uiImage: $0) } ?? Image(placeholder)).resizable().aspectRatio(contentMode: .fit)
            }
        }
        .frame(width: width, height: height)
        .task(id: Request(url: url, sharp: sharpens)) {
            let loader = FavoriteCoverLoader.shared
            guard let first = await loader.load(url, source: source), !Task.isCancelled else { return }
            image = first
            shown = url
            guard needsSharp, let sharp = await loader.sharpen(first, url: url), !Task.isCancelled else { return }
            image = sharp
        }
    }

    @ViewBuilder private func filled(_ image: UIImage?) -> some View {
        if let image, image.size.width > image.size.height {
            // A wide cover would lose its sides and get blown up, so all of it is shown.
            ZStack {
                Color(uiColor: .secondarySystemFill)
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
            }
        } else {
            (image.map { Image(uiImage: $0) } ?? Image(placeholder)).resizable().aspectRatio(contentMode: .fill)
        }
    }
}
