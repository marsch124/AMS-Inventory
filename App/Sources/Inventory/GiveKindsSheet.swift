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
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                    ForEach(ordered(suggested), id: \.self) { k in
                        Button { give(k, to: t) } label: { kindButton(k, suggested: k == suggested) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("kinds-sort-\(k.lowercased().replacingOccurrences(of: " ", with: "-"))")
                    }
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
            Text(ids.isEmpty ? "All things have a kind." : "That was the last one \u{2014} \(given) given.")
                .font(.headline).multilineTextAlignment(.center)
            Button("Done") { dismiss() }.buttonStyle(.borderedProminent).tint(Theme.inventory)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
        .accessibilityIdentifier("kinds-sort-finished")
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
