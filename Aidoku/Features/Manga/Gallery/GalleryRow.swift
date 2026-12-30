import AidokuRunner
import SwiftUI

/// One gallery in the Extended view, with its whole title, the website's details and its tags.
struct GalleryRow: View, Equatable {
    let source: AidokuRunner.Source?
    let manga: AidokuRunner.Manga
    let bookmarked: Bool

    static let coverWidth: CGFloat = 104
    private static let tagLimit = 10

    nonisolated static func == (left: Self, right: Self) -> Bool {
        left.manga == right.manga && left.bookmarked == right.bookmarked
    }

    var body: some View {
        let info = GalleryInfo(description: manga.description, tags: manga.tags ?? [])
        let title = GalleryTitle(manga.title)
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                MangaCoverView(
                    source: source,
                    coverImage: manga.cover ?? "",
                    width: Self.coverWidth,
                    height: Self.coverWidth * 3/2,
                    downsampleWidth: 250,
                    bookmarked: bookmarked
                )
                .overlay { GalleryMarks(info: info) }

                VStack(alignment: .leading, spacing: 6) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        if let original = title.original {
                            Text(original).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if let authors = manga.authors, !authors.isEmpty {
                        Text(authors.prefix(4).joined(separator: ", ") + (authors.count > 4 ? " +\(authors.count - 4)" : ""))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    GalleryFacts(info: info)
                        .font(.footnote)
                    if !info.tags.isEmpty {
                        tags(info.tags)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 14)
            .opacity(info.dimmed ? GalleryThumbnail.dimmed : 1)
            Divider()
        }
        .contentShape(Rectangle())
    }

    private func tags(_ tags: [String]) -> some View {
        FlowRow(spacing: 5, lineSpacing: 5) {
            ForEach(Array(tags.prefix(Self.tagLimit).enumerated()), id: \.offset) { _, tag in
                chip(tag)
            }
            if tags.count > Self.tagLimit {
                chip("+\(tags.count - Self.tagLimit)")
            }
        }
        .padding(.top, 2)
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .lineLimit(1)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    static var placeholder: some View {
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { _ in
                HStack(alignment: .top, spacing: 14) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemFill))
                        .frame(width: coverWidth, height: coverWidth * 3/2)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Loading a gallery title that takes two lines").font(.headline)
                        Text("Loading artist").font(.subheadline)
                        Text("Loading details").font(.footnote)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 14)
                Divider()
            }
        }
        .padding(.horizontal)
        .redacted(reason: .placeholder)
        .shimmering()
    }
}

/// One gallery in the Thumbnail view: a large cover with the whole title and the main details below.
struct GalleryThumbnail: View, Equatable {
    let source: AidokuRunner.Source?
    let manga: AidokuRunner.Manga
    let bookmarked: Bool

    static let minWidth: CGFloat = 135
    static let spacing: CGFloat = 14
    static let lineSpacing: CGFloat = 20
    /// How much of a gallery that was read stays visible, as on Koakuma.
    static let dimmed = 0.4

    nonisolated static func == (left: Self, right: Self) -> Bool {
        left.manga == right.manga && left.bookmarked == right.bookmarked
    }

    /// As many columns as SwiftUI's adaptive grid makes.
    static func columns(in width: CGFloat) -> Int {
        max(1, Int((width + spacing) / (minWidth + spacing)))
    }

