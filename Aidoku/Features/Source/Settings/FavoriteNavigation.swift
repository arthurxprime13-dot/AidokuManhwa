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
