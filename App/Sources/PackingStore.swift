import Foundation
import SwiftData
import CoreData
import InventoryCore

/// AMS Packing's stored model, declared here EXACTLY as Packing declares it (App/Sources/Store/CloudStore.swift in
/// AMS Packing): same class name, same fields, same defaults. That is what makes both apps read and write the same
/// records in the same iCloud database. 🚨 Never add, rename or remove a field here — Packing's iCloud schema is
/// fixed for ever (a change would have to be made in Packing first, and deployed).
@Model
final class Record {
    var table: String = ""
    var key: String = ""
    var parent: String = ""
    var json: Data = Data()
    @Attribute(.externalStorage) var blob: Data?
    var updatedAt: Date = Date.distantPast

    init(table: String, key: String, parent: String = "", json: Data, blob: Data? = nil, updatedAt: Date) {
        self.table = table; self.key = key; self.parent = parent; self.json = json; self.blob = blob; self.updatedAt = updatedAt
    }
}

/// Things and their photos, kept in AMS Packing's iCloud database (0.2, "one home"). Reads the "items" and "photos"
/// tables and writes only the records it changes. Packing's to-do prompts, lists, trips and everything else are
/// never written; lists and kits are only read to know whether a thing is on one.
@MainActor
final class PackingStore {
    static let containerID = "iCloud.com.schabbauer.AMSPacking"
    /// The name this app's saves carry in the store's history (Packing reads every author but its own).
    static let author = "AMSInventory.app"

    private let container: ModelContainer
    private let context: ModelContext
    private var observer: NSObjectProtocol?
    /// Called on the main thread when iCloud brought changes in (from Packing, or another device).
    var onRemoteChange: (() -> Void)?
    let inMemory: Bool

    /// `inMemory`: a store that exists only while the app runs — every test run and `-demo`, never iCloud.
    init(inMemory: Bool) throws {
        self.inMemory = inMemory
        let schema = Schema([Record.self])
        let config = ModelConfiguration("Library", schema: schema, isStoredInMemoryOnly: inMemory,
                                        cloudKitDatabase: inMemory ? .none : .private(PackingStore.containerID))
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        context.autosaveEnabled = false
        context.author = PackingStore.author
        observer = NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onRemoteChange?() }
        }
    }

    private func rows(_ table: String) -> [Record] {
        (try? context.fetch(FetchDescriptor<Record>(predicate: #Predicate { $0.table == table }))) ?? []
    }
    private func rows(_ table: String, _ key: String) -> [Record] {
        (try? context.fetch(FetchDescriptor<Record>(predicate: #Predicate { $0.table == table && $0.key == key }))) ?? []
    }

    // MARK: Things

    /// Every item record that can be read (twins settled by Packing's rule), reminders included.
    func items() -> [PackingLink.ItemRecord] {
        let all: [PackingLink.ItemRecord] = rows("items").compactMap { r in
            guard case .object(let o)? = try? JSONDecoder().decode(JSONValue.self, from: r.json) else { return nil }
            return PackingLink.ItemRecord(key: r.key, json: o, updatedAt: r.updatedAt)
        }
        return PackingLink.settled(all)
    }

    /// Writes an item: into every row that holds its key (twins all take it, none is deleted — Packing's rule), or a
    /// new row. Saved at once.
    func put(key: String, json: PackingLink.Object, now: Date = Date()) throws {
        let bytes = Data(PackingLink.text(json).utf8)
        let have = rows("items", key)
        if have.isEmpty {
            context.insert(Record(table: "items", key: key, json: bytes, updatedAt: now))
        } else {
            for r in have { r.json = bytes; r.updatedAt = now }
        }
        try context.save()
    }

    /// Removes a thing's item record. Its photos stay (an undo or a merge may still show them; AMS Packing's
    /// "Worth a look" offers photos nothing shows any more).
    func remove(key: String) throws {
        for r in rows("items", key) { context.delete(r) }
        try context.save()
    }

    /// The names of Packing's lists and kits a thing is on ([] = on none).
    func listsHolding(_ key: String) -> [String] {
        func obj(_ r: Record) -> PackingLink.Object {
            if case .object(let o)? = try? JSONDecoder().decode(JSONValue.self, from: r.json) { return o }
            return [:]
        }
        var templateIDs = Set<String>()
        for r in rows("memberships") where PackingLink.s(obj(r), "itemId") == key { templateIDs.insert(r.parent.isEmpty ? PackingLink.s(obj(r), "templateId") : r.parent) }
        var names = rows("templates").map(obj).filter { templateIDs.contains(PackingLink.s($0, "id")) }.map { PackingLink.s($0, "name") }
        for k in rows("kits").map(obj) where PackingLink.strings(k["itemIds"]).contains(key) { names.append(PackingLink.s(k, "name")) }
        if !templateIDs.isEmpty && names.isEmpty { names = ["a packing list"] }
        return Array(Set(names)).sorted()
    }

    // MARK: Photos (and papers: a paper is a photo record too, a PDF with its own type)

    func photo(_ id: String) -> Data? {
        guard let r = rows("photos", id).max(by: { $0.updatedAt < $1.updatedAt }) else { return nil }
        var bytes: Data?
        // Read through the guard: bytes iCloud has not brought yet throw an exception Swift cannot catch.
        if AMSCatchException({ bytes = r.blob }) != nil { return nil }
        return bytes
    }
    func hasPhoto(_ id: String) -> Bool { !rows("photos", id).isEmpty }

    /// Keeps bytes as a new photo record and gives its id.
    func addPhoto(_ bytes: Data, mime: String, now: Date = Date()) throws -> String {
        let id = PackingLink.newID(now: now)
        let json = Data(PackingLink.text(PackingLink.photoJSON(id: id, createdAt: now, mime: mime)).utf8)
        context.insert(Record(table: "photos", key: id, json: json, blob: bytes, updatedAt: now))
        try context.save()
        return id
    }
}
