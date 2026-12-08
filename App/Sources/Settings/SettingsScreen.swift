import SwiftUI
import UniformTypeIdentifiers
import InventoryCore

/// Settings: How it works, What's new, the move from AMS Packing, rooms and kinds, backups, iCloud, the version.
struct SettingsScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.colorScheme) private var scheme
    @State private var importing = false
    @State private var preview: PackingMove.Preview?
    @State private var problem: String?
    @State private var exporting = false
    @State private var backupDoc: BackupDoc?
    @State private var restoreFrom: URL?

    static var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "0.1") (\(i?["CFBundleVersion"] as? String ?? "1"))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { GuideView() } label: { row("How it works", "questionmark.circle", Theme.settingsMain) }
                        .accessibilityIdentifier("settings-guide")
                    NavigationLink { WhatsNewView() } label: { row("What's new", "sparkles", Theme.settingsMain) }
                        .accessibilityIdentifier("settings-whatsnew")
                } header: { PartHeading(text: "Help", colour: Theme.settings) }

                Section {
                    Button { importing = true } label: { row("Bring in from AMS Packing", "square.and.arrow.down", Theme.rooms) }
                        .accessibilityIdentifier("settings-packing")
                    if let last = store.data.imports.last {
                        Text("Last brought in: \(last.things) things, \(last.rooms) new rooms from \(last.from), \(last.at.formatted(date: .abbreviated, time: .shortened)).")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } header: { PartHeading(text: "Your things", colour: Theme.settings) } footer: {
                    Text("In AMS Packing: Settings, Save a backup. Then pick that file here. Every thing comes with its photos, papers, rooms, prices, care and parts. Bringing the same file in twice adds nothing twice.")
                }

                Section {
                    NavigationLink { RoomsListPage() } label: { row("Rooms", "house", Theme.rooms) }.accessibilityIdentifier("settings-rooms")
                    NavigationLink { KindsPage() } label: { row("Kinds", "square.grid.2x2", Theme.rooms) }.accessibilityIdentifier("settings-kinds")
                    NavigationLink { LookAlikesPage() } label: { row("Look-alikes", "square.on.square", Theme.rooms) }.accessibilityIdentifier("settings-lookalikes")
                } header: { PartHeading(text: "Lists", colour: Theme.settings) }

                Section {
                    LabeledContent("iCloud", value: store.cloudState.isEmpty ? "—" : store.cloudState).accessibilityIdentifier("settings-cloud")
                    if let p = store.saveProblem { Text(p).foregroundStyle(Theme.warn) }
                    Button { store.syncNow() } label: { row(store.syncing ? "Fetching…" : "Fetch and save now", "arrow.triangle.2.circlepath", Theme.settingsMain) }
                        .accessibilityIdentifier("settings-sync")
                    Button { if let d = try? DataGuard.backup(store.data) { backupDoc = BackupDoc(data: d); exporting = true } } label: {
                        row("Save a backup…", "externaldrive", Theme.settingsMain)
                    }
                    .accessibilityIdentifier("settings-backup")
                    NavigationLink { SafetyCopiesPage() } label: { row("Safety copies (\(store.safetyCopies.count))", "clock.arrow.circlepath", Theme.settingsMain) }
                        .accessibilityIdentifier("settings-copies")
                } header: { PartHeading(text: "Safety", colour: Theme.settings) } footer: {
                    Text("Your things live in iCloud and come to your iPhone, iPad and Mac by themselves. A safety copy is kept every day; the last 60 stay.")
                }

                Section {
                    LabeledContent("Version", value: Self.version).accessibilityIdentifier("settings-version")
                }
            }
            .navigationTitle("Settings")
            .tint(Theme.tint(Theme.settingsMain))
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
                if case .success(let url) = r { read(url) } else { problem = "The file could not be opened." }
            }
            .fileExporter(isPresented: $exporting, document: backupDoc, contentType: .json, defaultFilename: "AMS Inventory backup \(Day.today)") { _ in }
            .sheet(item: Binding(get: { preview.map { PreviewBox(p: $0) } }, set: { preview = $0?.p })) { PackingPreviewSheet(preview: $0.p) }
            .alert("Could not read the file", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") { problem = nil }
            } message: { Text(problem ?? "") }
            .onAppear { store.refreshCopies(); store.refreshCloudState(); takePending() }
            .onChange(of: ui.pendingFile) { _, _ in takePending() }
        }
    }

    private func row(_ title: String, _ symbol: String, _ colour: Color) -> some View {
        HStack(spacing: 10) { IconBadge(symbol: symbol, colour: colour, size: 30); Text(title).foregroundStyle(.primary) }
    }

    private func takePending() {
        guard let url = ui.pendingFile else { return }
        ui.pendingFile = nil
        read(url)
    }

    private func read(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let bytes = try? Data(contentsOf: url) else { problem = "The file could not be opened."; return }
        do { preview = try PackingMove.preview(bytes) }
        catch PackingMove.Problem.notAPackingBackup {
            if let own = DataGuard.readBackup(bytes), let plain = try? JSONEncoder.app.encode(own) {
                // AMS Inventory's own backup: kept (unwrapped) as a safety copy, restored from Safety copies.
                let dest = store.copiesURL.appendingPathComponent("Backup brought in \(Store.stamp()).json")
                try? plain.write(to: dest); store.refreshCopies()
                ui.say("Your backup is under Safety copies. Restore it there.", colour: Theme.settingsMain)
            } else { problem = "This is not a backup from AMS Packing or AMS Inventory." }
        } catch PackingMove.Problem.noThings { problem = "The backup holds no things." }
        catch { problem = "The file is not a backup." }
    }
}

