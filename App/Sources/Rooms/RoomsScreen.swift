import SwiftUI
import PhotosUI
import InventoryCore

/// The first tab: every room as a photo tile with a coloured name strip, the total on top and Scan.
struct RoomsScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.colorScheme) private var scheme
    @State private var search = ""
    @State private var editRoom: Room?
    @State private var showGone = false

    private var rates: Rates { RatesWatch.current }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.gap + 2) {
                    if let note = store.storageNotice {
                        Label(note, systemImage: "icloud").font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("storage-notice")
                    }
                    if search.isEmpty { overview } else { results }
                }
                .padding(Theme.edge)
            }
            .background(Theme.page(scheme))
            .navigationTitle("Rooms")
            .searchable(text: $search, prompt: "Find a thing, brand or serial")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { editRoom = Room(name: "", colour: StarterRooms.colours[store.data.liveRooms.count % StarterRooms.colours.count],
                                             symbol: "square.grid.2x2", rank: (store.data.liveRooms.map(\.rank).max() ?? -1) + 1) } label: {
                        Label("Room", systemImage: "plus")
                    }
                    .accessibilityIdentifier("rooms-add")
                }
            }
            .navigationDestination(for: RoomLink.self) { RoomScreen(link: $0) }
            .sheet(item: $editRoom) { RoomEditSheet(room: $0) }
            .sheet(isPresented: $showGone) { NavigationStack { ThingListPage(title: "Gone", things: store.data.liveThings.filter(\.isGone)) } }
        }
    }

    @ViewBuilder private var overview: some View {
        let total = Value.total(store.data.owned, rates: rates)
        Text("\(total.things) things · \(Money.kr(total.value))")
            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink(Theme.rooms, scheme))
            .accessibilityIdentifier("rooms-total")
        HStack(spacing: Theme.gap) {
            Button { ui.scanning = true } label: { Label("Scan a thing", systemImage: "camera.viewfinder") }
                .buttonStyle(MainButtonStyle(colour: Theme.scan)).accessibilityIdentifier("rooms-scan")
            Button { ui.walking = true } label: { Label("Room walk", systemImage: "video") }
                .buttonStyle(MainButtonStyle(colour: Theme.rooms)).accessibilityIdentifier("rooms-walk")
        }
        if store.data.liveRooms.isEmpty {
            firstStart
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.gap), GridItem(.flexible(), spacing: Theme.gap)], spacing: Theme.gap) {
                ForEach(Array(store.data.liveRooms.enumerated()), id: \.element.id) { n, r in
                    NavigationLink(value: RoomLink(id: r.id)) { RoomTile(room: r, count: count(r.id)) }
                        .buttonStyle(.plain).accessibilityIdentifier("room-tile-\(n)")
                        .contextMenu { Button("Change room", systemImage: "pencil") { editRoom = r } }
                }
                let loose = store.data.owned.filter { $0.room.isEmpty || store.data.room($0.room) == nil }
                if !loose.isEmpty {
                    NavigationLink(value: RoomLink(id: "")) {
                        RoomTile(room: Room(id: "", name: "No room yet", colour: "5F5E5A", symbol: "questionmark.square.dashed", rank: 0),
                                 count: loose.reduce(0) { $0 + $1.count })
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("room-tile-none")
                }
            }
        }
        let gone = store.data.liveThings.filter(\.isGone).count
        if gone > 0 {
            Button { showGone = true } label: {
                Label("Gone: \(gone) things sold, given away or lost", systemImage: "archivebox").font(.subheadline)
            }
            .foregroundStyle(Theme.ink(Theme.gone, scheme)).accessibilityIdentifier("rooms-gone")
        }
    }

    private func count(_ room: String) -> Int { store.data.owned.filter { $0.room == room }.reduce(0) { $0 + $1.count } }

    @ViewBuilder private var firstStart: some View {
        VStack(alignment: .leading, spacing: 8) {
            PartHeading(text: "Start with your rooms", colour: Theme.rooms)
            Text("Add the usual rooms of a Swedish home, or bring everything in from AMS Packing in Settings.").font(.subheadline).foregroundStyle(.secondary)
            Button {
                store.update { d in d.rooms += StarterRooms.rooms() }
                ui.say("11 rooms added. Change or remove any of them.")
            } label: { Label("Add the usual rooms", systemImage: "house") }
                .buttonStyle(MainButtonStyle(colour: Theme.rooms)).accessibilityIdentifier("rooms-starter")
            Button { ui.tab = .settings } label: { Label("Bring in from AMS Packing", systemImage: "square.and.arrow.down") }
                .font(.subheadline.weight(.semibold)).accessibilityIdentifier("rooms-from-packing")
        }
        .padding(10).background(Theme.wash(Theme.rooms, scheme), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }

    @ViewBuilder private var results: some View {
        let q = search.lowercased()
        let found = store.data.liveThings.filter { t in
            [t.name, t.brand, t.model, t.serial, t.spot, t.kind, t.shop, t.note, t.labelCode].contains { $0.lowercased().contains(q) }
        }
        if found.isEmpty {
            Text("Nothing found for “\(search)”.").foregroundStyle(.secondary).padding(.top, 20)
        } else {
            ForEach(found) { t in ThingRow(thing: t, showRoom: true) }
        }
    }
}

