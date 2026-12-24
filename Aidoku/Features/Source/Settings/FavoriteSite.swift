import Foundation
import CryptoKit
import SwiftSoup

final class FavoriteRedirectPolicy: NSObject, URLSessionTaskDelegate {
    // A login redirect, a challenge, or a changed host is never an empty collection.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct FavoriteSite {
    static let source = "multi.ehentai"
    let origin: String
    let owner: String
    private let cookie: String
    private let client: URLSession

    // Return only fixed messages. Neither server text nor request details may enter a report.
    enum Check: String {
        case connected = "Favorites recognized (HTTP 200)."
        case signIn = "The site requested sign-in."
        case redirected = "The site redirected the request."
        case limited = "Too many requests. Wait before retrying."
        case denied = "Access refused by the website."
        case image = "An image was returned instead of Favorites."
        case verification = "The website requested browser verification."
        case empty = "The server sent an empty response."
        case layout = "The page did not contain the expected favorites categories."
        case server = "Website error."
        case other = "Unexpected response."
    }

    static func classify(status: Int, mime: String?, data: Data) -> Check {
        if status == 429 { return .limited }
        if (300..<400).contains(status) { return .redirected }
        if status == 401 { return .signIn }
        if status == 403 { return .denied }
        if status >= 500 { return .server }
        guard status == 200 else { return .other }
        guard !data.isEmpty else { return .empty }
        if mime?.lowercased().hasPrefix("image/") == true { return .image }
        guard let html = String(data: data, encoding: .utf8),
              let doc = try? SwiftSoup.parse(html) else { return .other }
        if (try? categories(doc)) != nil { return .connected }
        if html.contains("cf-chl-") || html.contains("challenge-platform") { return .verification }
        if html.localizedCaseInsensitiveContains("you must be logged in") ||
            (try? doc.select("input[type=password]").first()) != nil { return .signIn }
        return .layout
    }

    static func networkMessage(_ code: URLError.Code) -> String {
        switch code {
        case .timedOut: return "Request timed out."
        case .cannotFindHost, .dnsLookupFailed: return "DNS could not resolve the website."
        case .notConnectedToInternet, .dataNotAllowed: return "Network unavailable for Aidoku."
        case .cannotConnectToHost, .networkConnectionLost: return "Could not maintain a connection."
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot: return "Secure connection failed."
        default: return "Network request failed."
        }
    }

    func checkConnection() async -> (ok: Bool, message: String) {
        do {
            let (data, response) = try await fetch("/favorites.php?favcat=all")
            let check = Self.classify(status: response.statusCode, mime: response.mimeType, data: data)
            let prefix = check == .connected ? "" : "HTTP \(response.statusCode). "
            return (check == .connected, prefix + check.rawValue)
        } catch let error as URLError {
            return (false, Self.networkMessage(error.code) + " (\(error.code.rawValue))")
        } catch {
            return (false, "No HTTP response.")
        }
    }

