import AidokuRunner
import SwiftUI

struct FavoriteDiagnosticsView: View {
    let source: AidokuRunner.Source
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var copied = false
    @State private var site = "Not checked"
    @State private var extensionResult = "Not checked"
    @State private var queue = "Reading queue…"
    @State private var cover = "Not checked"
    @State private var reader = "Not checked"
    @State private var disk = "Not checked"
    @State private var samples: [AidokuRunner.Manga] = []
    @State private var sampleIndex = 0
    @State private var grid = "No grid activity"

    private var domain: String {
        switch UserDefaults.standard.string(forKey: "multi.ehentai.domain") {
        case "exhentai.org": return "exhentai.org"
        case "e-hentai.org", nil, "": return "e-hentai.org"
        default: return "Unknown domain"
        }
    }

    private var fields: [String] {
        var names = ["ipb_member_id", "ipb_pass_hash"]
        if domain == "exhentai.org" { names.append("igneous") }
        return names.map { name in
            let input = UserDefaults.standard.string(forKey: "multi.ehentai." + name) ?? ""
            let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
            let state: String
            if value.isEmpty { state = name == "igneous" ? "Optional, blank" : "Missing" }
            else if value.hasPrefix(name + "=") || value.contains(";") ||
                        !value.utf8.allSatisfy({ (33...126).contains($0) }) ||
                        (name == "ipb_member_id" && !value.utf8.allSatisfy({ (48...57).contains($0) })) {
                state = "Check format"
            } else { state = "Present" }
            return name + " · " + state
        }
    }

    private var options: String {
        let settings = AppSettings.downloads
        return [
            settings.background.get() ? "Background on" : "Background off",
            settings.parallel.get() ? "Parallel on" : "Parallel off",
            settings.downloadOnlyOnWifi.get() ? "Wi-Fi only" : "Cellular allowed"
        ].joined(separator: " · ")
    }