struct RoomLink: Hashable { let id: String }

/// A room as a tile: its photo (or its colour with its symbol), a coloured strip with the name and count.
struct RoomTile: View {
    @EnvironmentObject var store: Store
    let room: Room
    let count: Int
    var body: some View {
        let colour = Color(hex: room.colour)
        ZStack(alignment: .bottom) {
            Group {
                if !room.photo.isEmpty, let img = FileCache.shared.image(room.photo, store: store, side: 180) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    colour.opacity(0.28).overlay(Image(systemName: room.symbol).font(.system(size: 38)).foregroundStyle(colour))
                }
            }
            .frame(height: 104).frame(maxWidth: .infinity).clipped().contentShape(Rectangle())
            HStack(spacing: 5) {
                Image(systemName: room.symbol).font(.footnote.weight(.semibold))
                Text(room.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 2)
                Text("\(count)").font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 5)
            .frame(maxWidth: .infinity).background(colour)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(room.name), \(count) things")
    }
}

/// One thing in a list: first photo, name, brand and model (or room), value today, and its marks.
struct ThingRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.colorScheme) private var scheme
    let thing: Thing
    var showRoom = false
    var body: some View {
        Button { ui.open(thing.id, store: store) } label: {
            HStack(spacing: 8) {
                ThingImage(thing: thing, side: 40)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(thing.name).font(.body).foregroundStyle(.primary).lineLimit(1)
                        if thing.count > 1 { Text("× \(thing.count)").font(.subheadline).foregroundStyle(.secondary) }
                    }
                    let sub = showRoom ? [store.data.room(thing.room)?.name ?? "", thing.spot].filter { !$0.isEmpty }.joined(separator: " · ")
                                       : [thing.spot, thing.brandModel].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !sub.isEmpty { Text(sub).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 4)
                if thing.lent != nil {
                    Label("Lent", systemImage: "person.2.fill").labelStyle(.iconOnly).foregroundStyle(Theme.gone)
                        .accessibilityLabel("Lent out")
                }
                if let g = thing.gone {
                    Text(g.how.word).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink(Theme.gone, scheme))
                } else if let v = Value.today(thing, rates: RatesWatch.current) {
                    Text(Money.kr(v)).font(.subheadline).foregroundStyle(Theme.ink(Theme.money, scheme)).monospacedDigit()
                }
            }
            .padding(.vertical, 3).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("thing-row-\(thing.name.lowercased().replacingOccurrences(of: " ", with: "-"))")
    }
}

/// A plain list of things with a heading (Gone, No room yet, the claim-ready list …).
struct ThingListPage: View {
    let title: String
    let things: [Thing]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List(things) { ThingRow(thing: $0, showRoom: true) }
            .listStyle(.plain)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("list-done") } }
    }
}

/// One room: its things grouped by spot, the room's total, a new thing straight into this room.
struct RoomScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.colorScheme) private var scheme
    let link: RoomLink
    @State private var edit: Room?

    var body: some View {
        let room = store.data.room(link.id)
        let colour = Color(hex: room?.colour ?? "5F5E5A")
        let things = store.data.owned.filter { link.id.isEmpty ? ($0.room.isEmpty || store.data.room($0.room) == nil) : $0.room == link.id }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let spots = (room?.spots ?? []) + Set(things.map(\.spot)).filter { s in !s.isEmpty && !(room?.spots ?? []).contains(s) }.sorted()
        List {
            Section {
                let total = Value.total(things, rates: RatesWatch.current)
                HStack {
                    Text("\(total.things) things · \(Money.kr(total.value))").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink(colour, scheme))
                    Spacer()
                    Button {
                        ui.startNew(Thing(name: "", room: link.id), store: store)
                    } label: { Label("New thing", systemImage: "plus") }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink(colour, scheme)).accessibilityIdentifier("room-new-thing")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("room-total")
            }
            ForEach(spots, id: \.self) { s in
                let inSpot = things.filter { $0.spot == s }
                if !inSpot.isEmpty {
                    Section { ForEach(inSpot) { ThingRow(thing: $0) } } header: { PartHeading(text: s, colour: colour) }
                }
            }
            let rest = things.filter { $0.spot.isEmpty }
            if !rest.isEmpty {
                Section { ForEach(rest) { ThingRow(thing: $0) } } header: { if !spots.isEmpty { PartHeading(text: "No spot", colour: colour) } }
            }
            if things.isEmpty {
                Text("No things here yet. Tap New thing, or Scan on Rooms.").foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(room?.name ?? "No room yet")
        .toolbar {
            if let room {
                ToolbarItem(placement: .primaryAction) {
                    Button("Change") { edit = room }.accessibilityIdentifier("room-edit")
                }
            }
        }
        .sheet(item: $edit) { RoomEditSheet(room: $0) }
        .tint(Theme.tint(colour))
    }
}

