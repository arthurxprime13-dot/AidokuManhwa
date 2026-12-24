import Foundation
import CryptoKit
import SwiftSoup

private final class FavoriteRedirectPolicy: NSObject, URLSessionTaskDelegate {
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

    init() throws {
        func setting(_ name: String) -> String {
            UserDefaults.standard.string(forKey: "\(Self.source).\(name)")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        let domain = setting("domain").isEmpty ? "e-hentai.org" : setting("domain")
        let member = setting("ipb_member_id")
        let pass = setting("ipb_pass_hash")
        let extra = setting("igneous")
        guard ["e-hentai.org", "exhentai.org"].contains(domain), !member.isEmpty,
              member.allSatisfy({ $0.isASCII && $0.isNumber }), !pass.isEmpty,
              [pass, extra].allSatisfy({ value in
                  value.utf8.allSatisfy { (33...126).contains($0) && $0 != 59 }
              }) else { throw FavoriteIssue.session }
        origin = "https://\(domain)"
        owner = Data(SHA256.hash(data: Data("\(domain)/\(member)".utf8))).base64EncodedString()
        cookie = "nw=1; ipb_member_id=\(member); ipb_pass_hash=\(pass)" +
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

    private func request(_ path: String, post: String? = nil) async throws -> Data {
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
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw FavoriteIssue.network }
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
