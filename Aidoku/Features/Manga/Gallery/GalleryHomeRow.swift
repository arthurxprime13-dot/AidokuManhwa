import AidokuRunner
import SwiftUI

/// One section of a gallery source's home page: a row of covers, or the newest galleries in the chosen view.
struct GalleryHomeRow: View {
    let source: AidokuRunner.Source
    let component: HomeComponent
    @Binding var bookmarkedItems: Set<String>

    @EnvironmentObject private var path: NavigationCoordinator

    private static let coverWidth: CGFloat = 150

    private struct Content {
        var galleries: [AidokuRunner.Manga] = []
        var listing: AidokuRunner.Listing?
        var isRow = true
    }

    private var content: Content {
        let links: [HomeComponent.Value.Link]
        var content = Content()
        switch component.value {
            case let .scroller(entries, listing):
                links = entries
                content.listing = listing
            case let .mangaList(_, _, entries, listing):
                links = entries
                content.listing = listing
                content.isRow = false
            default:
                links = []
        }
        content.galleries = links.compactMap { link -> AidokuRunner.Manga? in
            guard case let .manga(manga) = link.value else { return nil }
            return manga
        }
        return content
    }

    private func show(_ listing: AidokuRunner.Listing) -> () -> Void {
        return { path.push(SourceListingViewController(source: source, listing: listing)) }
    }

    var body: some View {
        let content = self.content
        VStack(alignment: .leading, spacing: 10) {
            if let title = component.title {
                TitleView(title: title, onTitleClick: content.listing.map(show))
            }
            if content.isRow {
                ScrollView(.horizontal, showsIndicators: false) {
                    // Not lazy, so the row is as high as its longest title.
                    HStack(alignment: .top, spacing: GalleryThumbnail.spacing) {
                        ForEach(content.galleries, id: \.key) { gallery in
                            GalleryButton(
                                source: source, gallery: gallery, layout: .thumbnail, bookmarkedItems: $bookmarkedItems
                            )
                            .frame(width: Self.coverWidth)
                        }
                    }
                    .padding(.horizontal)
                }
            } else {
                GalleryListView(source: source, entries: content.galleries, bookmarkedItems: $bookmarkedItems) {}
            }
        }
        .task(id: content.galleries.map(\.key)) {
            let ids = content.galleries.map(\.identifier)
            let saved = await CoreDataManager.shared.container.performBackgroundTask { context in
                ids.filter { CoreDataManager.shared.hasLibraryManga(mangaId: $0, context: context) }.map(\.mangaKey)
            }
            bookmarkedItems.formUnion(saved)
        }
    }
}

/// Koakuma's own marks on a cover: a flag, a blue outline for favorites, and a bar for how far it was read.
struct GalleryMarks: View {
    let info: GalleryInfo

    private static let blue = Color(red: 47 / 255, green: 116 / 255, blue: 208 / 255)
    private static let green = Color(red: 21 / 255, green: 118 / 255, blue: 70 / 255)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let flag = info.flag {
                Text(flag)
                    .font(.system(size: 14))
                    .padding(5)
                    .accessibilityLabel(info.language ?? "")
            }
            if let progress = info.progress {
                GeometryReader { geometry in
                    Rectangle()
                        .fill(progress < 1 ? Self.blue : Self.green)
                        .frame(width: geometry.size.width * progress, height: 3)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .accessibilityElement()
                .accessibilityLabel(progress < 1 ? "\(Int(progress * 100)) percent read" : "Finished")
            }
            if info.favorite {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Self.blue, lineWidth: 2)
                    .accessibilityElement()
                    .accessibilityLabel("In your favorites")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .allowsHitTesting(false)
    }
}
