import Foundation
import SwiftSoup

struct FavoriteGallery {
    struct Preview: Identifiable {
        let id: Int // Reader page numbers start at one.
        let url: URL?
        let crop: CGRect?
    }

    enum Membership: Equatable {
        case unknown, absent, saved(String)
    }

    let previews: [Preview]
    let next: Int?
    let membership: Membership

    private static func match(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<result.numberOfRanges).map {
            Range(result.range(at: $0), in: text).map { String(text[$0]) } ?? ""
        }
    }

    static func thumbnailURL(_ raw: String, origin: String) -> URL? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, let url = URL(string: value, relativeTo: URL(string: origin))?.absoluteURL,
              url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              let host = url.host?.lowercased(),
              ["s.exhentai.org", "exhentai.org", "e-hentai.org", "ehgt.org"].contains(host)
                || host.hasSuffix(".ehgt.org") || host.hasSuffix(".hath.network") else { return nil }
        return url
    }

    private static func preview(_ link: Element, number: Int, origin: String) throws -> Preview {
        if let image = try link.select("img").first() {
            for key in ["data-src", "data-original", "src"] {
                if let url = thumbnailURL(try image.attr(key), origin: origin) {
                    return Preview(id: number, url: url, crop: nil)
                }
            }
        }
        // Both older parent sprites and newer nested thumbnail divs occur in gallery indexes.
        var nodes = [link] + (try link.select("[style]").array())
        if let parent = link.parent() { nodes.append(parent) }
        for node in nodes {
            let style = try node.attr("style")
            guard let raw = match(#"url\(\s*['"]?([^'")\s]+)"#, in: style)?.first,
                  let url = thumbnailURL(raw, origin: origin) else { continue }
            var crop: CGRect?
            if let width = match(#"(?:^|;)\s*width:\s*(\d+)px"#, in: style)?.first.flatMap(Int.init),
               let height = match(#"(?:^|;)\s*height:\s*(\d+)px"#, in: style)?.first.flatMap(Int.init),
               let offset = match(#"(?:\)|position:)\s*(?:no-repeat\s+)?-?(\d+)(?:px)?\s+-?(\d+)(?:px)?\b"#, in: style),
               let x = Int(offset[0]), let y = Int(offset[1]),
               (1...4096).contains(width), (1...4096).contains(height), x < 65536, y < 65536 {
                crop = CGRect(x: x, y: y, width: width, height: height)
            }
            return Preview(id: number, url: url, crop: crop)
        }
        return Preview(id: number, url: nil, crop: nil)
    }

    static func parse(_ doc: Document, origin: String, id: String, index: Int) throws -> Self {
        guard let gid = id.split(separator: "/").first else { throw FavoriteIssue.invalid }
        var previews: [Preview] = []
        var seen = Set<Int>()
        for link in try doc.select("#gdt a[href], .gdtm a[href], .gdtl a[href]") {
            guard let url = URL(string: try link.attr("href"), relativeTo: URL(string: origin))?.absoluteURL,
                  let host = url.host, ["e-hentai.org", "exhentai.org"].contains(host),
                  let pieces = match(#"^/s/[a-z0-9]+/(\d+)-(\d+)/?$"#, in: url.path),
                  pieces[0] == String(gid), let number = Int(pieces[1]), (1...100000).contains(number),
                  seen.insert(number).inserted else { continue }
            previews.append(try preview(link, number: number, origin: origin))
        }
        var next: Int?
        for link in try doc.select("a[href]") {
            guard let url = URL(string: try link.attr("href"), relativeTo: URL(string: origin + "/g/\(id)/"))?.absoluteURL,
                  FavoriteItem.identity(url.absoluteString) == id,
                  let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                  query.contains(where: { $0.name == "p" && $0.value == String(index + 1) }) else { continue }
            next = index + 1
            break
        }
        var membership = Membership.unknown
        if let node = try doc.select("#favoritelink, #fav a").first() {
            let text = try node.text().trimmingCharacters(in: .whitespacesAndNewlines)
            if text.lowercased() == "add to favorites" {
                membership = .absent
            } else if !text.isEmpty {
                membership = .saved(text)
            }
        }
        guard !previews.isEmpty else { throw FavoriteIssue.invalid }
        return Self(previews: previews.sorted { $0.id < $1.id }, next: next, membership: membership)
    }
}
