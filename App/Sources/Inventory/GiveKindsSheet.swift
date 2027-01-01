import SwiftUI
import InventoryCore

/// "Give kinds" (0.5, his yes of 9 Dec 2026 — 370 of 437 things had no kind): one thing at a time,
/// every kind as a big coloured button; a tap saves that kind and shows the next thing at once.
/// The kind the name suggests comes first with the word "Suggested" (no ring — the ring means claim-ready). Skip leaves it, Back undoes the last one.
struct GiveKindsSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    /// The things without a kind when the page opened, A–Z; the list stays put while he works through it.
    @State private var ids: [String] = []
    @State private var at = 0
    /// What each step did, for Back: the thing's id and whether a kind was given (false = skipped).
    @State private var steps: [(id: String, gave: Bool)] = []
    @State private var given = 0
    /// "Give all suggested kinds" (0.6): what it did, for its Undo — thing id and the kind it gave.
    @State private var bulk: [(id: String, kind: String)] = []
    @State private var askBulk = false
    @State private var askNewKind = false
    @State private var newKind = ""
    /// 0.6.2: typed over the kind tiles; empty again for the next thing.
    @State private var search = ""

    private var thing: Thing? {
        guard at < ids.count else { return nil }
        return store.data.liveThings.first { $0.id == ids[at] }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let t = thing { page(t) } else { finished }
            }
            .background(Theme.page(scheme))
            .navigationTitle("Give kinds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("kinds-sort-done")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back") { back() }
                        .disabled(steps.isEmpty).accessibilityIdentifier("kinds-sort-back")
                }
            }
        }
        .onChange(of: thing?.id) { search = "" }
        .confirmationDialog("Give \(suggestions.count) things their suggested kind?", isPresented: $askBulk, titleVisibility: .visible) {
            Button("Give \(suggestions.count) suggested kinds") { giveAllSuggested() }
                .accessibilityIdentifier("kinds-bulk-confirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Each gets the kind its name points to. Undo takes them all back.")
        }
        .alert("New kind", isPresented: $askNewKind) {
            TextField("For example Camping", text: $newKind).accessibilityIdentifier("kinds-new-name")
            Button("Cancel", role: .cancel) { newKind = "" }
            Button("Add and give") { addNewKind() }.accessibilityIdentifier("kinds-new-save")
        } message: {
            Text("The new kind is added to your kinds and given to this thing.")
        }
        .onAppear {
            if ids.isEmpty {
                ids = store.data.owned.filter { $0.kind.isEmpty }
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }.map(\.id)
            }
        }
    }

    private func page(_ t: Thing) -> some View {
        let suggested = Kinds.guess(name: t.name)
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(at + 1) of \(ids.count)  \u{00B7}  \(given) given")
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    .accessibilityIdentifier("kinds-sort-counter")
                bulkBar
                HStack(spacing: 12) {
                    photo(t)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.name.isEmpty ? "No name" : t.name).font(.title3.weight(.semibold)).lineLimit(2)
                        let room = store.data.room(t.room)?.name ?? ""
                        if !room.isEmpty || !t.spot.isEmpty {
                            Text([room, t.spot].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("kinds-sort-thing")
                Text("Tap its kind \u{2014} it is saved and the next thing comes.")
                    .font(.footnote).foregroundStyle(.secondary)
                if store.data.kindList.count > Picks.shortest || !search.isEmpty {
                    SearchField(text: $search, prompt: "Find a kind", id: "kinds-sort-search")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                    ForEach(Picks.matching(ordered(suggested), search) { $0 }, id: \.self) { k in
                        Button { give(k, to: t) } label: { kindButton(k, suggested: k == suggested) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("kinds-sort-\(k.lowercased().replacingOccurrences(of: " ", with: "-"))")
                    }
                    Button { newKind = ""; askNewKind = true } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "plus").font(.system(size: 26, weight: .medium))
                            Text("New kind").font(.footnote.weight(.semibold))
                        }
                        .foregroundStyle(Theme.ink(Theme.inventory, scheme))
                        .frame(maxWidth: .infinity, minHeight: 74)
                        .background(Theme.wash(Theme.inventory, scheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("kinds-sort-new")
                }
                Button { skip(t) } label: {
                    Label("Skip", systemImage: "forward").font(.body.weight(.medium))
                        .frame(maxWidth: .infinity).padding(.vertical, 9)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain).accessibilityIdentifier("kinds-sort-skip")
            }
            .padding(Theme.edge + 4)
        }
    }

    /// The suggested kind first, then the rest in his order.
    private func ordered(_ suggested: String?) -> [String] {
        let l = store.data.kindList
        guard let s = suggested, l.contains(s) else { return l }
        return [s] + l.filter { $0 != s }
    }

    private func kindButton(_ k: String, suggested: Bool) -> some View {
        let c = Theme.kind(k)
        return VStack(spacing: 4) {
            Image(systemName: Kinds.symbol(k)).font(.system(size: 26, weight: .medium))
            Text(k).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            if suggested { Text("Suggested").font(.caption2.weight(.bold)).opacity(0.95) }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 74)
        .background(c, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityLabel(suggested ? "\(k), suggested" : k)
    }

    @ViewBuilder private func photo(_ t: Thing) -> some View {
        if let p = t.photos.first, let img = FileCache.shared.image(p, store: store, side: 240) {
            Image(uiImage: img).resizable().scaledToFill().frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            IconBadge(symbol: "shippingbox", colour: Theme.settings, size: 84)
        }
    }

    private var finished: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundStyle(Theme.inventory)
            Text(given > 0 ? "Done \u{2014} \(given) given." : ids.isEmpty ? "All things have a kind." : "That was the last one.")
                .font(.headline).multilineTextAlignment(.center)
            Button("Done") { dismiss() }.buttonStyle(.borderedProminent).tint(Theme.inventory)
            if !bulk.isEmpty {
                Button("Undo the \(bulk.count) suggested kinds") { undoBulk() }.accessibilityIdentifier("kinds-bulk-undo-end")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
        .accessibilityIdentifier("kinds-sort-finished")
    }

    /// Things still ahead (from the current one on) whose name suggests a kind.
    private var suggestions: [(Thing, String)] {
        ids.dropFirst(at).compactMap { id in
            guard let t = store.data.liveThings.first(where: { $0.id == id }), t.kind.isEmpty,
                  let k = Kinds.guess(name: t.name), store.data.kindList.contains(k) else { return nil }
            return (t, k)
        }
    }

    /// Top of the page: "Give all suggested kinds (N)" while there are any; after using it, Undo.
    @ViewBuilder private var bulkBar: some View {
        if !bulk.isEmpty {
            HStack {
                Text("\(bulk.count) given their suggested kind.").font(.subheadline)
                Spacer()
                Button("Undo") { undoBulk() }.font(.subheadline.weight(.semibold)).accessibilityIdentifier("kinds-bulk-undo")
            }
            .padding(10)
            .background(Theme.wash(Theme.inventory, scheme), in: RoundedRectangle(cornerRadius: 10))
        } else {
            let n = suggestions.count
            if n > 1 {
                Button { askBulk = true } label: {
                    Label("Give all suggested kinds (\(n))", systemImage: "checkmark.rectangle.stack.fill")
                        .font(.body.weight(.semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(Theme.inventory, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain).accessibilityIdentifier("kinds-bulk")
            }
        }
    }

    /// Gives every suggested kind at once; the page then goes on with the things that had no suggestion.
    private func giveAllSuggested() {
        let done = suggestions
        for (t, k) in done { var n = t; n.kind = k; store.save(n) }
        bulk = done.map { ($0.0.id, $0.1) }
        given += done.count
        let gone = Set(bulk.map(\.id))
        let ahead = ids.dropFirst(at).filter { !gone.contains($0) }
        ids = Array(ids.prefix(at)) + ahead   // the given ones leave the queue; Undo puts them back here
        steps.removeAll()   // Back works one by one again from here; Undo takes the whole batch back
    }

    private func undoBulk() {
        for b in bulk {
            if var t = store.data.liveThings.first(where: { $0.id == b.id }), t.kind == b.kind { t.kind = ""; store.save(t) }
        }
        given -= bulk.count
        let back = Set(bulk.map(\.id))
        ids = Array(ids.prefix(at)) + bulk.map(\.id) + ids.dropFirst(at).filter { !back.contains($0) }
        bulk = []
    }

    /// A kind he types here is added to his kinds (like Settings › Kinds) and given to this thing.
    private func addNewKind() {
        let k = newKind.trimmingCharacters(in: .whitespaces); newKind = ""
        guard !k.isEmpty, let t = thing else { return }
        var l = store.data.kindList
        if !l.contains(where: { $0.caseInsensitiveCompare(k) == .orderedSame }) {
            l.append(k); store.update { $0.kinds = l; $0.kindsChangedAt = Moment.text(.now) }
        }
        give(l.first { $0.caseInsensitiveCompare(k) == .orderedSame } ?? k, to: t)
    }

    private func give(_ k: String, to t: Thing) {
        var n = t; n.kind = k; store.save(n)
        steps.append((t.id, true)); given += 1; at += 1
    }

    private func skip(_ t: Thing) { steps.append((t.id, false)); at += 1 }

    /// Back: one thing earlier; a kind given there is taken away again.
    private func back() {
        guard let last = steps.popLast() else { return }
        if last.gave, var t = store.data.liveThings.first(where: { $0.id == last.id }) {
            t.kind = ""; store.save(t); given -= 1
        }
        at = max(0, at - 1)
    }
}
