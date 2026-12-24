import AidokuRunner
import UIKit

/// Only the Ex thumbnail host uses this path. Gallery pages and other sources keep their own loaders.
@MainActor
final class FavoriteCoverLoader {
    static let shared = FavoriteCoverLoader()
    private let cache = NSCache<NSURL, UIImage>()
    private var hits = 0
    private var decoded = 0
    private var failures = 0
    private var lastFailure = ""

    private init() {
        cache.totalCostLimit = 24 * 1024 * 1024
        cache.countLimit = 90
    }

    static func handles(_ url: URL, source: AidokuRunner.Source?) -> Bool {
        source?.key == FavoriteSite.source && url.scheme == "https" &&
            url.host?.lowercased() == "s.exhentai.org" && url.user == nil && url.password == nil
    }

    func summary() -> String {
        let counts = "\(decoded) decoded · \(hits) cached · \(failures) failed"
        return lastFailure.isEmpty ? counts : counts + "\nLast cover issue · " + lastFailure
    }

    func load(_ url: URL, source: AidokuRunner.Source) async -> UIImage? {
        guard Self.handles(url, source: source) else { return nil }
        if let cached = cache.object(forKey: url as NSURL) {
            hits += 1
            return cached
        }
        let request = await source.getModifiedImageRequest(url: url, context: nil)
        guard !Task.isCancelled, request.url == url else { return nil }
        let result = await FavoriteImageProbe.thumbnail(request)
        guard !Task.isCancelled else { return nil }
        guard let raster = result.image else {
            failures += 1
            lastFailure = result.message
            return nil
        }
        let image = UIImage(cgImage: raster)
        cache.setObject(image, forKey: url as NSURL, cost: raster.bytesPerRow * raster.height)
        decoded += 1
        return image
    }
}
