import SwiftUI

struct FavoriteSyncView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var includeUnfiled = false
    @State private var preferLocal = false
    @State private var plan: FavoritePlan?
    @State private var past: FavoriteState?
    @State private var busy = false
    @State private var status = ""
    @State private var problem = ""
    @State private var confirm = false
    @State private var reset = false
    @State private var allowEmpty = false

    var body: some View {
        NavigationView {
            List {
                Section {
                    Toggle("Also upload unlinked Library entries to slot 1", isOn: $includeUnfiled)
                    Toggle("Prefer Aidoku for conflicting edits", isOn: $preferLocal)
                } header: {
                    Text("Two-way favorites sync")
                } footer: {
                    Text("Run this when you want to sync. Rename categories on the website. In Library, assign one Ex category to add or move a favorite. Remove a linked book from Library to unfavorite it on the website. The website wins conflicts by default.")
                }
                .disabled(busy)
                Section {
                    if busy {
                        HStack { ProgressView(); Text(status) }
                    } else {
                        Button("Preview changes") { Task { await run(apply: false) } }
                        if !status.isEmpty { Text(status).foregroundColor(.secondary) }
                    }
                    if !problem.isEmpty { Text(problem).foregroundColor(.red) }
                } footer: {
                    Text("Only this source participates. First sync keeps existing entries. An unfiled book stays private unless linked or included above. Category names and titles can appear in your Library and its backups.")
                }
                if let plan, !busy {
                    preview(plan)
                }
                Section {
                    Button("Reset sync history", role: .destructive) { reset = true }.disabled(busy)
                } footer: {
                    Text("Reset after switching accounts. Review the linked categories before applying.")
                }
            }
            .navigationTitle("Favorites sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.disabled(busy)
                }
            }
            .onChange(of: includeUnfiled) { _ in plan = nil; status = "" }
            .onChange(of: preferLocal) { _ in plan = nil; status = "" }
            .alert("Reset sync history?", isPresented: $reset) {
                Button("Reset", role: .destructive) {
                    do {
                        try FavoriteLibrary.reset()
                        plan = nil
                        problem = ""
                        status = "History cleared. No favorites were changed."
                    } catch { problem = "Could not reset sync history." }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This forgets the last comparison. Your Library and website stay unchanged. Existing Ex categories can be matched on the next preview.")
            }
        }
        .navigationViewStyle(.stack)
        .interactiveDismissDisabled(busy)
    }

    @ViewBuilder private func preview(_ plan: FavoritePlan) -> some View {
        let writes = plan.changes.filter(\.toSite).count
        let siteDeletes = plan.changes.filter { $0.toSite && $0.target == nil }.count
        let localDeletes = plan.changes.filter { !$0.toSite && $0.target == nil }.count
        let removes = siteDeletes + localDeletes > 0
        Section {
            Text("Website changes: \(writes) • Library changes: \(plan.changes.count - writes)")
            Text("Remove \(siteDeletes) website favorites and \(localDeletes) Library entries")
                .foregroundColor(removes ? .red : .secondary)
            if plan.requiresEmptyConfirmation {
                Toggle("I checked the empty list and want to remove the linked entries", isOn: $allowEmpty)
            }
            Button("Apply sync", role: removes ? .destructive : nil) { confirm = true }
                .disabled(plan.requiresEmptyConfirmation && !allowEmpty)
                .alert("Apply the reviewed changes?", isPresented: $confirm) {
                    Button("Apply", role: removes ? .destructive : nil) { Task { await run(apply: true) } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This will update the ten linked categories and make \(writes) website changes. \(siteDeletes) website favorites (including their notes) and \(localDeletes) Library entries will be removed.")
                }
        } header: { Text("Review") }
        Section("Website categories") {
            ForEach(plan.remote.labels.indices, id: \.self) { index in
                VStack(alignment: .leading) {
                    Text(plan.remote.labels[index])
                    if plan.local.labels[index] != plan.remote.labels[index] {
                        Text("Renames \(plan.local.labels[index])").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
        }
        Section("Gallery changes") {
            ForEach(plan.changes) { change in
                VStack(alignment: .leading, spacing: 4) {
                    Text(change.item.title).lineLimit(2)
                    let place = change.toSite ? "Website" : "Library"
                    let action = change.target.map { plan.remote.labels[$0] } ?? "Remove"
                    Text("\(change.conflict ? "Conflict • " : "")\(place) → \(action)")
                        .font(.caption).foregroundColor(change.target == nil ? .red : .secondary)
                }
            }
        }
    }

    @MainActor private func run(apply: Bool) async {
        guard !busy else { return }
        busy = true
        problem = ""
        defer { busy = false }
        var wrote = false
        do {
            let site = try FavoriteSite()
            defer { site.close() }
            let history = try FavoriteLibrary.history()
            if let history, history.owner != site.owner { throw FavoriteIssue.account }
            status = "Checking website categories…"
            let remote = try await site.read()
            let local = try await FavoriteLibrary.read(past: history, remote: remote)
            if !apply {
                allowEmpty = false
                past = history
                plan = try FavoritePlan.make(owner: site.owner, past: history, local: local, remote: remote,
                                             includeUnfiled: includeUnfiled, preferLocal: preferLocal)
                status = "\(site.origin) • \(remote.entries.count) favorites"
                return
            }
            guard let reviewed = plan, history == past, reviewed.result.owner == site.owner,
                  reviewed.local.sameMembership(as: local), reviewed.remote.sameMembership(as: remote) else {
                throw FavoriteIssue.stale
            }
            guard !reviewed.requiresEmptyConfirmation || allowEmpty else { throw FavoriteIssue.invalid }
            let writes = reviewed.changes.filter(\.toSite).sorted { $0.target != nil && $1.target == nil }
            for (index, action) in writes.enumerated() {
                status = "Updating website \(index + 1) of \(writes.count)…"
                wrote = true
                try await site.write(action)
            }
            if wrote {
                status = "Verifying website…"
                let verified = try await site.read()
                guard verified.slots == reviewed.result.slots, verified.labels == reviewed.result.labels else {
                    throw FavoriteIssue.save
                }
            }
            status = "Updating Library…"
            try await FavoriteLibrary.apply(reviewed, past: history)
            plan = nil
            status = "Synced \(reviewed.result.slots.count) favorites in 10 categories."
        } catch {
            plan = nil
            status = ""
            problem = (wrote ? FavoriteIssue.save : (error as? FavoriteIssue ?? .network)).rawValue
        }
    }
}