    private var report: String {
        (["Aidoku diagnostics · " + domain] + fields +
            ["Aidoku · " + site, "Source · " + extensionResult, "Cover · " + cover, "Ex grid · " + grid,
             "Reader · " + reader, "Saved · " + disk, options, queue]).joined(separator: "\n")
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    Text(domain).font(.headline)
                    ForEach(fields, id: \.self) { field in Text(field) }
                } header: { Text("Account settings") } footer: {
                    Text("Present means a value was saved. Check the connection to test whether the site accepts it.")
                }
                Section {
                    Button {
                        Task { await check() }
                    } label: {
                        if busy {
                            HStack { ProgressView(); Text("Checking…") }
                        } else {
                            Label("Run tests", systemImage: "network")
                        }
                    }.disabled(busy)
                    Text("Aidoku · " + site)
                    Text("Source · " + extensionResult)
                    Text("Cover · " + cover)
                    Text("Ex grid · " + grid)
                    if samples.count > 1 {
                        Picker("Reader sample", selection: $sampleIndex) {
                            ForEach(samples.indices, id: \.self) { index in
                                Text("Favorite #\(index + 1)").tag(index)
                            }
                        }
                        .disabled(busy)
                        .onChange(of: sampleIndex) { _ in reader = "Not checked"; copied = false }
                    }
                    Text("Reader · " + reader)
                    Button("Test first reader page") {
                        Task { await checkReader() }
                    }.disabled(busy || samples.isEmpty)
                } header: { Text("Connection") } footer: {
                    Text("The Ex grid counts cover loads in this session. Run tests checks Favorites, one cover and the newest local download. The reader test requests the selected favorite’s page list and first image and can use image quota. Neither test syncs favorites.")
                }
                Section {
                    Text(disk)
                } header: { Text("Saved downloads") } footer: {
                    Text("Find the chapter under Settings → Downloads → \(source.activeDisplayName). Hold the chapter and choose Share to export it.")
                }
                Section {
                    Text(options)
                    Text(queue)
                } header: { Text("Download queue") } footer: {
                    Text("Only this source’s activity from this app session is shown. Keep Aidoku open while testing one small download.")
                }
                Section {
                    Button {
                        UIPasteboard.general.setItems([["public.utf8-plain-text": report]],
                                                     options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                        copied = true
                    } label: {
                        Label(copied ? "Report copied" : "Copy report", systemImage: "doc.on.doc")
                    }.disabled(busy)
                } footer: {
                    Text("Only the status lines above are copied. No account values, titles, gallery links or image addresses are included.")
                }
            }
            .navigationTitle("Diagnostics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                while !Task.isCancelled {
                    grid = FavoriteCoverLoader.shared.summary()
                    let all = await DownloadManager.shared.getDownloadQueue()
                    let items = all[FavoriteSite.source] ?? []
                    let summary = items.first.map { " · \($0.progress)/\($0.total) pages" } ?? ""
                    queue = "Queued or active · \(items.count)" + summary + "\n" + FavoriteDownloadTrace.shared.summary()
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }.navigationViewStyle(.stack)
    }

    @MainActor private func check() async {
        guard !busy else { return }
        busy = true
        copied = false
        defer { busy = false }
        samples = []
        sampleIndex = 0
        reader = "Not checked"
        cover = "Skipped"
        disk = "Checking…"
        disk = await DownloadManager.shared.favoriteDiskCheck()
        extensionResult = "Skipped"
        guard let client = try? FavoriteSite() else {
            site = "Check the saved account fields and domain. Paste only the values and dismiss the keyboard."
            return
        }
        defer { client.close() }
        site = "Checking website…"
        let result = await client.checkConnection()
        site = result.message
        guard result.ok else { return }
        extensionResult = "Checking source…"
        do {
            let listing = AidokuRunner.Listing(id: "favorites", name: "Favorites", kind: .default)
            let result = try await source.getMangaList(listing: listing, page: 1)
            let covers = result.entries.compactMap { entry -> URL? in
                guard let raw = entry.cover, let url = URL(string: raw), url.scheme == "https", url.host != nil else { return nil }
                return url
            }
            extensionResult = "First page · \(result.entries.count) galleries · \(covers.count) HTTPS covers"
            samples = Array(result.entries.prefix(3))
            guard let url = covers.first else {
                cover = samples.isEmpty ? "No galleries returned" : "No usable cover links"
                return
            }
            cover = "Fetching and decoding…"
            let request = await source.getModifiedImageRequest(url: url, context: nil)
            cover = await FavoriteImageProbe.thumbnail(request).message
        } catch {
            extensionResult = "Favorites failed. Open the Favorites listing for details."
        }
    }

    @MainActor private func checkReader() async {
        guard samples.indices.contains(sampleIndex), !busy else { return }
        let sample = samples[sampleIndex]
        let prefix = "Favorite #\(sampleIndex + 1) · "
        let start = ProcessInfo.processInfo.systemUptime
        func duration() -> String {
            String(Int((ProcessInfo.processInfo.systemUptime - start) * 1000)) + " ms"
        }
        busy = true
        copied = false
        defer { busy = false }
        reader = "Fetching page list…"
        do {
            let pages = try await source.getPageList(manga: sample, chapter: AidokuRunner.Chapter(key: sample.key))
            guard let first = pages.first, case let .url(url, context) = first.content else {
                reader = prefix + "No first image URL in \(pages.count) pages."
                return
            }
            let listTime = duration()
            reader = prefix + "Resolving the first of \(pages.count) pages…"
            let prepared = try await source.getImageRequest(url: url.absoluteString, context: context)
            let (request, original) = await OriginalImages.resolve(prepared)
            if request.url == url && (url.path.hasPrefix("/s/") || url.path.hasPrefix("/mpv/")) {
                reader = prefix + "Viewer returned no direct image link · " + duration()
                return
            }
            let result = await FavoriteImageProbe.run(request)
            reader = prefix + "\(pages.count) pages in \(listTime) · \(original ? "original" : "standard") · " + result
        } catch let error as AidokuRunner.SourceError {
            let message: String
            switch error {
            case .message(let text): message = FavoriteImageProbe.readerIssue(text)
            case .networkError: message = "Source network error"
            case .htmlError: message = "Source HTML parsing failed"
            case .deserializeError: message = "Source response decoding failed"
            case .missingResult: message = "No result from source"
            default: message = "Source runtime error"
            }
            reader = prefix + message + " · " + duration()
        } catch {
            reader = prefix + "Reader request failed · " + duration()
        }
    }
}
