import Foundation
import ImageIO

enum FavoriteImageProbe {
    static func decode(_ data: Data) -> String {
        guard !data.isEmpty else { return "empty file" }
        guard let image = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int else { return "unrecognized image data" }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard CGImageSourceCreateThumbnailAtIndex(image, 0, options as CFDictionary) != nil else {
            return "image decode failed"
        }
        let label = min(width, height) < 16 ? "tiny image" : "decoded"
        return "\(label) \(width)×\(height)"
    }

    static func target(_ url: URL) -> String {
        switch url.host?.lowercased() {
        case "exhentai.org", "e-hentai.org": return "gallery host"
        case "s.exhentai.org": return "Ex thumbnail host"
        case "ehgt.org": return "thumbnail host"
        default: return "image host"
        }
    }

    // Use an uncached request prepared by the source. Report no identifiers or response text.
    static func run(_ prepared: URLRequest) async -> String {
        guard let url = prepared.url, url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, (prepared.httpMethod ?? "GET") == "GET" else {
            return "No usable HTTPS image request."
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config, delegate: FavoriteRedirectPolicy(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = prepared
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.httpShouldHandleCookies = false
        if !["exhentai.org", "e-hentai.org"].contains(url.host?.lowercased() ?? "") {
            request.setValue(nil, forHTTPHeaderField: "Cookie")
            request.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        let start = ProcessInfo.processInfo.systemUptime
        func timed(_ result: String) -> String {
            let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            return "\(target(url)) · \(result) · \(ms) ms"
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return timed("No HTTP response") }
            let status = "HTTP \(http.statusCode)"
            guard (200..<300).contains(http.statusCode) else {
                return timed((300..<400).contains(http.statusCode) ? "\(status) redirect" : status)
            }
            let kind: String
            switch http.mimeType?.lowercased() {
            case "text/html": kind = "HTML"
            case "application/json": kind = "JSON"
            case "image/webp": kind = "WebP"
            case "image/jpeg": kind = "JPEG"
            case "image/avif": kind = "AVIF"
            case "image/png": kind = "PNG"
            case "image/gif": kind = "GIF"
            default: kind = "other"
            }
            return timed("\(status) · \(kind) · \(data.count) bytes · \(decode(data))")
        } catch let error as URLError {
            return timed(FavoriteSite.networkMessage(error.code) + " (\(error.code.rawValue))")
        } catch {
            return timed("Request failed")
        }
    }
}