    var body: some View {
        let info = GalleryInfo(description: manga.description, tags: manga.tags ?? [])
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(2/3, contentMode: .fit)
                .overlay {
                    GeometryReader { geometry in
                        MangaCoverView(
                            source: source,
                            coverImage: manga.cover ?? "",
                            width: geometry.size.width,
                            height: geometry.size.height,
                            bookmarked: bookmarked
                        )
                    }
                }
                .overlay { GalleryMarks(info: info) }
            VStack(alignment: .leading, spacing: 5) {
                Text(GalleryTitle(manga.title).name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                if let author = manga.authors?.first {
                    Text(author)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                GalleryFacts(info: info, spacing: 7)
                    .font(.caption)
            }
            .multilineTextAlignment(.leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(info.dimmed ? Self.dimmed : 1)
        .contentShape(Rectangle())
    }
}

/// The details both views share: category, language, pages, rating and date.
struct GalleryFacts: View {
    let info: GalleryInfo
    var spacing: CGFloat = 10

    var body: some View {
        FlowRow(spacing: spacing, lineSpacing: 5) {
            if let category = info.category {
                GalleryBadge(text: category, color: info.section == nil ? .accentColor : GalleryBadge.koakuma(category))
            }
            if let section = info.section {
                Text(section)
            }
            if info.flag == nil, let language = info.language {
                Text(language)
            }
            if let pages = info.pages {
                Text(pages == 1 ? "1 page" : "\(pages) pages")
            }
            if let rating = info.rating {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                    Text(String(format: "%.1f", rating)).monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(format: "Rated %.1f of 5", rating))
            }
            if let posted = info.posted {
                Text(GalleryDate.short(posted))
            }
        }
        .foregroundStyle(.primary.opacity(0.85))
    }
}

/// A gallery in the chosen view, for lists that lay out their own cells.
struct GalleryEntry: View {
    let source: AidokuRunner.Source?
    let manga: AidokuRunner.Manga
    let bookmarked: Bool
    let layout: GalleryLayout

    var body: some View {
        switch layout {
            case .thumbnail: GalleryThumbnail(source: source, manga: manga, bookmarked: bookmarked).equatable()
            case .extended: GalleryRow(source: source, manga: manga, bookmarked: bookmarked).equatable()
        }
    }
}

/// Opens a gallery when tapped and offers the Library when held.
struct GalleryButton: View {
    let source: AidokuRunner.Source
    let gallery: AidokuRunner.Manga
    let layout: GalleryLayout
    @Binding var bookmarkedItems: Set<String>

    @EnvironmentObject private var path: NavigationCoordinator

    var body: some View {
        Button {
            path.push(MangaViewController(source: source, manga: gallery, parent: path.rootViewController))
        } label: {
            GalleryEntry(
                source: source,
                manga: gallery,
                bookmarked: bookmarkedItems.contains(gallery.key),
                layout: layout
            )
        }
        .buttonStyle(MangaGridButtonStyle())
        .contextMenu {
            LibraryMenuButton(entry: gallery, bookmarkedItems: $bookmarkedItems, path: path)
        }
    }
}

/// Stands in for a gallery list while it loads.
struct GalleryListPlaceholder: View {
    @AppStorage(GalleryLayout.key) private var layout = GalleryLayout.thumbnail

    var body: some View {
        switch layout {
            case .thumbnail: thumbnails
            case .extended: GalleryRow.placeholder
        }
    }

    private var thumbnails: some View {
        LazyVGrid(columns: GalleryListView.columns, spacing: GalleryThumbnail.lineSpacing) {
            ForEach(0..<8, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemFill))
                        .aspectRatio(2/3, contentMode: .fit)
                    Text("Loading a gallery title").font(.subheadline)
                    Text("Loading details").font(.caption)
                }
            }
        }
        .padding(.horizontal)
        .redacted(reason: .placeholder)
        .shimmering()
    }
}

struct GalleryBadge: View {
    let text: String
    var color = Color.accentColor

    /// The colors Koakuma gives its categories.
    static func koakuma(_ category: String) -> Color {
        switch category {
            case "Doujinshi": Color(red: 217 / 255, green: 119 / 255, blue: 111 / 255)
            case "Manga": Color(red: 217 / 255, green: 163 / 255, blue: 95 / 255)
            case "Artist CG": Color(red: 199 / 255, green: 194 / 255, blue: 91 / 255)
            case "Non-H": Color(red: 127 / 255, green: 196 / 255, blue: 176 / 255)
            case "Cosplay": Color(red: 201 / 255, green: 127 / 255, blue: 180 / 255)
            default: .accentColor
        }
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

enum GalleryDate {
    /// The day, with the year only when it isn't this one.
    static func short(_ date: Date) -> String {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let sameYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
        return date.formatted(sameYear ? format : format.year())
    }
}

/// The full list behind Latest, Popular, Watched, Top and Favorites.
struct GalleryListView: View {
    let source: AidokuRunner.Source
    let entries: [AidokuRunner.Manga]
    @Binding var bookmarkedItems: Set<String>
    let loadMore: () async -> Void

    @AppStorage(GalleryLayout.key) private var layout = GalleryLayout.thumbnail
    @State private var loadingMore = false

    static let columns = [
        GridItem(.adaptive(minimum: GalleryThumbnail.minWidth), spacing: GalleryThumbnail.spacing, alignment: .top)
    ]

    var body: some View {
        Group {
            switch layout {
                case .thumbnail:
                    LazyVGrid(columns: Self.columns, spacing: GalleryThumbnail.lineSpacing) { content }
                case .extended:
                    LazyVStack(spacing: 0) { content }
            }
        }
        .padding([.horizontal, .bottom])
        .onChange(of: entries) { _ in
            loadingMore = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .addToLibrary)) { notification in
            guard let id = notification.object as? MangaIdentifier, id.sourceKey == source.key else { return }
            bookmarkedItems.insert(id.mangaKey)
        }
        .onReceive(NotificationCenter.default.publisher(for: .removeFromLibrary)) { notification in
            guard let id = notification.object as? MangaIdentifier, id.sourceKey == source.key else { return }
            bookmarkedItems.remove(id.mangaKey)
        }
    }

    @ViewBuilder private var content: some View {
        ForEach(entries.indices, id: \.self) { index in
            GalleryButton(source: source, gallery: entries[index], layout: layout, bookmarkedItems: $bookmarkedItems)
        }
        if !loadingMore, !entries.isEmpty {
            Color.clear
                .frame(height: 1)
                .onAppear {
                    loadingMore = true
                    Task { await loadMore() }
                }
        }
    }
}
