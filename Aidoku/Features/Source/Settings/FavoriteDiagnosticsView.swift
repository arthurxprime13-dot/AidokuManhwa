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
            ["Aidoku · " + site, "Source · " + extensionResult, options, queue]).joined(separator: "\n")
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
                            Label("Check connection", systemImage: "network")
                        }
                    }.disabled(busy)
                    Text("Aidoku · " + site)
                    Text("Source · " + extensionResult)
                } header: { Text("Connection") } footer: {
                    Text("Reads the first Favorites page on the selected site. If Aidoku recognizes it, the source tries the same page. Does not apply sync changes.")
                }
                Section {
                    Text(options)
                    Text(queue)
                } header: { Text("Download queue") } footer: {
                    Text("Only E-Hentai source activity from this app session is shown. Keep Aidoku open while testing one small download.")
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
            _ = try await source.getMangaList(listing: listing, page: 1)
            extensionResult = "Favorites loaded."
        } catch {
            extensionResult = "Favorites failed. Open the Favorites listing for details."
        }
    }
}
