import Foundation
import CoreData

enum FavoriteLibrary {
    // Only the last agreed category for each gallery is persisted. No titles, notes or session data.
    static var file: URL {
        FileManager.default.applicationSupportDirectory.appendingPathComponent("ExFavorites-v1.json")
    }

    static func history() throws -> FavoriteState? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let state = try JSONDecoder().decode(FavoriteState.self, from: Data(contentsOf: file))
        guard state.labels.count == 10, Set(state.labels).count == 10 else { throw FavoriteIssue.invalid }
        return state
    }

    static func reset() throws {
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    private static func objects(_ context: NSManagedObjectContext) throws -> [MangaObject] {
        let request = MangaObject.fetchRequest()
        request.predicate = NSPredicate(format: "sourceId == %@", FavoriteSite.source)
        request.relationshipKeyPathsForPrefetching = ["libraryObject.categories"]
        return try context.fetch(request)
    }

    private static func snapshot(_ manga: [MangaObject], _ labels: [String]) throws -> FavoriteSnapshot {
        var local = [String: FavoriteItem]()
        for book in manga {
            guard let library = book.libraryObject, let id = FavoriteItem.identity(book.id) else { continue }
            let categories = library.categories?.allObjects as? [CategoryObject] ?? []
            let slots = categories.filter { !$0.group }.compactMap { $0.title }.compactMap { labels.firstIndex(of: $0) }
            guard slots.count <= 1, local[id] == nil else { throw FavoriteIssue.ambiguous }
            local[id] = FavoriteItem(key: book.id, title: book.title, slot: slots.first, cover: book.cover)
        }
        return .init(labels: labels, entries: local)
    }

    private static func check(_ past: FavoriteState?, _ labels: [String], _ context: NSManagedObjectContext) throws {
        let groups = try context.fetch(CategoryObject.fetchRequest())
        let names = groups.filter { !$0.group }.compactMap { $0.title }
        if let past {
            guard Set(past.labels).isSubset(of: Set(names)) else { throw FavoriteIssue.category }
            for i in labels.indices where past.labels[i] != labels[i] && names.contains(labels[i]) {
                throw FavoriteIssue.category
            }
        }
        for name in labels where groups.filter({ $0.title == name }).count > 1 ||
            groups.contains(where: { $0.group && $0.title == name }) { throw FavoriteIssue.category }
    }

    static func read(past: FavoriteState?, remote: FavoriteSnapshot) async throws -> FavoriteSnapshot {
        try await CoreDataManager.shared.container.performBackgroundTask { context in
            try check(past, remote.labels, context)
            return try snapshot(objects(context), past?.labels ?? remote.labels)
        }
    }

    static func apply(_ plan: FavoritePlan, past: FavoriteState?) async throws {
        try await CoreDataManager.shared.container.performBackgroundTask { context in
            let books = try objects(context)
            let labels = plan.result.labels
            try check(past, labels, context)
            let current = try snapshot(books, plan.local.labels)
            guard current.sameMembership(as: plan.local) else { throw FavoriteIssue.stale }
            let manager = CoreDataManager.shared
            let categories = labels.indices.map { i -> CategoryObject in
                if let old = manager.getCategory(title: plan.local.labels[i], context: context) {
                    old.title = labels[i]
                    return old
                }
                return manager.createCategory(title: labels[i], context: context)
            }
            var index = [String: MangaObject]()
            for book in books {
                if let id = FavoriteItem.identity(book.id), book.libraryObject != nil || index[id] == nil {
                    index[id] = book
                }
            }
            for change in plan.changes {
                guard let slot = change.target else {
                    // Leave history, downloaded files, and the manga record intact.
                    if let library = index[change.id]?.libraryObject { context.delete(library) }
                    continue
                }
                let book: MangaObject
                if let existing = index[change.id] {
                    book = existing
                } else {
                    book = MangaObject(context: context)
                    book.id = change.item.key
                    book.sourceId = FavoriteSite.source
                    book.title = change.item.title
                    book.url = change.item.key
                    book.cover = change.item.cover
                    book.nsfw = 2
                    book.neverUpdate = true
                }
                // E-Hentai uses one chapter per gallery, with the same URL as the book key.
                if (book.chapters?.count ?? 0) == 0 {
                    let chapter = ChapterObject(context: context)
                    chapter.id = book.id
                    chapter.mangaId = book.id
                    chapter.sourceId = book.sourceId
                    chapter.url = book.id
                    chapter.lang = ""
                    chapter.chapter = 1
                    chapter.manga = book
                }
                let library = book.libraryObject ?? LibraryMangaObject(context: context)
                library.manga = book
                for (i, category) in categories.enumerated() where i != slot {
                    library.removeFromCategories(category)
                }
                library.addToCategories(categories[slot])
            }
            if context.hasChanges { try context.save() }
        }
        try JSONEncoder().encode(plan.result).write(to: file, options: [.atomic, .completeFileProtection])
        await MainActor.run {
            NotificationCenter.default.post(name: .updateCategories, object: nil)
            NotificationCenter.default.post(name: .updateLibrary, object: nil)
        }
    }
}
