import SwiftUI
import AidokuRunner
import SafariServices

struct GalleryPreviewsView<Actions: View>: View, Equatable {
    let source: AidokuRunner.Source
    let manga: AidokuRunner.Manga
    let bookmarked: Bool
    /// False until the gallery is ready to read.
    let ready: Bool
    /// Everything the actions menu depends on. Anything else must not rebuild it while it's open.
    let actionsState: String
    let toggleLibrary: () async -> Void
    let open: (Int) -> Void
    @ViewBuilder let actions: () -> Actions

    @State private var index = 0
    @State private var refresh = 0
    @State private var batch: FavoriteGallery?
    @State private var membership = FavoriteGallery.Membership.unknown
    @State private var tiles: [Int: UIImage] = [:]
    @State private var failed = Set<Int>()
    @State private var loaded: String?
    @State private var issue: String?
    @State private var picking = false
    @State private var saving = false
    @State private var feedback: String?
    @State private var categories: [String] = []
    @State private var account: String?
    @State private var confirmingRemoval = false
    @EnvironmentObject private var path: NavigationCoordinator
    // Not AppStorage: this key contains dots, which makes SwiftUI redraw on every saved setting.
    @State private var domain = FavoriteNavigation.domain

    nonisolated static func == (left: Self, right: Self) -> Bool {
        left.manga == right.manga && left.bookmarked == right.bookmarked && left.ready == right.ready
            && left.actionsState == right.actionsState && left.source === right.source
    }

    private var key: String { manga.key }

    private var token: String { "\(domain)-\(key)-\(index)-\(refresh)" }

