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

    static func readerIssue(_ text: String) -> String {
        let stages = ["Gallery index", "Gallery pagination", "Viewer lookup", "Image lookup"]
        let stage = stages.first(where: { text.hasPrefix($0) }) ?? "Page list"
        let reasons = ["No viewer links", "No usable viewer URLs", "Page navigation repeated",
                       "Gallery unavailable", "Unexpected gallery layout", "No pages found",
                       "Missing image link", "Image instead of HTML", "Sign-in required",
                       "Could not read HTML", "Unexpected page", "Connection failed"]
        if let reason = reasons.first(where: { text.localizedCaseInsensitiveContains($0) }) {
            return stage + " · " + reason
        }
        if let match = text.range(of: #"HTTP [1-5][0-9]{2}\b"#, options: .regularExpression) {
            return stage + " · " + String(text[match])
        }
        return stage + " · Source returned an unrecognized error."
    }

    struct Result: @unchecked Sendable {
        let message: String
        let image: CGImage?
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 30
        config.httpMaximumConnectionsPerHost = 3
        return URLSession(configuration: config, delegate: FavoriteRedirectPolicy(), delegateQueue: nil)
    }()

    static func run(_ prepared: URLRequest) async -> String {
        await fetch(prepared, makeThumbnail: false).message
    }

    static func thumbnail(_ prepared: URLRequest) async -> Result {
        await fetch(prepared, makeThumbnail: true)
    }

    static func previewSheet(_ prepared: URLRequest) async -> Result {
        await fetch(prepared, makeThumbnail: true, sprite: true)
    }

    // The grid and diagnostics use the same session, request handling and ImageIO decoder.
    private static func fetch(_ prepared: URLRequest, makeThumbnail: Bool, sprite: Bool = false) async -> Result {
        guard let url = prepared.url, url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, (prepared.httpMethod ?? "GET") == "GET" else {
            return Result(message: "No usable HTTPS image request.", image: nil)
        }
        var request = prepared
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.httpShouldHandleCookies = false
        if !["exhentai.org", "e-hentai.org"].contains(url.host?.lowercased() ?? "") {
            request.setValue(nil, forHTTPHeaderField: "Cookie")
            request.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        let start = ProcessInfo.processInfo.systemUptime
        func timed(_ result: String, image: CGImage? = nil) -> Result {
            let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            return Result(message: "\(target(url)) · \(result) · \(ms) ms", image: image)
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
            let label = "\(status) · \(kind) · \(data.count) bytes"
            if makeThumbnail {
                if sprite {
                    guard data.count <= 12_000_000,
                          let src = CGImageSourceCreateWithData(data as CFData, nil),
                          let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                          let width = info[kCGImagePropertyPixelWidth] as? Int,
                          let height = info[kCGImagePropertyPixelHeight] as? Int,
                          (16...32768).contains(width), (16...32768).contains(height),
                          width * height <= 8_000_000,
                          let raster = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return timed("Invalid preview sheet") }
                    return timed(label, image: raster)
                }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 768,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let raster = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                      min(raster.width, raster.height) >= 16 else { return timed(label + " · " + decode(data)) }
                return timed(label + " · decoded \(raster.width)×\(raster.height)", image: raster)
            }
            return timed(label + " · " + decode(data))
        } catch let error as URLError {
            return timed(FavoriteSite.networkMessage(error.code) + " (\(error.code.rawValue))")
        } catch {
            return timed("Request failed")
        }
    }
}
