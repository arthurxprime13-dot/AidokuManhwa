import Foundation

// In-memory status only. No raw error strings, requests, identifiers or titles.
final class FavoriteDownloadTrace: @unchecked Sendable {
    static let shared = FavoriteDownloadTrace()
    enum Stage: String {
        case pages = "Loading page list"
        case images = "Downloading images"
        case finished = "Finished"
        case failed = "Failed"
    }
    enum Failure {
        case pageList, noPages, unexpectedContent, network, disk
        case status(Int)

        var message: String {
            switch self {
            case .pageList: return "Page list request failed."
            case .noPages: return "The source returned no pages."
            case .unexpectedContent: return "Image request returned text."
            case .network: return "Image connection failed."
            case .disk: return "File could not be saved."
            case .status(let code): return "Image request returned HTTP \(code)."
            }
        }
    }
    private let lock = NSLock()
    private var stage: Stage?
    private var failure: Failure?
    private var changed = Date()
    private var startedOn = ""
    func update(_ next: Stage) {
        lock.lock()
        defer { lock.unlock() }
        if next == .pages {
            failure = nil
            startedOn = UserDefaults.standard.string(forKey: "multi.ehentai.domain") == "exhentai.org"
                ? "exhentai.org" : "e-hentai.org"
        }
        stage = next
        changed = Date()
    }
    func record(_ error: Failure) {
        lock.lock()
        defer { lock.unlock() }
        failure = error
    }
    func summary() -> String {
        lock.lock()
        defer { lock.unlock() }
        let age = max(0, Int(Date().timeIntervalSince(changed)))
        let text = stage.map { $0.rawValue + " · " + String(age) + "s ago" } ?? "No download started"
        let domain = startedOn.isEmpty ? "" : "\nStarted on · " + startedOn
        return text + domain + "\nLast error · " + (failure?.message ?? "None recorded")
    }
}

// A slot is a stable website identity. The name may change and is never used as an ID.
enum FavoriteIssue: String, LocalizedError {
    case session = "Check your account and selected domain in the source settings."
    case invalid = "Could not verify every favorite. Check that you are signed in, then try again. No incomplete list will be synced."
    case stale = "Your library or website changed. Preview again before syncing."
    case ambiguous = "A gallery has multiple synced categories or duplicate entries. Keep one Ex category per gallery and try again."
    case account = "The sync history belongs to another account or domain. Switch back or reset sync history first."
    case category = "A linked category was removed or renamed in Aidoku. Restore its original name or reset sync history."
    case save = "Could not confirm every change. Some website changes may have saved. Preview again before retrying."
    case network = "The site could not be reached or returned an error. Wait a moment and preview again."
    var errorDescription: String? { rawValue }
}

struct FavoriteItem: Equatable {
    let key: String
    var title: String
    var slot: Int?
    var cover: String?

    // Compare both supported domains by gallery ID and token. Never send a URL supplied by a gallery.
    static func identity(_ key: String) -> String? {
        guard let url = URL(string: key), let scheme = url.scheme, ["https", "http"].contains(scheme),
              let host = url.host, ["exhentai.org", "e-hentai.org"].contains(host),
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        let pieces = url.path.split(separator: "/")
        guard pieces.count == 3, pieces[0] == "g",
              pieces[1].allSatisfy({ $0.isASCII && $0.isNumber }),
              pieces[2].allSatisfy({ $0.isHexDigit }) else { return nil }
        return "\(pieces[1])/\(pieces[2])"
    }
}

struct FavoriteState: Codable, Equatable {
    var owner: String
    var labels: [String]
    var slots: [String: Int]
}

struct FavoriteSnapshot {
    var labels: [String]
    var entries: [String: FavoriteItem]

    var slots: [String: Int] { entries.compactMapValues(\.slot) }
    func sameMembership(as other: Self) -> Bool {
        labels == other.labels && slots == other.slots && entries.keys == other.entries.keys
    }
}

struct FavoriteChange: Identifiable {
    let id: String
    let item: FavoriteItem
    let old: Int?
    let target: Int?
    let toSite: Bool
    let conflict: Bool
}

struct FavoritePlan {
    let local: FavoriteSnapshot
    let remote: FavoriteSnapshot
    let changes: [FavoriteChange]
    let result: FavoriteState

    var requiresEmptyConfirmation: Bool {
        let removes = changes.contains { $0.target == nil }
        return removes && (remote.entries.isEmpty || local.entries.isEmpty || result.slots.isEmpty)
    }

    static func make(owner: String, past: FavoriteState?, local: FavoriteSnapshot,
                     remote: FavoriteSnapshot, includeUnfiled: Bool, preferLocal: Bool) throws -> Self {
        if let past, past.owner != owner { throw FavoriteIssue.account }
        guard remote.labels.count == 10, Set(remote.labels).count == 10,
              remote.slots.count == remote.entries.count else { throw FavoriteIssue.invalid }
        var changes = [FavoriteChange]()
        var merged = [String: Int]()
        let ids = Set(local.entries.keys).union(remote.entries.keys)
        for id in ids.sorted() {
            let previous = past?.slots[id]
            let site = remote.entries[id]?.slot
            let row = local.entries[id]
            // An unfiled entry that is already linked retains its slot. Removing from the
            // Library is distinct from clearing a category or adding a personal category.
            let localSlot = row.flatMap { $0.slot ?? previous ?? site ?? (includeUnfiled ? 0 : nil) }
            guard localSlot.map({ (0..<10).contains($0) }) ?? true,
                  site.map({ (0..<10).contains($0) }) ?? true else { throw FavoriteIssue.invalid }
            let conflict = localSlot != site && localSlot != previous && site != previous
            let upload = conflict ? preferLocal : localSlot != previous
            let target = upload ? localSlot : site
            merged[id] = target
            if site != target || localSlot != target || (row != nil && target != nil && row?.slot == nil) {
                guard let item = row ?? remote.entries[id] else { throw FavoriteIssue.invalid }
                let toSite = site != target
                changes.append(.init(id: id, item: item, old: toSite ? site : row?.slot,
                                     target: target, toSite: toSite, conflict: conflict))
            }
        }
        return Self(local: local, remote: remote, changes: changes,
                    result: .init(owner: owner, labels: remote.labels, slots: merged))
    }
}
