import SwiftUI
import InventoryCore

/// The first tab (0.3, his ask of 9 Dec 2026: "It is called inventory — but there is not even a page with inventories"):
/// every thing in one list — three totals on top, one search, four ways to show it, + Add.
struct InventoryScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.colorScheme) private var scheme
    @State private var search = ""
    @State private var show: Show = .all

    enum Show: String, CaseIterable, Identifiable {
        case all = "All", room = "By room", kind = "By kind", lent = "Lent out"
        var id: String { rawValue }
        var key: String { switch self { case .all: "all"; case .room: "room"; case .kind: "kind"; case .lent: "lent" } }
    }

    private var rates: Rates { RatesWatch.current }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let note = store.storageNotice {
                        Label(note, systemImage: "icloud").font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("storage-notice")
                    }
                    totals
                    chips
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 3, leading: Theme.edge, bottom: 3, trailing: Theme.edge))
                .listRowSeparator(.hidden)

                let found = filtered
                if store.data.owned.isEmpty {
                    empty
                } else if found.isEmpty {
                    Text(search.isEmpty ? "No thing is lent out." : "Nothing found for \u{201C}\(search)\u{201D}.")
                        .font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear)
                        .accessibilityIdentifier("inventory-none")
                } else {
                    ForEach(groups(found), id: \.id) { g in
                        Section {
                            ForEach(g.things) { ThingRow(thing: $0, showRoom: show != .room) }
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets(top: 3, leading: Theme.edge + 4, bottom: 3, trailing: Theme.edge + 4))
                        } header: {
                            HStack(spacing: 8) {
                                if let sym = g.symbol { IconBadge(symbol: sym, colour: g.colour, size: 26) }
                                PartHeading(text: g.title, colour: g.colour)
                                Text("\(g.things.reduce(0) { $0 + $1.count })").font(.subheadline.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(Theme.ink(g.colour, scheme))
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 10)
            .scrollContentBackground(.hidden)
            .background(Theme.page(scheme))
            .navigationTitle("Inventory")
            .searchable(text: $search, prompt: "Search \(Value.total(store.data.owned, rates: rates).things) things")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { ui.scanning = true } label: { Label("Scan a thing", systemImage: "camera.viewfinder") }
                            .accessibilityIdentifier("inventory-add-scan")
                        Button { ui.walking = true } label: { Label("Room walk", systemImage: "video") }
                            .accessibilityIdentifier("inventory-add-walk")
                        Button { ui.startNew(Thing(name: ""), store: store) } label: { Label("Type it in", systemImage: "keyboard") }
                            .accessibilityIdentifier("inventory-add-type")
                    } label: { Label("Add", systemImage: "plus") .labelStyle(.titleAndIcon) }
                    .accessibilityIdentifier("inventory-add")
                }
            }
        }
    }

    // MARK: Totals

    private var totals: some View {
        let total = Value.total(store.data.owned, rates: rates)
        let look = LookAfter.items(store.data, days: 0).count
        return HStack(spacing: Theme.gap) {
            tile("Things", "\(total.things)", "shippingbox.fill", Theme.inventory, "inventory-total-things")
            tile("Worth today", Money.kr(total.value), "banknote.fill", Theme.money, "inventory-total-worth")
            Button { ui.tab = .lookAfter } label: { tile("Need a look", "\(look)", "wrench.and.screwdriver.fill", Theme.lookAfter, "inventory-total-look") }
                .buttonStyle(.plain).accessibilityHint("Opens Look after")
        }
    }

    /// A total: a large sign in its colour, the figure under it, the word under that — no box around it.
    private func tile(_ label: String, _ figure: String, _ symbol: String, _ colour: Color, _ id: String) -> some View {
        VStack(spacing: 3) {
            IconBadge(symbol: symbol, colour: colour, size: 46)
            Text(figure).font(.headline).monospacedDigit().foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(Theme.ink(colour, scheme))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    // MARK: Ways to show

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.gap) {
                ForEach(Show.allCases) { s in
                    let on = s == show
                    Button { show = s } label: {
                        Text(s.rawValue).font(.subheadline.weight(on ? .semibold : .regular))
                            .foregroundStyle(on ? .white : Theme.ink(Theme.inventory, scheme))
                            .padding(.horizontal, 11).padding(.vertical, 4)
                            .background(on ? Theme.inventory : Theme.wash(Theme.inventory, scheme), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("inventory-show-\(s.key)")
                }
            }
        }
    }

    // MARK: The list

    private var filtered: [Thing] {
        var list = store.data.owned
        if show == .lent { list = list.filter { $0.lent != nil } }
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            list = list.filter { t in
                [t.name, t.brand, t.model, t.serial, t.spot, t.kind, t.shop, t.note, t.labelCode,
                 store.data.room(t.room)?.name ?? ""].contains { $0.lowercased().contains(q) }
            }
        }
        return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private struct Group { var id: String { key ?? title }; var key: String? = nil; var title: String; var colour: Color; var things: [Thing]; var symbol: String? = nil }

    private func groups(_ things: [Thing]) -> [Group] {
        switch show {
        case .all, .lent:
            // A–Z with a letter heading, like Contacts.
            let byLetter = Dictionary(grouping: things) { t -> String in
                let f = t.name.trimmingCharacters(in: .whitespaces).prefix(1).uppercased()
                return f.isEmpty || !f.first!.isLetter ? "#" : f
            }
            return byLetter.keys.sorted { a, b in a == "#" ? false : b == "#" ? true : a < b }
                .map { Group(title: $0, colour: Theme.inventory, things: byLetter[$0]!) }
        case .room:
            var out = store.data.liveRooms.compactMap { r -> Group? in
                let ts = things.filter { $0.room == r.id }
                return ts.isEmpty ? nil : Group(key: r.id, title: r.name, colour: Color(hex: r.colour), things: ts, symbol: r.symbol)
            }
            let loose = things.filter { $0.room.isEmpty || store.data.room($0.room) == nil }
            if !loose.isEmpty { out.append(Group(title: "No room yet", colour: Theme.settings, things: loose, symbol: "questionmark.square.dashed")) }
            return out
        case .kind:
            let byKind = Dictionary(grouping: things) { $0.kind.isEmpty ? "No kind yet" : $0.kind }
            return byKind.keys.sorted { a, b in a == "No kind yet" ? false : b == "No kind yet" ? true : a < b }
                .map { Group(title: $0, colour: Theme.kind($0), things: byKind[$0]!, symbol: Kinds.symbol($0)) }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            PartHeading(text: "No things yet", colour: Theme.inventory)
            Text("Add your first thing with + Add: scan it, walk a room, or type it in. Things in AMS Packing show up here by themselves.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .listRowBackground(Color.clear)
        .accessibilityIdentifier("inventory-empty")
    }
}
