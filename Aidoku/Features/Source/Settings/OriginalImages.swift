import Foundation

/// Follows the website's "Download original" redirect. The session goes only to the gallery host,
/// never to the image server it points to.
actor OriginalImages {
    static let shared = OriginalImages()

    /// Tells the source that this app can resolve originals safely.
    static let supportKey = FavoriteSite.source + ".originalResolver"
    private static let standardHeader = "X-Aidoku-Standard-Image"

    private struct Entry {
        let date: Date
        let task: Task<(request: URLRequest, original: Bool), Never>
    }

    private var entries: [String: Entry] = [:]

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 25
        return URLSession(configuration: config, delegate: FavoriteRedirectPolicy(), delegateQueue: nil)
    }()

    /// Each visit to an original's link uses the account's image quota, so preloading
    /// and showing a page share one visit.
    func request(for page: URL, make: @escaping @Sendable () async -> URLRequest) async -> URLRequest {
        entries = entries.filter { $0.value.date.timeIntervalSinceNow > -300 }
        let settings = UserDefaults.standard
        let key = [
            page.absoluteString,
            settings.string(forKey: FavoriteSite.source + ".domain") ?? "",
            settings.string(forKey: FavoriteSite.source + ".imageQuality") ?? ""
        ].joined(separator: " ")
        if let entry = entries[key] { return await entry.task.value.request }
        let task = Task { await Self.resolve(await make()) }
        entries[key] = Entry(date: Date(), task: task)
        let result = await task.value
        if !result.original { entries[key] = nil }
        return result.request
    }

    static func resolve(_ prepared: URLRequest) async -> (request: URLRequest, original: Bool) {
        guard let standard = prepared.value(forHTTPHeaderField: standardHeader) else { return (prepared, false) }
        var request = prepared
        request.setValue(nil, forHTTPHeaderField: standardHeader)
        request.httpShouldHandleCookies = false
        guard let standardURL = URL(string: standard) else { return (request, false) }
        let fallback = plain(standardURL, like: request)
        guard OriginalLink.isGallery(request.url) else { return (fallback, false) }
        let finish = ActivityLog.begin("Reader · original image link")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            bytes.task.cancel()
            guard let http = response as? HTTPURLResponse else {
                finish("no answer, using the standard image")
                return (fallback, false)
            }
            let location = http.value(forHTTPHeaderField: "Location")
            if let target = OriginalLink.target(status: http.statusCode, location: location, from: request.url) {
                finish("found")
                return (plain(target, like: request), true)
            }
            if http.statusCode == 200, http.mimeType?.lowercased().hasPrefix("image/") == true {
                finish("found")
                return (request, true)
            }
            finish("refused (HTTP \(http.statusCode)), using the standard image")
        } catch {
            finish("failed, using the standard image")
        }
        return (fallback, false)
    }

    private static func plain(_ url: URL, like request: URLRequest) -> URLRequest {
        var result = URLRequest(url: url)
        result.httpShouldHandleCookies = false
        for field in ["User-Agent", "Referer"] {
            result.setValue(request.value(forHTTPHeaderField: field), forHTTPHeaderField: field)
        }
        return result
    }
}