private struct PreviewBox: Identifiable { let p: PackingMove.Preview; var id: String { p.exportedAt + "\(p.things.count)" } }

/// What the AMS Packing backup holds, counted, before anything is saved. Cancel and Bring in.
struct PackingPreviewSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @Environment(\.dismiss) private var dismiss
    let preview: PackingMove.Preview
    var body: some View {
        let here = Set(store.data.things.map(\.id))
        let new = preview.things.filter { !here.contains($0.id) }
        NavigationStack {
            List {
                Section {
                    LabeledContent("Things", value: "\(preview.things.count)").accessibilityIdentifier("move-things")
                    LabeledContent("New here", value: "\(new.count)").accessibilityIdentifier("move-new")
                    LabeledContent("Rooms", value: "\(preview.roomNames.count)")
                    LabeledContent("Photos", value: "\(preview.photos)")
                    LabeledContent("Papers", value: "\(preview.papers)")
                    LabeledContent("Gone", value: "\(preview.things.filter(\.isGone).count)")
                    if preview.missingFiles > 0 {
                        Text("\(preview.missingFiles) photos or papers are named but not in the file; the things come without them.").foregroundStyle(Theme.warn)
                    }
                    if preview.reminders > 0 { Text("\(preview.reminders) to-do lines from Packing stay in Packing; they are not things.").font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    Text(preview.exportedAt.isEmpty ? "" : "Saved in AMS Packing on \(preview.exportedAt.prefix(10)). Packing itself is not changed.")
                }
                Section("Rooms") { Text(preview.roomNames.isEmpty ? "No rooms named" : preview.roomNames.joined(separator: ", ")).font(.subheadline) }
            }
            .navigationTitle("From AMS Packing").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).accessibilityIdentifier("move-cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bring in \(new.count)") { bringIn() }.bold().disabled(new.isEmpty).accessibilityIdentifier("move-bring")
                }
            }
        }
    }
    private func bringIn() {
        guard !store.needsUpdate else {
            dismiss(); ui.say("Update AMS Inventory first: this file was saved by a newer version.", colour: Theme.warn); return
        }
        if !store.data.isEmpty, !store.writeCopy(named: "Before AMS Packing move") {
            dismiss(); ui.say("Nothing brought in: the safety copy could not be made.", colour: Theme.warn); return
        }
        for f in preview.files { store.writeFile(f) }
        var result = PackingMove.Result(added: 0, alreadyHere: 0, roomsMade: 0)
        store.update { d in result = PackingMove.bringIn(preview, into: &d) }
        store.saveNow()
        let proved = PackingMove.proves(preview, store.data)
        dismiss()
        ui.tab = .rooms
        ui.say(proved ? "\(result.added) things and \(result.roomsMade) rooms brought in. All checked."
                      : "Brought in, but the check found a thing missing. Nothing was removed: try again.",
               colour: proved ? Theme.done : Theme.warn)
    }
}

