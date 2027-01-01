import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import InventoryCore

/// A thing's page: photos, where it lives, Details, Papers, Care and Spare parts, and More for the rarer parts.
/// Everything is changed on a copy; Save keeps it, Cancel (Escape on the Mac) leaves it as it was.
struct ThingPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    /// AMS Packing's lists and kits holding this thing; nil until looked up (or for a thing not saved yet).
    @State private var packingLists: [String]?
    @State private var t: Thing
    let isNew: Bool
    @State private var photoPick: [PhotosPickerItem] = []
    @State private var paperPick: PhotosPickerItem?
    @State private var paperKind: PaperKind = .receipt
    @State private var takingPhoto = false
    @State private var takingPaper = false
    @State private var pickingPDF = false
    @State private var viewing: String?
    @State private var sheet: MoreSheet?
    @State private var askRemove = false
    @State private var newCare = ""
    @State private var newCareDays = 91
    @State private var newPart = ""
    @State private var newPartMonths = 0
    @State private var cleaning = false
    @State private var pickingRoom = false
    @State private var pickingKind = false

    enum MoreSheet: String, Identifiable { case gone, lent, sell, claim, label, lookalikes; var id: String { rawValue } }

    init(draft: ThingDraft) { _t = State(initialValue: draft.thing); isNew = draft.isNew }

    private var rates: Rates { RatesWatch.current }
    private var room: Room? { store.data.room(t.room) }
    private var colour: Color { room.map { Color(hex: $0.colour) } ?? Theme.rooms }

    var body: some View {
        NavigationStack {
            pickers(page)
        }
        .tint(Theme.tint(colour))
        .task { packingLists = store.packingLists(t.id) }
        .onReceive(store.$data) { _ in packingLists = store.packingLists(t.id) }   // iCloud brought Packing's lists in later
    }

    private var page: some View {
            Form {
                marks
                photosSection
                whereSection
                detailsSection
                papersSection
                careSection
                partsSection
                moreSection
            }
            .navigationTitle(isNew ? "New thing" : (t.name.isEmpty ? "Thing" : t.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.keyboardShortcut(pickingRoom || pickingKind ? nil : .cancelAction).accessibilityIdentifier("thing-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.bold().disabled(t.name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("thing-save")
                }
            }
            .sheet(item: $sheet) { s in
                switch s {
                case .gone: GoneSheet(thing: $t)
                case .lent: LentSheet(thing: $t)
                case .sell: SellAdPage(thing: t)
                case .claim: ClaimLetterPage(thing: t)
                case .label: LabelPage(thing: $t)
                case .lookalikes: LookAlikesPage()
                }
            }
    }

    private func pickers<V: View>(_ v: V) -> some View {
        v
            .sheet(item: Binding(get: { viewing.map { FileName(name: $0) } }, set: { viewing = $0?.name })) { f in FileViewer(name: f.name) }
            .sheet(isPresented: $takingPhoto) { PhotoTaker { img in addPhoto(img) } }
            .sheet(isPresented: $takingPaper) { PhotoTaker { img in addPaper(img.jpegForFiles(), ext: "jpg", name: "") } }
            .fileImporter(isPresented: $pickingPDF, allowedContentTypes: [.pdf, .image]) { r in
                guard case .success(let url) = r else { return }
                let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    addPaper(data, ext: url.pathExtension.lowercased() == "pdf" ? "pdf" : "jpg", name: url.lastPathComponent)
                }
            }
            .onChange(of: photoPick) { _, items in
                Task {
                    for item in items { if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { addPhoto(img) } }
                    photoPick = []
                }
            }
            .onChange(of: paperPick) { _, item in
                Task { if let d = try? await item?.loadTransferable(type: Data.self), let img = UIImage(data: d) { addPaper(img.jpegForFiles(), ext: "jpg", name: "") }; paperPick = nil }
            }
            .confirmationDialog("Remove \(t.name)?", isPresented: $askRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    if let why = store.cannotRemove(t.id) { ui.say(why); return }
                    store.remove(thingID: t.id); dismiss(); ui.say("\(t.name) removed.", undo: { [t] in var back = t; back.meta.deletedAt = nil; store.save(back) })
                }
            } message: { Text("A thing you sold or gave away is better marked Gone, so it stays in the insurance list's year.") }
    }

    // MARK: Parts of the page

    @ViewBuilder private var marks: some View {
        if let g = t.gone {
            Label("\(g.how.word) on \(Day.words(g.on))" + (g.soldFor.map { " for \(Money.kr($0))" } ?? ""), systemImage: "archivebox")
                .foregroundStyle(Theme.ink(Theme.gone, scheme)).accessibilityIdentifier("thing-gone-line")
        }
        if let l = t.lent {
            Label("Lent to \(l.to) since \(Day.words(l.on))", systemImage: "person.2.fill")
                .foregroundStyle(Theme.ink(Theme.lent, scheme)).accessibilityIdentifier("thing-lent-line")
        }
        // 0.2.1: which of AMS Packing's lists and kits the thing is on (the same thing, shared).
        if let lists = packingLists {
            Label(lists.isEmpty ? "Seen in Packing: on no packing list" : "Seen in Packing: " + lists.joined(separator: ", "), systemImage: "suitcase")
                .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("thing-packing-line")
        }
    }

    private var photosSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    photoThumbs
                    if t.photos.count < 5 { addPhotoButtons }
                }
            }
            if let first = t.photos.first {
                Button {
                    cleaning = true
                    Task {
                        if let d = store.fileData(first), let img = UIImage(data: d), let cut = await See.cutout(img) { t.cutout = store.storeFile(cut, ext: "jpg") }
                        else { ui.say("No single thing could be cut out of that photo.", colour: Theme.warn) }
                        cleaning = false
                    }
                } label: {
                    Label(t.cutout.isEmpty ? (cleaning ? "Cutting out…" : "Clean photo for the lists") : "Clean photo made", systemImage: "wand.and.stars")
                }
                .disabled(cleaning || !t.cutout.isEmpty).accessibilityIdentifier("thing-cutout")
            }
        } footer: { Text("The first photo shows in lists. Touch and hold a photo to show it first or remove it.") }
    }
    @State private var pickLibrary = false

    @ViewBuilder private var photoThumbs: some View {
                    ForEach(Array(t.photos.enumerated()), id: \.element) { n, name in
                        Button { viewing = name } label: { FileThumb(name: name, side: 84) }
                            .buttonStyle(.plain).accessibilityIdentifier("thing-photo-\(n)")
                            .contextMenu {
                                if n > 0 { Button("Show first", systemImage: "arrow.left.to.line") { t.photos.move(fromOffsets: [n], toOffset: 0); t.cutout = "" } }
                                Button("Remove", systemImage: "trash", role: .destructive) { t.photos.remove(at: n); if n == 0 { t.cutout = "" } }
                            }
                    }
    }

    @ViewBuilder private var addPhotoButtons: some View {
                        Menu {
                            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                Button("Take a photo", systemImage: "camera") { takingPhoto = true }
                            }
                        } label: {
                            VStack(spacing: 2) { Image(systemName: "camera.fill").font(.title3); Text("Photo").font(.footnote.weight(.semibold)) }
                                .foregroundStyle(.white).frame(width: 84, height: 84).background(colour, in: RoundedRectangle(cornerRadius: 12))
                        } primaryAction: {
                            if UIImagePickerController.isSourceTypeAvailable(.camera) { takingPhoto = true } else { pickLibrary = true }
                        }
                        .accessibilityIdentifier("thing-photo-add")
                        PhotosPicker(selection: $photoPick, maxSelectionCount: 5 - t.photos.count, matching: .images) {
                            VStack(spacing: 2) { Image(systemName: "photo.on.rectangle").font(.title3); Text("Library").font(.footnote.weight(.semibold)) }
                                .foregroundStyle(Theme.ink(colour, scheme)).frame(width: 84, height: 84)
                                .background(Theme.wash(colour, scheme), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .accessibilityIdentifier("thing-photo-library")
                        }

    private var whereSection: some View {
        Section {
            TextField("Name, such as Espresso machine", text: $t.name).font(.headline).accessibilityIdentifier("thing-name")
            pickRow(FieldLabel("Room", "house", colour), value: room?.name ?? "No room yet", key: "thing-room",
                    items: Picks.rooms(store.data.liveRooms), chosen: t.room, isOpen: $pickingRoom) { t.room = $0 }
            HStack {
                FieldLabel("Spot", "mappin", colour)
                TextField("Top shelf", text: $t.spot).multilineTextAlignment(.trailing).accessibilityIdentifier("thing-spot")
            }
            if let spots = room?.spots, !spots.isEmpty, !spots.contains(t.spot) || t.spot.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack { ForEach(spots, id: \.self) { s in Button(s) { t.spot = s }.buttonStyle(.bordered).font(.footnote) } }
                }
            }
            pickRow(FieldLabel("Kind", "square.grid.2x2", colour), value: t.kind.isEmpty ? "No kind" : t.kind, key: "thing-kind",
                    items: Picks.kinds(store.data.kindList, chosen: t.kind), chosen: t.kind, isOpen: $pickingKind) { t.kind = $0 }
        }
    }

    /// A form row that opens the list with search; the whole row is the button.
    private func pickRow<L: View>(_ label: L, value: String, key: String, items: @autoclosure @escaping () -> [PickItem<String>], chosen: String,
                                  isOpen: Binding<Bool>, pick: @escaping (String) -> Void) -> some View {
        Button { isOpen.wrappedValue = true } label: {
            HStack(spacing: 8) {
                label.foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                Text(value).lineLimit(1).foregroundStyle(Theme.tint(colour))
                Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(Theme.tint(colour).opacity(0.6))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier(key)
        .searchPick(isPresented: isOpen, items: items(), chosen: [chosen], tint: Theme.tint(colour), key: key, pick: pick)
    }

    private var detailsSection: some View {
        Section {
            field("Brand", "tag", "Bosch", $t.brand, id: "thing-brand")
            field("Model", "number", "WAT28400SN", $t.model, id: "thing-model")
            HStack {
                field("Serial", "barcode.viewfinder", "S/N", $t.serial, id: "thing-serial")
                SerialScanButton(serial: $t.serial, model: $t.model)
            }
            HStack {
                field("Barcode", "barcode", "7310…", $t.barcode, id: "thing-barcode")
                BarcodeScanButton(code: $t.barcode)
            }
            if !t.barcode.isEmpty, let url = Letters.barcodeSearch(t.barcode) {
                Link(destination: url) { Label("Search the web for this barcode", systemImage: "magnifyingglass") }.font(.subheadline)
            }
            DayField(title: "Bought on", symbol: "calendar", colour: colour, day: $t.bought, id: "thing-bought")
            field("Shop", "storefront", "Elbutiken", $t.shop, id: "thing-shop")
            HStack {
                FieldLabel("Price for one", "creditcard", colour)
                TextField("0", text: Binding(get: { t.price.map { $0 == $0.rounded() ? String(Int($0)) : String($0) } ?? "" },
                                             set: { t.price = Money.parse($0) }))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityIdentifier("thing-price")
                Picker("", selection: $t.currency) {
                    ForEach(["", "EUR", "USD", "GBP", "NOK", "DKK", "CHF"], id: \.self) { Text($0.isEmpty ? "kr" : $0).tag($0) }
                }
                .labelsHidden().fixedSize().accessibilityIdentifier("thing-currency")
            }
            if !t.currency.isEmpty { KronorLine(thing: t) }
            HStack {
                FieldLabel("Value today", "chart.line.downtrend.xyaxis", colour)
                TextField(Value.todayOne(Thing.copy(t, valueNow: nil), rates: rates).map { Money.kr($0) } ?? "—",
                          text: Binding(get: { t.valueNow.map { String(Int($0)) } ?? "" }, set: { t.valueNow = Money.parse($0) }))
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityIdentifier("thing-value")
            }
            Stepper(value: $t.count, in: 1...999) {
                HStack { FieldLabel("How many", "number.square", colour); Spacer(); Text("\(t.count)").monospacedDigit() }
            }
            .accessibilityIdentifier("thing-count")
            VStack(alignment: .leading, spacing: 6) {
                DayField(title: "Warranty until", symbol: "checkmark.shield", colour: colour, day: $t.warrantyUntil, id: "thing-warranty")
                HStack {
                    ForEach([1, 2, 3, 5], id: \.self) { y in
                        Button("\(y) year\(y > 1 ? "s" : "")") { t.warrantyUntil = Value.warranty(years: y, from: t) }
                            .buttonStyle(.bordered).font(.footnote).accessibilityIdentifier("thing-warranty-\(y)")
                    }
                }
                let right = Value.complaintUntil(t)
                if !right.isEmpty {
                    Text("Complaint right (3 years) until \(Day.words(right)).").font(.footnote).foregroundStyle(.secondary)
                }
            }
            TextField("Note", text: $t.note, axis: .vertical).lineLimit(1...6).accessibilityIdentifier("thing-note")
        } header: { PartHeading(text: "Details", colour: colour) }
    }

    private var papersSection: some View {
        Section {
            ForEach(Array(t.papers.enumerated()), id: \.element.id) { n, p in
                HStack(spacing: 8) {
                    Button { viewing = p.file } label: {
                        HStack(spacing: 8) {
                            IconBadge(symbol: p.isPDF ? "doc.richtext" : p.kind.symbol, colour: Theme.papers, size: 30)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(p.kind.word).foregroundStyle(.primary)
                                Text([p.name, Day.words(p.at)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("thing-paper-\(n)")
                    Spacer()
                    Menu {
                        ForEach(PaperKind.allCases, id: \.self) { k in Button(k.word) { t.papers[n].kind = k } }
                    } label: { Text("Kind").font(.footnote) }
                    .accessibilityIdentifier("thing-paper-\(n)-kind")
                }
                .swipeActions { Button("Remove", role: .destructive) { t.papers.remove(at: n) } }
            }
            Picker("New paper is a", selection: $paperKind) { ForEach(PaperKind.allCases, id: \.self) { Text($0.word).tag($0) } }
                .accessibilityIdentifier("thing-paper-kind")
            HStack(spacing: 8) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { takingPaper = true } label: { paperLabel("Photo", "camera") }.buttonStyle(.bordered).accessibilityIdentifier("thing-paper-take")
                }
                PhotosPicker(selection: $paperPick, matching: .images) { paperLabel("Library", "photo") }
                    .buttonStyle(.bordered).accessibilityIdentifier("thing-paper-library")
                Button { pickingPDF = true } label: { paperLabel("PDF or file", "doc") }.buttonStyle(.bordered).accessibilityIdentifier("thing-paper-pdf")
            }
            .buttonBorderShape(.roundedRectangle(radius: 10))
            if let url = Letters.manualSearch(t) {
                Link(destination: url) { Label("Find the manual on the web", systemImage: "book.closed") }.accessibilityIdentifier("thing-manual-search")
            }
            HStack {
                FieldLabel("Manual link", "link", Theme.papers)
                TextField("https://…", text: $t.manualLink).keyboardType(.URL).textInputAutocapitalization(.never)
                    .multilineTextAlignment(.trailing).accessibilityIdentifier("thing-manual-link")
            }
            if let u = URL(string: t.manualLink.hasPrefix("http") ? t.manualLink : "https://" + t.manualLink), !t.manualLink.isEmpty {
                Link("Open the manual", destination: u).font(.subheadline)
            }
        } header: { PartHeading(text: "Papers", colour: Theme.papers) } footer: {
            Text(ClaimReady.hasReceipt(t) ? "A receipt is kept." : "No receipt yet: a photo of it helps with a claim.")
        }
    }

    private var careSection: some View {
        Section {
            ForEach(Array(t.care.enumerated()), id: \.element.id) { n, c in
                HStack {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(c.what)
                        let next = c.nextDue(createdDay: Day.text(t.meta.createdAt))
                        Text([CareTask.presets.first { $0.1 == c.everyDays }?.0 ?? (c.everyDays > 0 ? "Every \(c.everyDays) days" : "No schedule"),
                              next.isEmpty ? "" : "next \(Day.words(next))"].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(next < Day.today && !next.isEmpty ? Theme.late : .secondary)
                    }
                    Spacer()
                    Button("Done today") { t.care[n].last = Day.today }.buttonStyle(.bordered).font(.footnote).accessibilityIdentifier("thing-care-\(n)-done")
                }
                .swipeActions { Button("Remove", role: .destructive) { t.care.remove(at: n) } }
            }
            HStack {
                TextField("Descale, change filter …", text: $newCare).accessibilityIdentifier("thing-care-new")
                Picker("", selection: $newCareDays) { ForEach(CareTask.presets, id: \.1) { Text($0.0).tag($0.1) } }.labelsHidden().fixedSize()
                Button("Add") {
                    t.care.append(CareTask(what: newCare.trimmingCharacters(in: .whitespaces), everyDays: newCareDays, last: Day.today)); newCare = ""
                }
                .disabled(newCare.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("thing-care-add")
            }
        } header: { PartHeading(text: "Care", colour: Theme.lookAfter) } footer: { Text("A reminder comes at 9:00 the day it is due.") }
    }

    private var partsSection: some View {
        Section {
            ForEach(Array(t.parts.enumerated()), id: \.element.id) { n, p in
                HStack {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(p.name)
                        Text([p.months > 0 ? "Every \(p.months) months" : "When needed", p.nextDue.isEmpty ? "" : "next \(Day.words(p.nextDue))"]
                            .filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    let onList = store.data.liveBuy.contains { $0.part == p.id && $0.done.isEmpty }
                    Button(onList ? "On To buy" : "Put on To buy") {
                        guard !onList else { return }
                        store.save(BuyLine(text: "\(p.name) for \(t.name)", thing: t.id, part: p.id))
                        ui.say("\(p.name) is on To buy, in Papers.", colour: Theme.papers)
                    }
                    .buttonStyle(.bordered).font(.footnote).disabled(onList).accessibilityIdentifier("thing-part-\(n)-buy")
                }
                .swipeActions { Button("Remove", role: .destructive) { t.parts.remove(at: n) } }
            }
            HStack {
                TextField("Filter, bags, bulb …", text: $newPart).accessibilityIdentifier("thing-part-new")
                Picker("", selection: $newPartMonths) {
                    Text("When needed").tag(0); ForEach([1, 2, 3, 6, 12, 24], id: \.self) { Text("Every \($0) months").tag($0) }
                }.labelsHidden().fixedSize()
                Button("Add") {
                    t.parts.append(SparePart(name: newPart.trimmingCharacters(in: .whitespaces), months: newPartMonths, last: newPartMonths > 0 ? Day.today : "")); newPart = ""
                }
                .disabled(newPart.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("thing-part-add")
            }
        } header: { PartHeading(text: "Spare parts", colour: Theme.lookAfter) }
    }

    private var moreSection: some View {
        Section {
            Menu {
                Button(t.isGone ? "Gone (change)" : "Gone: sold, given away, lost …", systemImage: "archivebox") { sheet = .gone }
                Button(t.lent == nil ? "Lent out…" : "Lent out (change)", systemImage: "person.2") { sheet = .lent }
                Button("Sell ad for Blocket", systemImage: "tag") { sheet = .sell }
                Button("Claim letter (reklamation)", systemImage: "envelope") { sheet = .claim }
                Button("QR label", systemImage: "qrcode") { sheet = .label }
                Button("Look-alikes", systemImage: "square.on.square") { sheet = .lookalikes }
                Divider()
                if !isNew { Button("Remove this thing", systemImage: "trash", role: .destructive) { askRemove = true } }
            } label: {
                Label("More: Gone, Lent out, Sell ad, Claim letter, QR label, Look-alikes", systemImage: "ellipsis.circle")
            }
            .accessibilityIdentifier("thing-more")
            if !t.labelCode.isEmpty { Text("Label \(t.labelCode)").font(.footnote).foregroundStyle(.secondary) }
        } footer: {
            let missing = ClaimReady.missing(t)
            if missing.isEmpty { Text("Claim-ready: photo, receipt and serial are kept.") }
            else { Text("For a claim it still needs: " + missing.map(\.word).joined(separator: ", ") + ".") }
        }
    }

    // MARK: Helpers

    private func field(_ title: String, _ symbol: String, _ prompt: String, _ text: Binding<String>, id: String) -> some View {
        HStack {
            FieldLabel(title, symbol, colour)
            TextField(prompt, text: text).multilineTextAlignment(.trailing).accessibilityIdentifier(id)
        }
    }
    private func addPhoto(_ img: UIImage) {
        guard t.photos.count < 5 else { return }
        t.photos.append(store.storeFile(img.jpegForFiles(), ext: "jpg"))
    }
    private func addPaper(_ data: Data, ext: String, name: String) {
        t.papers.append(Paper(kind: ext == "pdf" && paperKind == .receipt ? .manual : paperKind, file: store.storeFile(data, ext: ext), name: name))
    }
    private func save() {
        t.name = t.name.trimmingCharacters(in: .whitespaces)
        if isNew { ui.handoffSaved() }
        // A new spot joins the room's spots.
        if var r = room, !t.spot.isEmpty, !r.spots.contains(t.spot) { r.spots.append(t.spot); store.save(r) }
        if isNew { t.meta = Meta() }
        store.save(t)
        if isNew { ui.say("\(t.name) saved" + (room.map { " in \($0.name)." } ?? ".")) }
        Reminders.plan(store)
        dismiss()
    }
}

extension Thing {
    static func copy(_ t: Thing, valueNow: Double?) -> Thing { var c = t; c.valueNow = valueNow; return c }
}

struct FileName: Identifiable { let name: String; var id: String { name } }

/// A field's name with its coloured symbol.
struct FieldLabel: View {
    let title: String, symbol: String, colour: Color
    init(_ title: String, _ symbol: String, _ colour: Color) { self.title = title; self.symbol = symbol; self.colour = colour }
    var body: some View {
        HStack(spacing: 8) { IconBadge(symbol: symbol, colour: colour, size: 26); Text(title) }.fixedSize()
    }
}

/// A day that may be empty: "Add" until one is picked, then a date picker and a way to clear it.
struct DayField: View {
    let title: String, symbol: String, colour: Color
    @Binding var day: String
    let id: String
    var body: some View {
        HStack {
            FieldLabel(title, symbol, colour)
            Spacer()
            if let d = Day.date(day) {
                DatePicker("", selection: Binding(get: { d }, set: { day = Day.text($0) }), displayedComponents: .date).labelsHidden()
                    .accessibilityIdentifier(id)
                Button { day = "" } label: { Label("Clear", systemImage: "xmark.circle.fill").labelStyle(.iconOnly) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear \(title)")
            } else {
                Button("Add") { day = Day.today }.accessibilityIdentifier(id)
            }
        }
    }
}

/// A small square of a file: a photo or the first page of a PDF.
struct FileThumb: View {
    @EnvironmentObject var store: Store
    let name: String
    var side: CGFloat = 60
    var body: some View {
        Group {
            if let img = FileCache.shared.image(name, store: store, side: side) { Image(uiImage: img).resizable().scaledToFill() }
            else { Color.secondary.opacity(0.15).overlay(Image(systemName: "photo").foregroundStyle(.secondary)) }
        }
        .frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A photo or PDF big, with Done and Share.
struct FileViewer: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let name: String
    var body: some View {
        NavigationStack {
            Group {
                if name.lowercased().hasSuffix(".pdf"), let url = store.fileURL(name) { PDFViewer(url: url) }
                else { ScrollView { FilePicture(name: name).padding() } }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("file-done") }
                if let url = store.fileURL(name) { ToolbarItem(placement: .primaryAction) { ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") } } }
            }
        }
    }
}

/// The camera, for one photo.
struct PhotoTaker: UIViewControllerRepresentable {
    var took: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ v: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> C { C(self) }
    final class C: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let p: PhotoTaker
        init(_ p: PhotoTaker) { self.p = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { p.took(img) }
            p.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { p.dismiss() }
    }
}


extension ThingPage {
    /// Equal paper buttons: the symbol above one line of words.
    func paperLabel(_ word: String, _ symbol: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.title3)
            Text(word).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}