    var body: some View {
        let _ = ActivityMonitor.redraw("gallery")
        let info = GalleryInfo(description: manga.description, tags: manga.tags ?? [])
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                favoriteButton
                libraryButton
                if let url = manga.url {
                    websiteButton(url)
                }
                GalleryMenu(state: actionsState, actions: actions).equatable().disabled(!ready)
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            if !info.groups.isEmpty {
                GalleryTagsView(source: source, groups: info.groups).padding(.vertical, 8)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Pages").font(.title3.weight(.bold))
                if let first = batch?.previews.first, let last = batch?.previews.last {
                    Text("\(first.id)–\(last.id)" + (info.pages.map { " of \($0)" } ?? ""))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                navigation
            }
            if let issue {
                Text(issue).font(.callout).foregroundStyle(.secondary)
                Button("Retry") { refresh += 1 }.buttonStyle(.bordered)
            } else if let batch {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 160), spacing: 8)], spacing: 8) {
                    ForEach(batch.previews) { item in
                        Button { open(item.id) } label: {
                            GalleryTile(id: item.id, image: tiles[item.id], failed: failed.contains(item.id)).equatable()
                        }
                            .buttonStyle(.plain)
                            .disabled(!ready)
                            .accessibilityLabel("Open page \(item.id)")
                    }
                }
                if !failed.isEmpty {
                    Text("Some previews are unavailable. Tap a page number to open it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if index > 0 || batch.next != nil {
                    HStack { Spacer(); navigation; Spacer() }
                }
            } else {
                ProgressView("Loading previews…").frame(maxWidth: .infinity).padding()
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .task(id: token) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: DispatchQueue.main)) { _ in
            let selected = FavoriteNavigation.domain
            if domain != selected { domain = selected }
        }
        .onChange(of: domain) { _ in
            index = 0
            membership = .unknown
            feedback = nil
        }
        .sheet(isPresented: $picking) { categoryPicker }
    }

    private var navigation: some View {
        HStack(spacing: 12) {
            Button { index -= 1 } label: {
                Image(systemName: "chevron.left").frame(width: 32, height: 32)
            }
            .disabled(index == 0 || (batch == nil && issue == nil))
            .accessibilityLabel("Previous previews")
            Button { if let next = batch?.next { index = next } } label: {
                Image(systemName: "chevron.right").frame(width: 32, height: 32)
            }
            .disabled(batch?.next == nil)
            .accessibilityLabel("Next previews")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    @ViewBuilder private var favoriteButton: some View {
        if case .saved(let name) = membership {
            GalleryActionLabel(title: "Favorite", image: "heart.fill", active: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("In website favorites, \(name)")
        } else {
            Button {
                categories = []
                account = nil
                feedback = nil
                picking = true
            } label: {
                GalleryActionLabel(title: saving ? "Saving…" : "Favorite", image: "heart")
            }
            .buttonStyle(.plain)
            .disabled(saving)
            .accessibilityLabel("Add to website favorites")
        }
    }

    private var message: String? {
        if let feedback { return feedback }
        if case .saved(let name) = membership { return "In your website favorites: \(name)" }
        return nil
    }

    private var libraryButton: some View {
        Button {
            if bookmarked && TrackerManager.shared.isTracking(mangaId: manga.identifier) {
                confirmingRemoval = true
            } else {
                Task { await toggleLibrary() }
            }
        } label: {
            GalleryActionLabel(title: "Library", image: bookmarked ? "bookmark.fill" : "bookmark", active: bookmarked)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(bookmarked ? "Remove from Library" : "Add to Library")
        .alert(NSLocalizedString("REMOVE_FROM_LIBRARY_CONFIRM"), isPresented: $confirmingRemoval) {
            Button(NSLocalizedString("CANCEL"), role: .cancel) {}
            Button(NSLocalizedString("REMOVE"), role: .destructive) {
                Task { await toggleLibrary() }
            }
        } message: {
            Text(NSLocalizedString("REMOVE_FROM_LIBRARY_CONFIRM_TEXT"))
        }
    }

    private func websiteButton(_ url: URL) -> some View {
        Button {
            guard url.scheme == "https" || url.scheme == "http" else { return }
            path.present(SFSafariViewController(url: url))
        } label: {
            GalleryActionLabel(title: "Website", image: "safari")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open on the website")
    }

    private var categoryPicker: some View {
        NavigationView {
            List {
                Section {
                    if let feedback {
                        Text(feedback).foregroundStyle(.secondary)
                    } else if categories.isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        ForEach(categories.indices, id: \.self) { slot in
                            Button(categories[slot]) {
                                guard !saving else { return }
                                saving = true
                                picking = false
                                Task { await save(slot) }
                            }
                        }
                    }
                } header: {
                    Text("Choose a category on \(domain)")
                } footer: {
                    Text("Choosing a category saves this gallery on the website. Use Sync website favorites to bring it into your Library.")
                }
            }
            .navigationTitle("Add to Favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { picking = false }
                }
            }
            .task {
                do {
                    let site = try FavoriteSite()
                    defer { site.close() }
                    let names = try await site.galleryCategories()
                    try Task.checkCancellation()
                    account = site.owner
                    categories = names
                } catch {
                    if !Task.isCancelled { feedback = "Couldn’t load your categories. Check your source account and connection." }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func save(_ slot: Int) async {
        defer { saving = false }
        let finish = ActivityLog.begin("Gallery · add to website category \(slot + 1)")
        do {
            let site = try FavoriteSite()
            defer { site.close() }
            guard account == site.owner else { throw FavoriteIssue.account }
            membership = try await site.addGallery(key: key, slot: slot)
            finish("confirmed by the website")
            feedback = "Saved on \(domain)."
            NotificationCenter.default.post(name: .init("refresh-content"), object: nil)
        } catch FavoriteIssue.stale {
            finish("not sent, already a favorite or unclear")
            feedback = "Couldn’t confirm this is a new favorite. No changes sent. Check the gallery on the website."
            refresh += 1
        } catch {
            finish("could not be confirmed")
            feedback = "Couldn’t verify the save. Check your website Favorites before retrying."
        }
    }

    private func load() async {
        // The row can reappear after scrolling or closing the reader. Keep what is already shown.
        let token = token
        guard loaded != token else { return }
        loaded = nil
        batch = nil
        tiles = [:]
        failed = []
        issue = nil
        let finish = ActivityLog.begin("Gallery · previews, set \(index + 1)")
        do {
            let site = try FavoriteSite(allowPublicGallery: true)
            defer { site.close() }
            let page = try await site.gallery(key: key, index: index)
            try Task.checkCancellation()
            batch = page
            if !saving { membership = page.membership }
            await loadTiles(page.previews)
            if Task.isCancelled {
                finish("cancelled")
            } else {
                loaded = token
                finish("\(tiles.count) shown, \(failed.count) failed")
            }
        } catch {
            finish(Task.isCancelled ? "cancelled" : "failed (\((error as? FavoriteIssue).map { "\($0)" } ?? "connection"))")
            if !Task.isCancelled { issue = "Couldn’t load gallery previews. You can still use the reader or the gallery actions menu." }
        }
    }

    private func loadTiles(_ previews: [FavoriteGallery.Preview]) async {
        failed = Set(previews.filter { $0.url == nil }.map(\.id))
        // Fetch each sheet once, even when it contains many thumbnails.
        let sheets = Dictionary(grouping: previews.filter { $0.url != nil }, by: { $0.url! })
        await withTaskGroup(of: (items: [FavoriteGallery.Preview], tiles: [Int: UIImage], message: String).self) { group in
            for (url, items) in sheets {
                guard !Task.isCancelled else { return }
                let request = await source.getModifiedImageRequest(url: url, context: nil)
                guard request.url == url else {
                    failed.formUnion(items.map(\.id))
                    continue
                }
                group.addTask {
                    let result = if items.contains(where: { $0.crop != nil }) {
                        await FavoriteImageProbe.previewSheet(request)
                    } else {
                        await FavoriteImageProbe.thumbnail(request)
                    }
                    guard let image = result.image else { return (items, [:], result.message) }
                    return (items, GallerySheet.cut(image, for: items), result.message)
                }
            }
            for await result in group {
                guard !Task.isCancelled else { return }
                tiles.merge(result.tiles) { $1 }
                failed.formUnion(result.items.map(\.id).filter { result.tiles[$0] == nil })
                ActivityLog.note("Gallery · image for \(result.items.count) pages · \(result.message)")
            }
        }
    }
}

/// Rebuilding an open menu makes its items fade out and in, so only a real change may do it.
private struct GalleryMenu<Actions: View>: View, Equatable {
    let state: String
    @ViewBuilder let actions: () -> Actions

    nonisolated static func == (left: Self, right: Self) -> Bool { left.state == right.state }

    var body: some View {
        let _ = ActivityMonitor.redraw("menu")
        Menu(content: actions) {
            GalleryActionLabel(title: "More", image: "ellipsis")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Gallery actions and downloads")
    }
}

private struct GalleryActionLabel: View {
    let title: String
    let image: String
    var active = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: image).font(.body.weight(.semibold)).frame(height: 22)
            Text(title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(active ? Color.white : Color.accentColor)
        .frame(maxWidth: .infinity, minHeight: 58)
        .background(
            active ? Color.accentColor : Color(uiColor: .secondarySystemFill),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .contentShape(Rectangle())
    }
}

private struct GalleryTile: View, Equatable {
    let id: Int
    let image: UIImage?
    let failed: Bool

    nonisolated static func == (left: Self, right: Self) -> Bool {
        left.id == right.id && left.image === right.image && left.failed == right.failed
    }

    var body: some View {
        let _ = ActivityMonitor.redraw("tiles")
        Color(uiColor: .secondarySystemBackground)
            .aspectRatio(0.72, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else if failed {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text(String(id))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.black.opacity(0.72), in: Capsule())
                    .padding(5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// Not part of a view, so it never runs on the main thread.
private enum GallerySheet {
    /// Unpacks the shared sheet once, away from the interface, and draws a small image for each page.
    /// Cropping while drawing made iOS unpack the whole sheet again for every thumbnail.
    static func cut(_ sheet: CGImage, for items: [FavoriteGallery.Preview]) -> [Int: UIImage] {
        guard let raster = unpacked(sheet) else { return [:] }
        var result: [Int: UIImage] = [:]
        for item in items {
            guard let part = item.crop.map({ raster.cropping(to: $0) }) ?? raster else { continue }
            let scale = min(1, 640 / CGFloat(max(part.width, part.height)))
            let size = CGSize(width: max(1, CGFloat(part.width) * scale), height: max(1, CGFloat(part.height) * scale))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            result[item.id] = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                UIImage(cgImage: part).draw(in: CGRect(origin: .zero, size: size))
            }
        }
        return result
    }

    private static func unpacked(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }
}
