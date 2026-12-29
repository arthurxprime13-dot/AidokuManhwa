import AidokuRunner
import SwiftUI

/// The top of a gallery page: the whole title, then the cover with every detail beside it.
struct GalleryHeaderView: View {
    enum ReadState: Equatable {
        case loading, unavailable, locked, start, resume(Int), again

        var title: String {
            switch self {
                case .loading: NSLocalizedString("LOADING_ELLIPSIS")
                case .unavailable: NSLocalizedString("UNAVAILABLE")
                case .locked: NSLocalizedString("ALL_CHAPTERS_LOCKED")
                case .start: NSLocalizedString("START_READING")
                case .resume(let page): "Continue from page \(page)"
                case .again: "Read again"
            }
        }

        var enabled: Bool {
            switch self {
                case .loading, .unavailable, .locked: false
                case .start, .resume, .again: true
            }
        }
    }

    let source: AidokuRunner.Source
    let manga: AidokuRunner.Manga
    let chapter: AidokuRunner.Chapter?
    let read: ReadState
    let transitionNamespace: Namespace.ID
    let openCover: () -> Void
    let search: (String) -> Void
    let openReader: () -> Void

    @EnvironmentObject private var path: NavigationCoordinator

    private static let coverWidth: CGFloat = 128

    var body: some View {
        let info = GalleryInfo(description: manga.description, tags: manga.tags ?? [])
        let language = info.language ?? chapter?.scanlators?.first
        let title = GalleryTitle(
            manga.title,
            known: (manga.authors ?? []) + (manga.artists ?? [])
                + (language.map { $0.components(separatedBy: ", ") } ?? [])
                + info.groups.filter { ["parody", "group", "artist"].contains($0.namespace) }.flatMap(\.names)
        )
        VStack(alignment: .leading, spacing: 16) {
            titleView(title)

            HStack(alignment: .top, spacing: 16) {
                cover
                VStack(alignment: .leading, spacing: 8) {
                    if let category = info.category ?? chapter?.title.map(GalleryInfo.categoryName) {
                        GalleryBadge(text: category)
                    }
                    authors
                    if let rating = info.rating {
                        stars(rating, votes: info.votes)
                    }
                    facts(info, language: language)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button(action: openReader) {
                Text(read.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .opacity(read.enabled ? 1 : 0.5)
            }
            .buttonStyle(.plain)
            .disabled(!read.enabled)
        }
        .textCase(nil)
        .padding(.top, 6)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    private func titleView(_ title: GalleryTitle) -> some View {
        Button {
            search(title.name)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(title.name)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                if let original = title.original {
                    Text(original).font(.subheadline).foregroundStyle(.secondary)
                }
                if !title.notes.isEmpty {
                    Text(title.notes.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var cover: some View {
        Button(action: openCover) {
            MangaCoverView(
                source: source,
                coverImage: manga.cover ?? "",
                width: Self.coverWidth,
                height: Self.coverWidth * 3/2
            )
            .id(manga.cover ?? "")
        }
        .buttonStyle(DarkOverlayButtonStyle())
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .matchedTransitionSourcePlease(id: manga.identifier, in: transitionNamespace)
    }

    @ViewBuilder private var authors: some View {
        if let authors = manga.authors, let first = authors.first {
            if authors.count == 1 {
                Button { show(author: first) } label: { authorLabel(first) }
                    .buttonStyle(.borderless)
            } else {
                // Anthologies can have dozens of artists. The menu lists all of them.
                Menu {
                    ForEach(authors, id: \.self) { author in
                        Button(author) { show(author: author) }
                    }
                } label: {
                    authorLabel(authors.prefix(4).joined(separator: ", ") + (authors.count > 4 ? " +\(authors.count - 4)" : ""))
                }
            }
        }
    }

    private func authorLabel(_ text: String) -> some View {
        Text(text)
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func show(author: String) {
        let controller = MangaListViewController(source: source, title: author)
        controller.getEntries = { [source] page in
            try await source.getSearchMangaList(query: nil, page: page, filters: [.text(id: "author", value: author)])
        }
        path.push(controller)
    }

    private func stars(_ rating: Double, votes: Int?) -> some View {
        FlowRow(spacing: 6, lineSpacing: 2) {
            HStack(spacing: 1) {
                ForEach(0..<5, id: \.self) { index in
                    let part = rating - Double(index)
                    Image(systemName: part >= 0.75 ? "star.fill" : part >= 0.25 ? "star.leadinghalf.filled" : "star")
                }
            }
            .font(.caption)
            .foregroundStyle(.yellow)
            Text(String(format: "%.1f", rating)).fontWeight(.semibold).monospacedDigit()
            if let votes {
                Text(votes == 1 ? "1 vote" : "\(votes) votes").foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: "Rated %.1f of 5", rating) + (votes.map { ", \($0) votes" } ?? ""))
    }

    private func facts(_ info: GalleryInfo, language: String?) -> some View {
        let all: [(String, String?)] = [
            ("Pages", info.pages.map { String($0) }),
            ("Language", language),
            ("Size", info.size),
            ("Favorites", info.favorites.map { $0.formatted() }),
            ("Posted", info.posted.map(GalleryDate.short)),
            ("Uploader", info.uploader),
            ("Visible", info.visible)
        ]
        let rows: [(String, String)] = all.compactMap { name, value in value.map { (name, $0) } }
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(rows, id: \.0) { name, value in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: 72, alignment: .leading)
                    Text(value)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.subheadline)
    }
}

/// Every tag of a gallery, grouped and wrapped. Tapping one lists the galleries that share it.
struct GalleryTagsView: View {
    let source: AidokuRunner.Source
    let groups: [GalleryInfo.Group]

    @EnvironmentObject private var path: NavigationCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tags").font(.title3.weight(.bold))
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.title).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    FlowRow(spacing: 7, lineSpacing: 7) {
                        ForEach(group.names, id: \.self) { name in
                            Button { show(name, query: group.query(name)) } label: {
                                Text(name)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color(uiColor: .secondarySystemFill), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func show(_ name: String, query: String) {
        guard let filter = source.matchingGenreFilter(for: query) else { return }
        let controller = MangaListViewController(source: source, title: name)
        controller.getEntries = { [source] page in
            try await source.getSearchMangaList(query: nil, page: page, filters: [filter])
        }
        path.push(controller)
    }
}
