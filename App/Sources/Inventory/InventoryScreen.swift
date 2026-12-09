import SwiftUI
import InventoryCore

/// The first tab (0.4, his verdict of 9 Dec 2026 on 0.3: "only an idiot lists hundreds of items on the front page").
/// A front page that sends him somewhere, like Apple's Home and Music: one slim totals line, a big search,
/// what needs him (only when something does), Rooms as large cards, Kinds as a short coloured list, and
/// "All things A–Z" last. Typing in the search shows the matching things instead.
struct InventoryScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var search = ""
    @State private var path = NavigationPath()
    @State private var sorting = false

    private var rates: Rates { RatesWatch.current }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let note = store.storageNotice {
                    Label(note, systemImage: "icloud").font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("storage-notice").plainRow()
                }
                SearchField(text: $search, prompt: "Where is\u{2026}?", id: "inventory-search").plainRow(top: 4)
                if store.data.owned.isEmpty {
                    empty.plainRow()
                } else if !query.isEmpty {
                    results
                } else {
                    front
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 10)
            .scrollContentBackground(.hidden)
            .background(Theme.page(scheme))
            .navigationTitle("Inventory")
            .navigationDestination(for: RoomLink.self) { RoomScreen(link: $0) }
            .navigationDestination(for: ThingsLink.self) { ThingsScreen(link: $0) }
            .sheet(isPresented: $sorting) { GiveKindsSheet() }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { ui.scanning = true } label: { Label("Scan a thing", systemImage: "camera.viewfinder") }
                            .accessibilityIdentifier("inventory-add-scan")
                        Button { ui.walking = true } label: { Label("Room walk", systemImage: "video") }
                            .accessibilityIdentifier("inventory-add-walk")
                        Button { ui.startNew(Thing(name: ""), store: store) } label: { Label("Type it in", systemImage: "keyboard") }
                            .accessibilityIdentifier("inventory-add-type")
                    } label: { Label("Add", systemImage: "plus").labelStyle(.titleAndIcon) }
                    .accessibilityIdentifier("inventory-add")
                }
            }
        }
    }

    private var query: String { search.trimmingCharacters(in: .whitespaces).lowercased() }

    // MARK: Front page

    @ViewBuilder private var front: some View {
        let total = Value.total(store.data.owned, rates: rates)
        Text("\(total.things) things \u{00B7} worth \(Money.kr(total.value))")
            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            .accessibilityIdentifier("inventory-total-things").plainRow()

        needs.plainRow()

        PartHeading(text: "Rooms", colour: Theme.rooms).plainRow(top: 10)
        rooms.plainRow(edge: 0)

        PartHeading(text: "Kinds", colour: Theme.inventory).plainRow(top: 12)
        kinds.plainRow()
        let noKind = store.data.owned.filter { $0.kind.isEmpty }.count
        if noKind > 0 {
            Button { sorting = true } label: {
                needPill("square.grid.3x3.fill", "Give kinds to \(noKind) thing\(noKind == 1 ? "" : "s")", Theme.inventory)
            }
            .buttonStyle(.plain).accessibilityIdentifier("inventory-give-kinds").plainRow(top: 6)
        }

        NavigationLink(value: ThingsLink(kind: .all)) {
            HStack(spacing: 10) {
                IconBadge(symbol: "list.bullet", colour: Theme.inventory, size: 30)
                Text("All things A\u{2013}Z").font(.body.weight(.medium)).foregroundStyle(.primary)
                Spacer()
                Text("\(total.things)").foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .accessibilityIdentifier("inventory-all")
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 10, leading: Theme.edge + 4, bottom: 6, trailing: Theme.edge + 4))
    }

    /// What needs him: amber = needs a look (opens Look after), brown = lent out. Shown only when there is any.
    @ViewBuilder private var needs: some View {
        let look = LookAfter.items(store.data, days: 0).count
        let lent = store.data.owned.filter { $0.lent != nil }.count
        if look > 0 || lent > 0 {
            HStack(spacing: Theme.gap) {
                if look > 0 {
                    Button { ui.tab = .lookAfter } label: {
                        needPill("wrench.and.screwdriver.fill", "\(look) need\(look == 1 ? "s" : "") a look", Theme.lookAfter)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("inventory-total-look").accessibilityHint("Opens Look after")
                }
                if lent > 0 {
                    Button { path.append(ThingsLink(kind: .lent)) } label: {
                        needPill("person.2.fill", "\(lent) lent out", Theme.lent)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("inventory-lent")
                }
            }
        }
    }

    private func needPill(_ symbol: String, _ text: String, _ colour: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
            Text(text).font(.subheadline.weight(.semibold))
            Image(systemName: "chevron.right").font(.caption.weight(.bold))
        }
        .foregroundStyle(Theme.ink(colour, scheme))
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(Theme.wash(colour, scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: Rooms — large cards side by side

    private var rooms: some View {
        let loose = store.data.owned.filter { $0.room.isEmpty || store.data.room($0.room) == nil }
        let wide = sizeClass == .regular
        let cards = Group {
                ForEach(Array(store.data.liveRooms.enumerated()), id: \.element.id) { i, r in
                    Button { path.append(RoomLink(id: r.id)) } label: {
                        RoomCard(name: r.name, symbol: r.symbol, colour: Color(hex: r.colour), photo: r.photo, count: count(store.data.owned.filter { $0.room == r.id }))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("inventory-room-\(i)")
                }
                if !loose.isEmpty {
                    Button { path.append(RoomLink(id: "")) } label: {
                        RoomCard(name: "No room yet", symbol: "questionmark.square.dashed", colour: Theme.settings, photo: "", count: count(loose))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("inventory-room-none")
                }
        }
        // 0.5: on iPad and Mac the cards wrap into rows (one row ran off the edge, half the window empty);
        // on iPhone they stay one row to swipe.
        return Group {
            if wide {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) { cards }
                    .environment(\.roomCardFlexible, true)
                    .padding(.horizontal, Theme.edge + 4)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { cards }.padding(.horizontal, Theme.edge + 4)
                }
            }
        }
    }

    // MARK: Kinds — a short coloured list in two columns

    private var kinds: some View {
        let byKind = Dictionary(grouping: store.data.owned) { $0.kind.isEmpty ? "" : $0.kind }
        let names = byKind.keys.sorted { a, b in a.isEmpty ? false : b.isEmpty ? true : a < b }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible())], spacing: 0) {
            ForEach(names, id: \.self) { k in
                NavigationLink(value: ThingsLink(kind: .kind(k))) {
                    HStack(spacing: 9) {
                        IconBadge(symbol: k.isEmpty ? "questionmark.square.dashed" : Kinds.symbol(k),
                                  colour: k.isEmpty ? Theme.settings : Theme.kind(k), size: 30)
                        Text(k.isEmpty ? "No kind yet" : k).font(.body).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 2)
                        Text("\(count(byKind[k] ?? []))").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("inventory-kind-\(k.isEmpty ? "none" : k.lowercased().replacingOccurrences(of: " ", with: "-"))")
            }
        }
    }

    /// Pieces, like the total (a pair of × 2 counts 2).
    private func count(_ things: [Thing]) -> Int { things.reduce(0) { $0 + $1.count } }

    // MARK: Search results

    @ViewBuilder private var results: some View {
        let found = store.data.owned.filter { t in
            [t.name, t.brand, t.model, t.serial, t.spot, t.kind, t.shop, t.note, t.labelCode,
             store.data.room(t.room)?.name ?? ""].contains { $0.lowercased().contains(query) }
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if found.isEmpty {
            Text("Nothing found for \u{201C}\(search)\u{201D}.").font(.subheadline).foregroundStyle(.secondary)
                .accessibilityIdentifier("inventory-none").plainRow()
        } else {
            ForEach(found) { ThingRow(thing: $0, showRoom: true) }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 3, leading: Theme.edge + 4, bottom: 3, trailing: Theme.edge + 4))
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            PartHeading(text: "No things yet", colour: Theme.inventory)
            Text("Add your first thing with + Add: scan it, walk a room, or type it in. Things in AMS Packing show up here by themselves.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("inventory-empty")
    }
}

/// A room on the front page: a large card in the room's colour (soft top-to-bottom shade) with its big sign,
/// or its photo with a dark shade under the words; name and number of things at the bottom.
private struct RoomCardFlexibleKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// In the wide-screen grid a room card fills its column instead of the fixed 150 points.
    var roomCardFlexible: Bool { get { self[RoomCardFlexibleKey.self] } set { self[RoomCardFlexibleKey.self] = newValue } }
}

struct RoomCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.roomCardFlexible) private var flexible
    let name: String
    let symbol: String
    let colour: Color
    let photo: String
    let count: Int

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if !photo.isEmpty, let img = FileCache.shared.image(photo, store: store, side: 320) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(minWidth: 0, maxWidth: flexible ? .infinity : 150, minHeight: 112, maxHeight: 112).clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            } else {
                LinearGradient(colors: [colour.mix(with: .white, by: 0.25), colour], startPoint: .top, endPoint: .bottom)
                Image(systemName: symbol).font(.system(size: 34, weight: .medium)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(11)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text("\(count) thing\(count == 1 ? "" : "s")").font(.caption).opacity(0.9).monospacedDigit()
            }
            .foregroundStyle(.white).padding(10)
        }
        .frame(minWidth: flexible ? 0 : 150, maxWidth: flexible ? .infinity : 150, minHeight: 112, maxHeight: 112)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(count) things")
    }
}

