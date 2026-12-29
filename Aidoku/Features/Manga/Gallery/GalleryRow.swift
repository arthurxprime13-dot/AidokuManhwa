import AidokuRunner
import SwiftUI

/// One gallery in a list, with its whole title and the details the website shows beside the cover.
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
                    details(info)
                    if !info.tags.isEmpty {
                        tags(info.tags)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 14)
            Divider()
        }
        .contentShape(Rectangle())
    }

    private func details(_ info: GalleryInfo) -> some View {
        FlowRow(spacing: 10, lineSpacing: 5) {
            if let category = info.category {
                GalleryBadge(text: category)
            }
            if let language = info.language {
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
        .font(.footnote)
        .foregroundStyle(.primary.opacity(0.85))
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

struct GalleryBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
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

    @State private var loadingMore = false
    @EnvironmentObject private var path: NavigationCoordinator

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(entries.indices, id: \.self) { index in
                let entry = entries[index]
                Button {
                    path.push(MangaViewController(source: source, manga: entry, parent: path.rootViewController))
                } label: {
                    GalleryRow(source: source, manga: entry, bookmarked: bookmarkedItems.contains(entry.key)).equatable()
                }
                .buttonStyle(MangaGridButtonStyle())
                .contextMenu {
                    LibraryMenuButton(entry: entry, bookmarkedItems: $bookmarkedItems, path: path)
                }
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
}
