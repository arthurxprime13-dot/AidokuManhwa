import AidokuRunner
import SwiftUI

/// The long-press action that adds a list entry to the Library or removes it.
struct LibraryMenuButton: View {
    let entry: AidokuRunner.Manga
    @Binding var bookmarkedItems: Set<String>
    // Passed in, because menu content doesn't inherit environment objects.
    let path: NavigationCoordinator

    var body: some View {
        if bookmarkedItems.contains(entry.key) {
            Button(role: .destructive) {
                bookmarkedItems.remove(entry.key)
                Task {
                    await MangaManager.shared.removeFromLibrary(mangaId: entry.identifier)
                }
            } label: {
                Label(NSLocalizedString("REMOVE_FROM_LIBRARY"), systemImage: "trash")
            }
        } else {
            Button {
                Task {
                    if await MangaManager.shouldAskForCategories() {
                        // open category select view
                        let viewController = UINavigationController(rootViewController: CategorySelectViewController(manga: entry))
                        path.present(viewController)
                    } else {
                        // add to library
                        bookmarkedItems.insert(entry.key)
                        await MangaManager.shared.addToLibrary(
                            manga: entry,
                            fetchMangaDetails: true
                        )
                    }
                }
            } label: {
                Label(NSLocalizedString("ADD_TO_LIBRARY"), systemImage: "plus.circle")
            }
        }
    }
}