/// A list of things opened from the front page: one kind, the lent-out things, or all of them A–Z.
struct ThingsLink: Hashable {
    enum Which: Hashable { case all, lent, kind(String) }
    let kind: Which
}

struct ThingsScreen: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    let link: ThingsLink

    var body: some View {
        let things = list
        List {
            if link.kind == .all {
                let byLetter = Dictionary(grouping: things) { t -> String in
                    let f = t.name.trimmingCharacters(in: .whitespaces).prefix(1).uppercased()
                    return f.isEmpty || !f.first!.isLetter ? "#" : f
                }
                ForEach(byLetter.keys.sorted { a, b in a == "#" ? false : b == "#" ? true : a < b }, id: \.self) { l in
                    Section {
                        ForEach(byLetter[l]!) { ThingRow(thing: $0, showRoom: true) }.listRowBackground(Color.clear)
                    } header: { PartHeading(text: l, colour: Theme.inventory) }
                }
            } else if things.isEmpty {
                Text(link.kind == .lent ? "No thing is lent out." : "No things of this kind.").font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear)
            } else {
                ForEach(things) { ThingRow(thing: $0, showRoom: true) }.listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.page(scheme))
        .navigationTitle(title)
        .accessibilityIdentifier("things-screen")
    }

    private var title: String {
        switch link.kind { case .all: "All things"; case .lent: "Lent out"; case .kind(let k): k.isEmpty ? "No kind yet" : k }
    }

    private var list: [Thing] {
        let owned = store.data.owned
        let l: [Thing]
        switch link.kind {
        case .all: l = owned
        case .lent: l = owned.filter { $0.lent != nil }
        case .kind(let k): l = owned.filter { $0.kind == k }
        }
        return l.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

private extension View {
    /// A row with no background or line, tight to the page edge.
    func plainRow(top: CGFloat = 3, edge: CGFloat = Theme.edge + 4) -> some View {
        self.listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: top, leading: edge, bottom: 3, trailing: edge))
    }
}