/// A backup file to save.
struct BackupDoc: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// His rooms in his order: drag to arrange, tap to change, + to add.
struct RoomsListPage: View {
    @EnvironmentObject var store: Store
    @State private var edit: Room?
    var body: some View {
        List {
            ForEach(store.data.liveRooms) { r in
                Button { edit = r } label: { HStack { IconBadge(symbol: r.symbol, colour: Color(hex: r.colour), size: 28); Text(r.name).foregroundStyle(.primary) } }
            }
            .onMove { from, to in
                var list = store.data.liveRooms; list.move(fromOffsets: from, toOffset: to)
                store.update { d in
                    for (n, r) in list.enumerated() { if let i = d.rooms.firstIndex(where: { $0.id == r.id }), d.rooms[i].rank != n { d.rooms[i].rank = n; d.rooms[i].meta.modifiedAt = .stamp } }
                }
            }
            if store.data.liveRooms.isEmpty {
                Button("Add the usual rooms") { store.update { $0.rooms += StarterRooms.rooms() } }.accessibilityIdentifier("rooms-list-starter")
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Rooms")
        .toolbar {
            Button { edit = Room(name: "", colour: StarterRooms.colours[0], symbol: "square.grid.2x2", rank: store.data.liveRooms.count) } label: { Label("Room", systemImage: "plus") }
                .accessibilityIdentifier("rooms-list-add")
        }
        .sheet(item: $edit) { RoomEditSheet(room: $0) }
    }
}

/// His kinds: add, rename by removing and adding, drag to arrange.
struct KindsPage: View {
    @EnvironmentObject var store: Store
    @State private var new = ""
    var body: some View {
        List {
            ForEach(store.data.kindList, id: \.self) { k in Label(k, systemImage: Kinds.symbol(k)) }
                .onMove { f, t in var l = store.data.kindList; l.move(fromOffsets: f, toOffset: t); store.update { $0.kinds = l; $0.kindsChangedAt = Moment.text(.now) } }
                .onDelete { i in var l = store.data.kindList; l.remove(atOffsets: i); store.update { $0.kinds = l.isEmpty ? ["Other"] : l; $0.kindsChangedAt = Moment.text(.now) } }
            HStack {
                TextField("New kind", text: $new).accessibilityIdentifier("kinds-new")
                Button("Add") {
                    let k = new.trimmingCharacters(in: .whitespaces); var l = store.data.kindList
                    if !k.isEmpty && !l.contains(k) { l.append(k); store.update { $0.kinds = l; $0.kindsChangedAt = Moment.text(.now) } }; new = ""
                }.accessibilityIdentifier("kinds-add")
            }
        }
        .navigationTitle("Kinds")
    }
}

/// The safety copies, newest first; Restore asks first and keeps a copy of now.
struct SafetyCopiesPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState
    @State private var ask: URL?
    var body: some View {
        List(store.safetyCopies, id: \.self) { u in
            Button { ask = u } label: {
                VStack(alignment: .leading) {
                    Text(u.deletingPathExtension().lastPathComponent).foregroundStyle(.primary)
                    if let d = store.peek(u) { Text("\(d.owned.count) things, \(d.liveRooms.count) rooms").font(.footnote).foregroundStyle(.secondary) }
                }
            }
        }
        .navigationTitle("Safety copies")
        .confirmationDialog("Restore this copy?", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible) {
            Button("Restore") { if let u = ask { ui.say(store.restore(from: u) ? "Restored. A copy of before is kept." : "That copy could not be restored.") }; ask = nil }
        } message: { Text("Everything goes back to how it was in the copy. A copy of now is kept first.") }
    }
}

/// What's new: every version, newest first.
struct WhatsNewView: View {
    var body: some View {
        List(ChangeLog.entries) { e in
            Section {
                ForEach(e.new, id: \.self) { Label($0, systemImage: "plus.circle").font(.subheadline) }
                ForEach(e.changed, id: \.self) { Label($0, systemImage: "arrow.triangle.2.circlepath").font(.subheadline) }
                ForEach(e.fixed, id: \.self) { Label($0, systemImage: "wrench").font(.subheadline) }
            } header: { Text("\(e.version) · \(e.date)").accessibilityIdentifier("whatsnew-\(e.version)") }
        }
        .navigationTitle("What's new")
    }
}

/// A thing handed over by AMS Order Journey: read once from the shared pasteboard, then cleared.
enum HandoffInbox {
    @MainActor static func check(store: Store, ui: UIState, asked: Bool = false) {
        // A thing page is open: leave it alone; the hand-over waits for the next time the app comes to the front.
        guard ui.editing == nil else { if asked { ui.say("Save or cancel this thing first, then open the hand-over again.") }; return }
        for (n, name) in Handoff.pasteboards.enumerated() {
            guard let board = UIPasteboard(name: UIPasteboard.Name(name), create: false),
                  let bytes = board.data(forPasteboardType: Handoff.types[n]), let h = Handoff.read(bytes) else { continue }
            let (t, files) = h.thing()
            if let have = store.data.liveThings.first(where: { $0.from == t.from && !h.orderNo.isEmpty }) {
                board.items = []
                ui.tab = .rooms; ui.open(have.id, store: store); ui.say("\(have.name) is already here.")
            } else {
                ui.tab = .rooms; ui.startNew(t, files: files, store: store); ui.handoffBoard = name
                ui.say("From AMS Order Journey: pick the room, then Save.")
            }
            return
        }
        if asked { ui.say("Nothing is waiting from AMS Order Journey.", colour: Theme.warn) }
    }
}
