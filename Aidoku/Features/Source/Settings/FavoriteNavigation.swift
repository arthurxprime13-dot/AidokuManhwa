import Foundation

enum FavoriteNavigation {
    static let domainKey = FavoriteSite.source + ".domain"

    static var domain: String {
        UserDefaults.standard.string(forKey: domainKey) ?? "e-hentai.org"
    }

    static func name(_ original: String, key: String, domain: String = FavoriteNavigation.domain) -> String {
        key == FavoriteSite.source && domain == "exhentai.org" ? "ExHentai" : original
    }

    // Keep offsets into the unmodified listing array used by SourceHomeContentView.
    static func menuOffsets(key: String, ids: [String], home: Bool) -> [Int] {
        guard key == FavoriteSite.source, let all = ids.firstIndex(of: "favorites") else { return [] }
        let shift = home ? 1 : 0
        let slots = (0..<10).compactMap { ids.firstIndex(of: "favorites_\($0)") }
        guard !slots.isEmpty else { return [] }
        return ([all] + slots).map { $0 + shift }
    }

    /// The lists that need no account, in the source's order. The first one can load before the account's names arrive.
    static let publicLists = [
        (id: "latest", name: "Latest"), (id: "popular", name: "Popular"),
        (id: "top_yesterday", name: "Top Yesterday"), (id: "top_month", name: "Top Month"),
        (id: "top_year", name: "Top Year"), (id: "top_all", name: "Top All Time")
    ]

    /// The header's buttons as listing offsets. A button with more than one offset opens a menu.
    static func buttons(key: String, ids: [String], home: Bool) -> [[Int]] {
        let shift = home ? 1 : 0
        let all = Array(0..<(ids.count + shift))
        guard key == FavoriteSite.source else { return all.map { [$0] } }
        let top = ids.indices.filter { ids[$0].hasPrefix("top_") }.map { $0 + shift }
        let favorites = menuOffsets(key: key, ids: ids, home: home)
        let first = ["latest", "popular", "watched"].compactMap { ids.firstIndex(of: $0) }.map { $0 + shift }
        var result: [[Int]] = home ? [[0]] : []
        result += first.map { [$0] }
        result += [top, favorites].filter { !$0.isEmpty }
        let known = Set(result.flatMap { $0 })
        result += all.filter { !known.contains($0) }.map { [$0] }
        return result
    }
}

/// Decides where an original's link leads. The gallery hosts are the only ones that may see the session.
enum OriginalLink {
    static let hosts: Set<String> = ["exhentai.org", "e-hentai.org"]

    static func isGallery(_ url: URL?) -> Bool {
        url?.scheme == "https" && url?.user == nil && url?.port == nil && hosts.contains(url?.host?.lowercased() ?? "")
    }

    /// The image server's address, or nil when the site didn't hand out the original.
    static func target(status: Int, location: String?, from url: URL?) -> URL? {
        guard (300..<400).contains(status), let location,
              let target = URL(string: location, relativeTo: url)?.absoluteURL,
              target.scheme == "https", target.user == nil, target.password == nil,
              let host = target.host?.lowercased(), !host.isEmpty, !hosts.contains(host) else { return nil }
        return target
    }
}