/// Make or change a room: name, colour, symbol, photo and spots. Cancel and Save.
struct RoomEditSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.dismiss) private var dismiss
    @State var room: Room
    @State private var newSpot = ""
    @State private var pick: PhotosPickerItem?
    @State private var askRemove = false
    private let symbols = ["fork.knife", "sofa", "bed.double", "desktopcomputer", "shower", "door.left.hand.open", "washer", "archivebox",
                           "wrench.and.screwdriver", "car", "leaf", "cabinet", "figure.and.child.holdinghands", "tv", "books.vertical", "square.grid.2x2"]
    private var isNew: Bool { store.data.room(room.id) == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Kitchen", text: $room.name).accessibilityIdentifier("room-name")
                }
                Section("Colour") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6)) {
                        ForEach(StarterRooms.colours, id: \.self) { c in
                            Circle().fill(Color(hex: c)).frame(width: 30, height: 30)
                                .overlay { if room.colour == c { Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(.white) } }
                                .onTapGesture { room.colour = c }
                                .accessibilityAddTraits(.isButton).accessibilityLabel("Colour \(c)")
                        }
                    }
                }
                Section("Symbol") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6)) {
                        ForEach(symbols, id: \.self) { s in
                            IconBadge(symbol: s, colour: room.symbol == s ? Color(hex: room.colour) : .gray.opacity(0.5), size: 34)
                                .onTapGesture { room.symbol = s }.accessibilityAddTraits(.isButton)
                        }
                    }
                }
                Section("Photo of the room") {
                    if !room.photo.isEmpty { FilePicture(name: room.photo).frame(maxHeight: 140) }
                    PhotosPicker(selection: $pick, matching: .images) { Label(room.photo.isEmpty ? "Add a photo" : "Another photo", systemImage: "photo") }
                        .accessibilityIdentifier("room-photo")
                    if !room.photo.isEmpty { Button("Remove the photo", role: .destructive) { room.photo = "" } }
                }
                Section {
                    ForEach(room.spots, id: \.self) { Text($0) }
                        .onDelete { room.spots.remove(atOffsets: $0) }
                        .onMove { room.spots.move(fromOffsets: $0, toOffset: $1) }
                    HStack {
                        TextField("Top shelf", text: $newSpot).accessibilityIdentifier("room-spot-new")
                        Button("Add") { addSpot() }.disabled(newSpot.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("room-spot-add")
                    }
                } header: { Text("Spots in this room") } footer: { Text("Drag to change the order. Swipe left to remove a spot.") }
                if !isNew {
                    Section {
                        Button("Remove this room", role: .destructive) { askRemove = true }.accessibilityIdentifier("room-remove")
                    } footer: { Text("Its things stay, under No room yet.") }
                }
            }
            .navigationTitle(isNew ? "New room" : "Change room").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).accessibilityIdentifier("room-cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { addSpot(); store.save(room); dismiss() }
                        .disabled(room.name.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("room-save")
                }
            }
            .onChange(of: pick) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        room.photo = store.storeFile(img.jpegForFiles(), ext: "jpg")
                    }
                }
            }
            .confirmationDialog("Remove \(room.name)?", isPresented: $askRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { store.remove(roomID: room.id); dismiss() }
            } message: { Text("Its things stay, under No room yet.") }
        }
    }
    private func addSpot() {
        let s = newSpot.trimmingCharacters(in: .whitespaces)
        if !s.isEmpty && !room.spots.contains(s) { room.spots.append(s) }
        newSpot = ""
    }
}

extension UIImage {
    /// A photo as it is kept: longest side at most 1600 points, JPEG.
    func jpegForFiles() -> Data {
        let side = max(size.width, size.height)
        let img = side > 1600 ? (preparingThumbnail(of: CGSize(width: size.width * 1600 / side, height: size.height * 1600 / side)) ?? self) : self
        return img.jpegData(compressionQuality: 0.75) ?? Data()
    }
}
