import SwiftUI
import AidokuRunner

struct GalleryPreviewsView<Actions: View>: View {
    let source: AidokuRunner.Source
    let key: String
    let open: (Int) -> Void
    @ViewBuilder let actions: () -> Actions

    @State private var index = 0
    @State private var refresh = 0
    @State private var batch: FavoriteGallery?
    @State private var membership = FavoriteGallery.Membership.unknown
    @State private var images: [URL: UIImage] = [:]
    @State private var failedImages = Set<URL>()
    @State private var issue: String?
    @State private var picking = false
    @State private var saving = false
    @State private var feedback: String?
    @State private var categories: [String] = []
    @State private var account: String?
    @AppStorage(FavoriteNavigation.domainKey) private var domain = "e-hentai.org"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                favoriteButton
                Menu(content: actions) {
                    Image(systemName: "ellipsis.circle")
                        .font(.title2)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Gallery actions and downloads")
            }
            if let feedback {
                Text(feedback).font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Text("Gallery").font(.headline)
                if let first = batch?.previews.first, let last = batch?.previews.last {
                    Text("\(first.id)–\(last.id)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                navigation
            }
            if let issue {
                Text(issue).font(.callout).foregroundStyle(.secondary)
                Button("Retry") { refresh += 1 }.buttonStyle(.bordered)
            } else if let batch {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 94, maximum: 160), spacing: 8)], spacing: 8) {
                    ForEach(batch.previews) { item in
                        Button { open(item.id) } label: { tile(item) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open page \(item.id)")
                    }
                }
                if !failedImages.isEmpty || batch.previews.contains(where: { $0.url == nil }) {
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
        .task(id: "\(domain)-\(key)-\(index)-\(refresh)") { await load() }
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
            Label(name, systemImage: "heart.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("In website favorites, \(name)")
        } else {
            Button {
                categories = []
                account = nil
                feedback = nil
                picking = true
            } label: {
                Label(saving ? "Saving…" : "Add to Favorites", systemImage: "heart")
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(saving)
        }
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
        do {
            let site = try FavoriteSite()
            defer { site.close() }
            guard account == site.owner else { throw FavoriteIssue.account }
            membership = try await site.addGallery(key: key, slot: slot)
            feedback = "Saved on \(domain)."
            NotificationCenter.default.post(name: .init("refresh-content"), object: nil)
        } catch FavoriteIssue.stale {
            feedback = "Couldn’t confirm this is a new favorite. No changes sent. Check the gallery on the website."
            refresh += 1
        } catch {
            feedback = "Couldn’t verify the save. Check your website Favorites before retrying."
        }
    }

    private func tile(_ item: FavoriteGallery.Preview) -> some View {
        Color(uiColor: .secondarySystemBackground)
            .aspectRatio(0.72, contentMode: .fit)
            .overlay {
                if let url = item.url, let image = images[url] {
                    Image(uiImage: cropped(image, region: item.crop)).resizable().scaledToFit()
                } else if let url = item.url, !failedImages.contains(url) {
                    ProgressView()
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text(String(item.id))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.black.opacity(0.72), in: Capsule())
                    .padding(5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func cropped(_ image: UIImage, region: CGRect?) -> UIImage {
        guard let region, let cg = image.cgImage, let result = cg.cropping(to: region) else { return image }
        return UIImage(cgImage: result)
    }

    private func load() async {
        batch = nil
        images = [:]
        failedImages = []
        issue = nil
        do {
            let site = try FavoriteSite(allowPublicGallery: true)
            defer { site.close() }
            let page = try await site.gallery(key: key, index: index)
            try Task.checkCancellation()
            batch = page
            if !saving { membership = page.membership }
            // Fetch each sheet once, even when it contains many thumbnails.
            var seen = Set<URL>()
            let urls = page.previews.compactMap(\.url).filter { seen.insert($0).inserted }
            await withTaskGroup(of: (URL, FavoriteImageProbe.Result).self) { group in
                for url in urls {
                    guard !Task.isCancelled else { return }
                    let request = await source.getModifiedImageRequest(url: url, context: nil)
                    guard request.url == url else { failedImages.insert(url); continue }
                    let sheet = page.previews.contains { $0.url == url && $0.crop != nil }
                    group.addTask {
                        let result = if sheet {
                            await FavoriteImageProbe.previewSheet(request)
                        } else {
                            await FavoriteImageProbe.thumbnail(request)
                        }
                        return (url, result)
                    }
                }
                for await (url, result) in group {
                    guard !Task.isCancelled else { return }
                    if let image = result.image {
                        images[url] = UIImage(cgImage: image)
                    } else {
                        failedImages.insert(url)
                    }
                }
            }
        } catch {
            if !Task.isCancelled { issue = "Couldn’t load gallery previews. You can still use the reader or the gallery actions menu." }
        }
    }
}
