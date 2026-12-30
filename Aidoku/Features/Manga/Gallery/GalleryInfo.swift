import Foundation

/// Reads the "Name: value" lines the gallery source writes into a description.
struct GalleryInfo: Equatable {
    struct Group: Equatable, Identifiable {
        let title: String
        let namespace: String
        let names: [String]

        var id: String { namespace }

        /// The website finds a tag by its first name only, so "gudao | ritsuka fujimaru" becomes "gudao".
        func query(_ name: String) -> String {
            let first = name.components(separatedBy: "|")[0].trimmingCharacters(in: .whitespaces)
            return "\(namespace):\(first)"
        }
    }

    private(set) var category: String?
    private(set) var language: String?
    private(set) var pages: Int?
    private(set) var rating: Double?
    private(set) var votes: Int?
    private(set) var favorites: Int?
    private(set) var size: String?
    private(set) var posted: Date?
    private(set) var uploader: String?
    private(set) var visible: String?
    /// Koakuma's part of the site, which only its galleries have.
    private(set) var section: String?
    private(set) var favorite = false
    /// Whether the website fades this gallery because it was read.
    private(set) var dimmed = false
    /// How much was read on the website, from 0 to 1.
    private(set) var progress: Double?
    private(set) var groups: [Group] = []

    init(description: String?, tags: [String]) {
        var found: [String: [String]] = [:]
        for line in (description ?? "").components(separatedBy: .newlines) {
            guard let mark = line.range(of: ": ") else { continue }
            let value = line[mark.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty else { continue }
            let list = value.components(separatedBy: ", ").filter { !$0.isEmpty }
            switch line[..<mark.lowerBound].trimmingCharacters(in: .whitespaces) {
                case "Category": category = Self.categoryName(value)
                case "Language": language = list.map(\.capitalized).joined(separator: ", ")
                case "Pages": pages = Int(value)
                case "Rating":
                    let parts = value.components(separatedBy: " (")
                    rating = Double(parts[0])
                    votes = parts.count > 1 ? Int(parts[1].filter(\.isNumber)) : nil
                case "Favorites": favorites = Int(value)
                case "File Size": size = value
                case "Posted": posted = Self.format.date(from: value)
                case "Uploader": uploader = value
                case "Visible": visible = value
                case "Section": section = value
                case "Favorite": favorite = value == "Yes"
                case "Dimmed": dimmed = value == "Yes"
                case "Place":
                    let parts = value.components(separatedBy: "/").compactMap { Double($0) }
                    if parts.count == 2, parts[0] > 0, parts[1] > 0 { progress = min(1, parts[0] / parts[1]) }
                case "Parody": found["parody"] = list
                case "Characters": found["character"] = list
                case "Cosplay": found["cosplay"] = list
                case "Group": found["group"] = list
                case "Artist": found["artist"] = list
                case "Other": found["other"] = list
                case "Location": found["location"] = list
                default: break
            }
        }
        let short = ["f": "female", "m": "male", "x": "mixed", "g": "group", "a": "artist"]
        for tag in tags {
            guard let mark = tag.firstIndex(of: ":") else { continue }
            let prefix = String(tag[..<mark])
            let name = tag[tag.index(after: mark)...].trimmingCharacters(in: .whitespaces)
            let space = short[prefix] ?? prefix
            guard !name.isEmpty, found[space]?.contains(name) != true else { continue }
            found[space, default: []].append(name)
        }
        let order = [
            ("Series", "parody"), ("Characters", "character"), ("Cosplay", "cosplay"), ("Group", "group"),
            ("Artist", "artist"), ("Female", "female"), ("Male", "male"), ("Mixed", "mixed"),
            ("Other", "other"), ("Location", "location")
        ]
        groups = order.compactMap { title, space in
            found[space].map { Group(title: title, namespace: space, names: $0) }
        }
    }

    /// The flag Koakuma puts on a cover. Other sources write the language out.
    var flag: String? {
        guard section != nil, let language else { return nil }
        return [
            "English": "🇬🇧", "Japanese": "🇯🇵", "Chinese": "🇨🇳", "Korean": "🇰🇷", "Spanish": "🇪🇸",
            "French": "🇫🇷", "German": "🇩🇪", "Italian": "🇮🇹", "Portuguese": "🇵🇹", "Russian": "🇷🇺",
            "Thai": "🇹🇭", "Vietnamese": "🇻🇳", "Indonesian": "🇮🇩", "Ukrainian": "🇺🇦"
        ][language]
    }

    /// Every tag as one list, for the rows of a gallery list.
    var tags: [String] { groups.flatMap(\.names) }

    static func categoryName(_ value: String) -> String {
        switch value.lowercased() {
            case "artist cg": "Artist CG"
            case "game cg": "Game CG"
            case "non-h": "Non-H"
            default: value.capitalized
        }
    }

    // The website shows times in UTC.
    private static let format: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "yyyy-MM-dd HH:mm"
        return format
    }()
}

