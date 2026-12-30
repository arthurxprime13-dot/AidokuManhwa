import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

/// Doubles small covers with the built-in Real-CUGAN model, one at a time, and keeps the results on disk.
actor CoverSharpener {
    static let shared = CoverSharpener(
        folder: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GalleryCovers", isDirectory: true)
    )
    /// About 100 MB of covers.
    private static let limit = 1000

    struct Cover: @unchecked Sendable {
        let image: CGImage
        var ms = 0
    }

    private let folder: URL
    private var model: MultiArrayModel?
    private var unavailable = false
    private var trimmed = false

    init(folder: URL) {
        self.folder = folder
    }

    /// Returns nil when the view that asked is gone, or when the model can't run here.
    func sharpen(_ cover: Cover) -> Cover? {
        guard !unavailable, !Task.isCancelled else { return nil }
        if model == nil {
            model = try? ModelManager.makeCoverModel()
            unavailable = model == nil
        }
        guard let model, !Task.isCancelled else { return nil }
        let start = ProcessInfo.processInfo.systemUptime
        // Best Quality's overlap, whatever the reader uses, so no seam shows.
        let overlap = StripPlan(height: cover.image.height, best: true).overlap
        guard let image = autoreleasepool(invoking: { model.processStrip(cover.image, overlap: overlap) }) else { return nil }
        return Cover(image: image, ms: Int((ProcessInfo.processInfo.systemUptime - start) * 1000))
    }

    /// A cover from an earlier visit, already decoded.
    nonisolated func saved(_ url: URL) async -> Cover? {
        let file = path(for: url)
        return await Task.detached(priority: .userInitiated) { () -> Cover? in
            let options = [kCGImageSourceShouldCache: true, kCGImageSourceShouldCacheImmediately: true] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, options) else { return nil }
            return Cover(image: image)
        }.value
    }

    func save(_ cover: Cover, for url: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if !trimmed {
            trimmed = true
            trim()
        }
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(output, cover.image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { return }
        try? (data as Data).write(to: path(for: url), options: .atomic)
    }

    func clear() {
        try? FileManager.default.removeItem(at: folder)
    }

    // E-Hentai and ExHentai serve the same cover from different hosts, so only the path counts.
    private nonisolated func path(for url: URL) -> URL {
        let name = SHA256.hash(data: Data(url.path.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".jpg")
    }

    private func trim() {
        let key = URLResourceKey.contentModificationDateKey
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [key])) ?? []
        guard files.count > Self.limit else { return }
        let dated = files.map { file in
            (file: file, date: (try? file.resourceValues(forKeys: [key]))?.contentModificationDate ?? .distantPast)
        }
        for old in dated.sorted(by: { $0.date > $1.date }).dropFirst(Self.limit * 3 / 4) {
            try? FileManager.default.removeItem(at: old.file)
        }
    }
}
