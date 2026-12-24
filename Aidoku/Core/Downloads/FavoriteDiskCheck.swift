import Foundation
import ZIPFoundation

extension DownloadManager {
    // Inspect the latest completed chapter without trusting the queue or its cache.
    func favoriteDiskCheck() -> String {
        let root = Self.directory.appendingSafePathComponent(FavoriteSite.source)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        func children(_ folder: URL) throws -> [URL] {
            try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                       options: [.skipsHiddenFiles])
                .filter { (try? $0.resourceValues(forKeys: keys).isSymbolicLink) == false }
        }
        guard FileManager.default.fileExists(atPath: root.path) else { return "No source download folder." }
        var count = 0
        var newest: (url: URL, date: Date)?
        do {
            for series in try children(root) where series.hasDirectoryPath {
                for item in try children(series) where item.hasDirectoryPath || item.pathExtension == "cbz" {
                    count += 1
                    let date = try item.resourceValues(forKeys: keys).contentModificationDate ?? .distantPast
                    if date >= (newest?.date ?? .distantPast) { newest = (item, date) }
                }
            }
            guard let url = newest?.url else { return "No completed chapters found." }
            let format = url.hasDirectoryPath ? "folder" : "CBZ"
            let prefix = "\(count) saved · newest \(format)"
            let maxBytes = 32 * 1024 * 1024
            let pageCount: Int
            var sample = Data()
            if url.hasDirectoryPath {
                let pages = try children(url).filter {
                    LocalFileManager.allowedImageExtensions.contains($0.pathExtension.lowercased())
                }.sorted { $0.lastPathComponent < $1.lastPathComponent }
                pageCount = pages.count
                guard let first = pages.first else { return prefix + " · no image files" }
                guard let size = try first.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxBytes else {
                    return prefix + " · first image too large to test"
                }
                sample = try Data(contentsOf: first, options: .mappedIfSafe)
            } else {
                let archive = try Archive(url: url, accessMode: .read)
                let pages = archive.filter {
                    LocalFileManager.allowedImageExtensions.contains(($0.path as NSString).pathExtension.lowercased())
                }.sorted { $0.path < $1.path }
                pageCount = pages.count
                guard let first = pages.first else { return prefix + " · no image entries" }
                guard first.uncompressedSize <= UInt64(maxBytes) else {
                    return prefix + " · first image too large to test"
                }
                _ = try archive.extract(first, consumer: { chunk in
                    guard chunk.count <= maxBytes - sample.count else { throw FavoriteIssue.invalid }
                    sample.append(chunk)
                })
            }
            return prefix + " · \(pageCount) images · first " + FavoriteImageProbe.decode(sample)
        } catch {
            return "Could not read the local download. Check Settings → Downloads."
        }
    }
}
