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
