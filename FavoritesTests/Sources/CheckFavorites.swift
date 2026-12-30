import Foundation
import SwiftSoup

@main
struct CheckFavorites {
    static func main() throws {
        let gallery = FavoriteSite.source
        precondition(FavoriteNavigation.name("E-Hentai", key: gallery, domain: "exhentai.org") == "ExHentai")
        precondition(FavoriteNavigation.name("E-Hentai", key: gallery, domain: "e-hentai.org") == "E-Hentai")
        precondition(FavoriteNavigation.name("Other", key: "other", domain: "exhentai.org") == "Other")
        let ids = ["favorites"] + (0..<10).map { "favorites_\($0)" } + ["watched", "latest"]
        precondition(FavoriteNavigation.menuOffsets(key: gallery, ids: ids, home: true) == Array(1...11))
        precondition(FavoriteNavigation.menuOffsets(key: gallery, ids: ids, home: false) == Array(0...10))
        precondition(FavoriteNavigation.menuOffsets(key: "other", ids: ids, home: true).isEmpty)
        precondition(FavoriteNavigation.menuOffsets(key: gallery, ids: ["favorites"], home: true).isEmpty)
        precondition(FavoriteNavigation.menuOffsets(key: gallery, ids: ["latest", "favorites_9", "favorites"], home: true) == [3, 2])
        let lists = FavoriteNavigation.publicLists.map(\.id)
        precondition(FavoriteNavigation.buttons(key: gallery, ids: lists, home: false) == [[0], [1], [2, 3, 4, 5]])
        let account = lists + ["watched", "favorites"] + (0..<10).map { "favorites_\($0)" }
        precondition(FavoriteNavigation.buttons(key: gallery, ids: account, home: false)
            == [[0], [1], [6], [2, 3, 4, 5], Array(7...17)])
        precondition(FavoriteNavigation.buttons(key: gallery, ids: ["watched", "latest", "new"], home: true) == [[0], [2], [1], [3]])
        precondition(FavoriteNavigation.buttons(key: "other", ids: ["a", "top_b"], home: true) == [[0], [1], [2]])
        print("PASS gallery domain names, header buttons and favorites menu offsets")

        let full = GalleryTitle(
            "(C104) [Blue Kettle (Minato Aoi)] Umibe no Kissaten | The Seaside Café (Fate/Grand Order) [English] [Harbor Scans] [Digital]",
            known: ["minato aoi", "blue kettle", "fate grand order", "English"]
        )
        precondition(full.name == "The Seaside Café" && full.original == "Umibe no Kissaten")
        precondition(full.notes == ["C104", "Harbor Scans", "Digital"], "\(full.notes)")
        let unknown = GalleryTitle("[Sukebee] Title (part 2) here [English] [", known: ["sukebe", "english"])
        precondition(unknown.name == "Title (part 2) here [English] [" && unknown.notes == ["Sukebee"])
        for plain in ["Winter Sketchbook 2026", "[Only] (brackets)", "] odd", "", "(open"] {
            precondition(GalleryTitle(plain) == GalleryTitle(plain) && GalleryTitle(plain).name == plain && GalleryTitle(plain).notes.isEmpty)
        }
        let bars = GalleryTitle("【A】 One | Two (x | y) ｜ Three")
        precondition(bars.name == "Three" && bars.original == "One | Two (x | y)" && bars.notes == ["A"])
        let info = GalleryInfo(description: [
            "Category: artist cg", "Language: english, japanese", "Pages: 28", "Rating: 4.6 (1082 votes)", "Favorites: 709",
            "Posted: 2026-12-24 05:31", "Characters: gudao | ritsuka fujimaru, nero", "File Size: 7.36 MiB", "Uploader: someone: else",
            "Group: blue kettle", "Broken line", "Pages: "
        ].joined(separator: "  \n"), tags: ["f:glasses", "m:beard", "x:twins", "g:blue kettle", "a:minato", "plain"])
        precondition(info.category == "Artist CG" && info.language == "English, Japanese" && info.pages == 28)
        precondition(info.rating == 4.6 && info.votes == 1082 && info.favorites == 709 && info.size == "7.36 MiB")
        precondition(info.uploader == "someone: else" && info.posted == Date(timeIntervalSince1970: 1_798_090_260))
        precondition(info.groups.map(\.title) == ["Characters", "Group", "Artist", "Female", "Male", "Mixed"])
        precondition(info.groups[0].query(info.groups[0].names[0]) == "character:gudao" && info.groups[1].names == ["blue kettle"])
        precondition(info.groups[3].query("glasses") == "female:glasses")
        precondition(info.section == nil && info.flag == nil && !info.favorite && !info.dimmed && info.progress == nil)
        let read = GalleryInfo(description: [
            "Category: Manga", "Section: Koharu", "Language: Japanese", "Pages: 24", "Favorite: Yes", "Dimmed: Yes", "Place: 6/24"
        ].joined(separator: "  \n"), tags: ["f:glasses"])
        precondition(read.section == "Koharu" && read.flag == "🇯🇵" && read.favorite && read.dimmed && read.progress == 0.25)
        let places: [(String, Double?)] = [("24/24", 1), ("30/24", 1), ("0/24", nil), ("x/24", nil), ("3", nil)]
        for (place, progress) in places {
            precondition(GalleryInfo(description: "Place: " + place, tags: []).progress == progress)
        }
        let short = GalleryInfo(description: "Rating: 4.5", tags: [])
        precondition(short.rating == 4.5 && short.votes == nil && short.groups.isEmpty && GalleryInfo(description: nil, tags: []).tags.isEmpty)
        print("PASS whole gallery titles, details and tag groups")
        let link = URL(string: "https://exhentai.org/fullimg/12/1/key/a.jpg")
        let server = "https://node.hath.network:8443/om/a.jpg?x=1"
        precondition(OriginalLink.isGallery(link) && !OriginalLink.isGallery(URL(string: server)))
        precondition(!OriginalLink.isGallery(URL(string: "https://exhentai.org.example.invalid/fullimg")))
        precondition(!OriginalLink.isGallery(URL(string: "http://exhentai.org/fullimg")))
        precondition(OriginalLink.target(status: 302, location: server, from: link)?.absoluteString == server)
        for (status, location) in [(200, server), (302, "/bounce_login.php"), (302, "https://e-hentai.org/home.php"),
                                   (302, "http://node.hath.network/a.jpg"), (302, "https://me:pw@node.hath.network/a.jpg")] {
            precondition(OriginalLink.target(status: status, location: location, from: link) == nil)
        }
        precondition(OriginalLink.target(status: 302, location: nil, from: link) == nil)
        print("PASS original image links leave the gallery host without the session")
        let origin = "https://exhentai.org"
        let key = "12/ab12"
        let galleryHTML = """
        <div id="fav"><a id="favoritelink">Add to Favorites</a></div>
        <div id="gdt"><a href="/s/abcd/12-21"><div style="width:100px;height:145px;background:transparent url(https://ehgt.org/t/a.webp) -200px 0 no-repeat"></div></a>
        <a href="/s/ab45/12-22"><img data-src="//s.exhentai.org/t/b.jpg"></a>
        <a href="/s/ab46/12-23"><img src="https://s.exhentai.org.example.invalid/no"></a>
        <a href="/s/ab45/12-22"></a><a href="/s/ab45/13-23"></a></div>
        <a href="?p=2">Next</a>
        """
        let batch = try FavoriteGallery.parse(SwiftSoup.parse(galleryHTML), origin: origin, id: key, index: 1)
        precondition(batch.previews.map(\.id) == [21, 22, 23] && batch.next == 2)
        precondition(batch.previews[0].crop == CGRect(x: 200, y: 0, width: 100, height: 145))
        precondition(batch.previews[1].url?.host == "s.exhentai.org" && batch.previews[2].url == nil)
        precondition(batch.membership == .absent)
        let savedHTML = galleryHTML.replacingOccurrences(of: "Add to Favorites", with: "Reading")
        let saved = try FavoriteGallery.parse(SwiftSoup.parse(savedHTML), origin: origin, id: key, index: 1)
        precondition(saved.membership == .saved("Reading"))
        print("PASS gallery pages, thumbnail sheets, safe hosts, category state and pagination")
        let address = "\(origin)/g/\(key)/"
        precondition(FavoriteItem.identity(address) == key)
        precondition(FavoriteItem.identity("https://e-hentai.org/g/12/ab12/?p=1") == key)
        precondition(FavoriteItem.identity("https://example.invalid/g/12/ab12/") == nil)
        precondition(FavoriteItem.identity("https://exhentai.org.example.invalid/g/12/ab12/") == nil)
        let header = "<div class='ido'>" + (0...10).map {
            "<div class='fp'><div>\($0)</div><div></div><div>Tag \($0) 日本</div></div>"
        }.joined() + "</div>"
        let doc = try SwiftSoup.parse(header + """
        <table class=itg><tr><td class=glname><a href="\(address)"><div class=glink>Demo</div></a></td></tr></table>
        <a id=unext href="/favorites.php?favcat=1&amp;next=300-15">Next</a>
        """)
        let cats = try FavoriteSite.categories(doc)
        func check(_ status: Int, _ body: String = "", _ mime: String = "text/html") -> FavoriteSite.Check {
            FavoriteSite.classify(status: status, mime: mime, data: Data(body.utf8))
        }
        precondition(check(200, header) == .connected)
        precondition(check(403, header) == .denied && check(429) == .limited)
        precondition(check(200, "fixture", "image/gif") == .image)
        precondition(check(200, "<input type=password>") == .signIn)
        precondition(check(302) == .redirected && check(503) == .server)
        precondition(check(200, "<div>Unexpected</div>") == .layout && check(200) == .empty)
        precondition(check(200, "cf-chl-test") == .verification)
        precondition(FavoriteSite.networkMessage(.timedOut) != FavoriteSite.networkMessage(.cannotFindHost))
        print("PASS connection classifications and network errors")
        let trace = FavoriteDownloadTrace()
        trace.update(.images)
        trace.record(.status(429))
        trace.update(.failed)
        precondition(trace.summary().contains("HTTP 429") && trace.summary().contains("Failed"))
        print("PASS download trace")
        trace.update(.pages)
        precondition(!trace.summary().contains("HTTP 429") && trace.summary().contains("Started on"))
        let pixel = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        precondition(FavoriteImageProbe.decode(pixel) == "tiny image 1×1")
        precondition(FavoriteImageProbe.decode(Data()).contains("empty"))
        precondition(FavoriteImageProbe.decode(Data("<html>Login</html>".utf8)).contains("unrecognized"))
        precondition(FavoriteImageProbe.target(URL(string: "https://example.invalid/private")!) == "image host")
        print("PASS real image decoding, non-images, tiny placeholders, redaction and per-download reset")
        precondition(FavoriteImageProbe.readerIssue("Gallery index HTTP 403 secret") == "Gallery index · HTTP 403")
        precondition(FavoriteImageProbe.readerIssue("Gallery pagination · No viewer links /private") == "Gallery pagination · No viewer links")
        precondition(!FavoriteImageProbe.readerIssue("sensitive unknown error").contains("sensitive"))
        print("PASS safe reader-stage reporting")
        precondition(cats.counts == Array(0..<10) && cats.names[9] == "Ex 10 · Tag 9 日本")
        let (items, next) = try FavoriteSite.parse(doc, slot: 1, origin: origin)
        precondition(items[key]?.title == "Demo" && items[key]?.slot == 1 && next == "300-15")
        let rejected = try SwiftSoup.parse("<div>Login</div>")
        precondition((try? FavoriteSite.categories(rejected)) == nil)
        let thumb = try SwiftSoup.parse(header + "<div class=gl1t><a href='/g/12/ab12/'><div class=glink>Test</div></a></div>")
        let grid = try FavoriteSite.parse(thumb, slot: 9, origin: origin)
        precondition(grid.0[key]?.slot == 9 && grid.1 == nil)
        print("PASS identity, category names, login rejection, list, thumbnail and composite cursor")

        func snapshot(_ slot: Int?) -> FavoriteSnapshot {
            var rows = [String: FavoriteItem]()
            if let slot { rows[key] = .init(key: address, title: "Demo", slot: slot) }
            return .init(labels: cats.names, entries: rows)
        }
        let prior = FavoriteState(owner: "fixture", labels: cats.names, slots: [key: 1])
        func plan(_ local: Int?, _ site: Int?, _ past: FavoriteState?, preferLocal: Bool = false) throws -> FavoritePlan {
            try FavoritePlan.make(owner: "fixture", past: past, local: snapshot(local), remote: snapshot(site),
                                  includeUnfiled: false, preferLocal: preferLocal)
        }
        let cases: [(Int?, Int?, FavoriteState?, Bool, Int?)] = [
            (nil, 2, nil, false, 2), (3, nil, nil, true, 3),
            (1, 2, prior, false, 2), (3, 1, prior, true, 3),
            (nil, 1, prior, true, nil), (1, nil, prior, false, nil)
        ]
        for (local, site, past, toSite, target) in cases {
            let p = try plan(local, site, past)
            precondition(p.changes.count == 1 && p.changes[0].toSite == toSite)
            precondition(p.result.slots[key] == target && p.requiresEmptyConfirmation == (target == nil))
            let again = try plan(target, target, p.result)
            precondition(again.changes.isEmpty)
        }
        let remoteWins = try plan(4, 3, prior)
        let localWins = try plan(4, 3, prior, preferLocal: true)
        precondition(remoteWins.changes[0].conflict && remoteWins.result.slots[key] == 3)
        precondition(localWins.changes[0].conflict && localWins.result.slots[key] == 4)
        var unfiled = snapshot(1)
        unfiled.entries[key]?.slot = nil
        for include in [false, true] {
            let p = try FavoritePlan.make(owner: "fixture", past: nil, local: unfiled, remote: snapshot(nil),
                                          includeUnfiled: include, preferLocal: false)
            precondition(p.changes.isEmpty == !include)
        }
        var wrong = prior
        wrong.owner = "another"
        precondition((try? plan(1, 1, wrong)) == nil)
        print("PASS first merge, unlinked privacy, account isolation, two-way add/move/remove, conflicts and repeated sync")
    }
}