/// Splits "(Event) [Group (Artist)] Original | Translated (Series) [Language] [Translator]" without losing a word.
struct GalleryTitle: Equatable {
    /// The translated name when there is one.
    let name: String
    let original: String?
    /// The bracketed parts that nothing else on the page already says.
    let notes: [String]

    private static let pairs: [Character: Character] = ["(": ")", "[": "]", "{": "}", "【": "】", "（": "）"]

    init(_ title: String, known: [String] = []) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = Array(title)
        var start = 0
        var end = text.count
        var notes: [String] = []

        while start < end, let close = Self.close(text, from: start, to: end) {
            notes.append(String(text[(start + 1)..<close]))
            start = close + 1
            while start < end, text[start].isWhitespace { start += 1 }
        }
        var tail: [String] = []
        while start < end, let open = Self.open(text, from: start, to: end) {
            tail.insert(String(text[(open + 1)..<(end - 1)]), at: 0)
            end = open
            while start < end, text[end - 1].isWhitespace { end -= 1 }
        }

        let names = Self.split(text[start..<end])
        guard let last = names.last else {
            // Nothing but brackets: show the title as it is.
            name = title
            original = nil
            self.notes = []
            return
        }
        name = last
        original = names.count > 1 ? names.dropLast().joined(separator: " | ") : nil
        let words = known
            .flatMap { $0.components(separatedBy: "|") }
            .map(Self.plain).filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
        self.notes = (notes + tail)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { note in
                guard !note.isEmpty else { return false }
                var rest = Self.plain(note)
                guard !rest.isEmpty else { return true }
                for word in words { rest = rest.replacingOccurrences(of: word, with: "") }
                return !rest.isEmpty
            }
    }

    private static func plain(_ text: String) -> String {
        String(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased().filter { $0.isLetter || $0.isNumber })
    }

    /// The end of the bracket that opens at `start`.
    private static func close(_ text: [Character], from start: Int, to end: Int) -> Int? {
        guard pairs[text[start]] != nil else { return nil }
        var waiting: [Character] = []
        for index in start..<end {
            if let closer = pairs[text[index]] {
                waiting.append(closer)
            } else if text[index] == waiting.last {
                waiting.removeLast()
                if waiting.isEmpty { return index }
            }
        }
        return nil
    }

    /// The start of the bracket that closes right before `end`.
    private static func open(_ text: [Character], from start: Int, to end: Int) -> Int? {
        guard pairs.values.contains(text[end - 1]) else { return nil }
        var waiting: [Character] = []
        for index in stride(from: end - 1, through: start, by: -1) {
            if pairs.values.contains(text[index]) {
                waiting.append(text[index])
            } else if let closer = pairs[text[index]], closer == waiting.last {
                waiting.removeLast()
                if waiting.isEmpty { return index }
            }
        }
        return nil
    }

    /// Splits at "|", except inside brackets.
    private static func split(_ text: ArraySlice<Character>) -> [String] {
        var parts = [""]
        var depth = 0
        for character in text {
            if pairs[character] != nil { depth += 1 }
            if pairs.values.contains(character) { depth = max(0, depth - 1) }
            if (character == "|" || character == "｜") && depth == 0 {
                parts.append("")
            } else {
                parts[parts.count - 1].append(character)
            }
        }
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