    init(allowPublicGallery: Bool = false) throws {
        func setting(_ name: String) -> String {
            UserDefaults.standard.string(forKey: "\(Self.source).\(name)")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        let domain = setting("domain").isEmpty ? "e-hentai.org" : setting("domain")
        let member = setting("ipb_member_id")
        let pass = setting("ipb_pass_hash")
        let extra = setting("igneous")
        let guest = allowPublicGallery && domain == "e-hentai.org" && member.isEmpty && pass.isEmpty
        guard ["e-hentai.org", "exhentai.org"].contains(domain), guest || (!member.isEmpty && !pass.isEmpty),
              member.allSatisfy({ $0.isASCII && $0.isNumber }),
              [pass, domain == "exhentai.org" ? extra : ""].allSatisfy({ value in
                  !value.hasPrefix("ipb_pass_hash=") && !value.hasPrefix("igneous=") &&
                  value.utf8.allSatisfy { (33...126).contains($0) && $0 != 59 }
              }) else { throw FavoriteIssue.session }
        origin = "https://\(domain)"
        owner = Data(SHA256.hash(data: Data("\(domain)/\(member)".utf8))).base64EncodedString()
        cookie = guest ? "nw=1" : "nw=1; ipb_member_id=\(member); ipb_pass_hash=\(pass)" +
            (extra.isEmpty || domain != "exhentai.org" ? "" : "; igneous=\(extra)")
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 35
        client = URLSession(configuration: config, delegate: FavoriteRedirectPolicy(), delegateQueue: nil)
    }

    func close() { client.invalidateAndCancel() }

    private func fetch(_ path: String, post: String? = nil) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        guard let url = URL(string: origin + path), url.scheme == "https", url.host == URL(string: origin)?.host else {
            throw FavoriteIssue.invalid
        }
        var req = URLRequest(url: url)
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        if let post {
            req.httpMethod = "POST"
            req.httpBody = Data(post.utf8)
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue(origin, forHTTPHeaderField: "Origin")
            req.setValue(url.absoluteString, forHTTPHeaderField: "Referer")
        }
        let (data, response) = try await client.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw FavoriteIssue.network }
        return (data, http)
    }

    private func request(_ path: String, post: String? = nil) async throws -> Data {
        let (data, http) = try await fetch(path, post: post)
        guard http.statusCode == 200 else { throw FavoriteIssue.network }
        return data
    }

    struct Categories: Equatable {
        let names: [String]
        let counts: [Int]
    }

    static func categories(_ doc: Document) throws -> Categories {
        let boxes = try doc.select(".ido .fp").array()
        guard boxes.count == 11 else { throw FavoriteIssue.invalid }
        var labels: [String] = []
        var counts: [Int] = []
        for (slot, box) in boxes.prefix(10).enumerated() {
            let children = box.children().array()
            guard children.count >= 3,
                  let count = Int(try children[0].text().replacingOccurrences(of: ",", with: "")),
                  (0...100_000).contains(count) else { throw FavoriteIssue.invalid }
            let name = try children[2].text()
            labels.append("Ex \(slot + 1) · \(name.isEmpty ? "Favorites" : name)")
            counts.append(count)
        }
        return .init(names: labels, counts: counts)
    }

    static func parse(_ page: Document, slot: Int, origin: String) throws -> ([String: FavoriteItem], String?) {
        var found = [String: FavoriteItem]()
        for row in try page.select("table.itg tr, div.gl1t") {
            guard let link = try row.select("a[href*=/g/]").first() else { continue }
            let href = try link.attr("href")
            guard let id = FavoriteItem.identity(href.hasPrefix("/g/") ? origin + href : href) else {
                throw FavoriteIssue.invalid
            }
            let title = try row.select(".glink").first()?.text() ?? link.text()
            var cover: String?
            if let img = try row.select(".glthumb img, .gl1e img, .gl3t img, img[data-src]").first() {
                let lazy = try img.attr("data-src")
                let value = try lazy.isEmpty ? img.attr("src") : lazy
                if value.hasPrefix("https://") { cover = value }
            }
            found[id] = FavoriteItem(key: "\(origin)/g/\(id)/", title: title.isEmpty ? "Gallery \(id.split(separator: "/")[0])" : title,
                                     slot: slot, cover: cover)
        }
        var next: String?
        if let button = try page.select("a#unext[href], a#dnext[href]").first() {
            let href = try button.attr("href")
            next = URLComponents(string: href)?.queryItems?.first(where: { $0.name == "next" })?.value
            guard let next, !next.isEmpty, next.allSatisfy({ $0 == "-" || ($0.isASCII && $0.isNumber) }) else {
                throw FavoriteIssue.invalid
            }
        }
        return (found, next)
    }

    private func page(_ path: String) async throws -> Document {
        let data = try await request(path)
        guard let html = String(data: data, encoding: .utf8) else { throw FavoriteIssue.session }
        return try SwiftSoup.parse(html)
    }

    func gallery(key: String, index: Int) async throws -> FavoriteGallery {
        guard let id = FavoriteItem.identity(key), (0...500).contains(index) else { throw FavoriteIssue.invalid }
        let doc = try await page("/g/\(id)/" + (index == 0 ? "" : "?p=\(index)"))
        return try FavoriteGallery.parse(doc, origin: origin, id: id, index: index)
    }

    func galleryCategories() async throws -> [String] {
        let doc = try await page("/favorites.php?favcat=all")
        return try Self.categories(doc).names
    }

    func addGallery(key: String, slot: Int) async throws -> FavoriteGallery.Membership {
        guard let id = FavoriteItem.identity(key), (0..<10).contains(slot) else { throw FavoriteIssue.invalid }
        // A new-favorite POST would replace a pre-existing note. Recheck before submitting.
        let current = try await gallery(key: key, index: 0)
        guard current.membership == .absent else { throw FavoriteIssue.stale }
        let item = FavoriteItem(key: key, title: "", slot: slot, cover: nil)
        try await write(.init(id: id, item: item, old: nil, target: slot, toSite: true, conflict: false))
        let updated = try await gallery(key: key, index: 0)
        guard case .saved = updated.membership else { throw FavoriteIssue.save }
        return updated.membership
    }

    func read() async throws -> FavoriteSnapshot {
        let initial = try await page("/favorites.php?favcat=all")
        guard let categories = try? Self.categories(initial) else { throw FavoriteIssue.session }
        var all = [String: FavoriteItem]()
        for (slot, count) in categories.counts.enumerated() where count > 0 {
            let start = all.count
            var cursor = ""
            var visited = Set<String>()
            repeat {
                guard visited.insert(cursor).inserted else { throw FavoriteIssue.invalid }
                try await Task.sleep(nanoseconds: 400_000_000)
                let document = try await page("/favorites.php?favcat=\(slot)" + cursor)
                guard try Self.categories(document) == categories else { throw FavoriteIssue.stale }
                let (items, next) = try Self.parse(document, slot: slot, origin: origin)
                guard !items.isEmpty, all.count - start + items.count <= count else { throw FavoriteIssue.invalid }
                for (key, item) in items {
                    guard all.updateValue(item, forKey: key) == nil else { throw FavoriteIssue.invalid }
                }
                cursor = next.map { "&next=\($0)" } ?? ""
            } while !cursor.isEmpty
            // Hidden results, broken pagination and parse failures must never cause deletions.
            guard all.count - start == count else { throw FavoriteIssue.invalid }
        }
        return FavoriteSnapshot(labels: categories.names, entries: all)
    }

    func write(_ change: FavoriteChange) async throws {
        guard change.toSite, FavoriteItem.identity(change.item.key) == change.id else { throw FavoriteIssue.invalid }
        let ids = change.id.split(separator: "/")
        try await Task.sleep(nanoseconds: 500_000_000)
        if change.old == nil, let slot = change.target {
            _ = try await request("/gallerypopups.php?gid=\(ids[0])&t=\(ids[1])&act=addfav",
                                  post: "favcat=\(slot)&favnote=&submit=Apply+Changes&update=1")
        } else {
            // Move using the favorites list action, which doesn't replace the user's note.
            let action = change.target.map { "fav\($0)" } ?? "delete"
            _ = try await request("/favorites.php", post: "ddact=\(action)&modifygids%5B%5D=\(ids[0])&apply=Apply")
        }
    }
}
