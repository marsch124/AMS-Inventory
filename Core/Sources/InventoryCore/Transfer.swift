import Foundation
import CryptoKit

// Bringing things in, and keeping them safe:
//  · the move from AMS Packing (its backup file: every thing, with photos, papers, rooms, care, parts, gone, lent);
//  · a thing handed over by AMS Order Journey;
//  · AMS Inventory's own backup, and the proofs before anything is written.
// Nothing is ever dropped: what this version does not use is kept in the thing's `extra`.

// MARK: - Files (photos and PDFs)

public enum Files {
    /// A file's name from its content, so the same photo is stored once and a name never points at other bytes.
    public static func name(for bytes: Data, ext: String) -> String {
        "f_" + SHA256.hash(data: bytes).prefix(10).map { String(format: "%02x", $0) }.joined() + "." + ext.lowercased()
    }
    /// The bytes and kind of a `data:` URL ("data:image/jpeg;base64,…"); nil when it is not one.
    public static func fromDataURL(_ s: String) -> (bytes: Data, ext: String)? {
        guard s.hasPrefix("data:"), let comma = s.firstIndex(of: ",") else { return nil }
        let head = s[s.index(s.startIndex, offsetBy: 5)..<comma].lowercased()
        guard head.contains("base64"), let bytes = Data(base64Encoded: String(s[s.index(after: comma)...]), options: .ignoreUnknownCharacters) else { return nil }
        let ext = head.contains("pdf") ? "pdf" : head.contains("png") ? "png" : head.contains("heic") ? "heic" : "jpg"
        return (bytes, ext)
    }
}

public struct NewFile: Equatable, Sendable { public var name: String; public var bytes: Data; public init(name: String, bytes: Data) { self.name = name; self.bytes = bytes } }

// MARK: - From AMS Packing

public enum PackingMove {
    public enum Problem: Error, Equatable { case notJSON, notAPackingBackup, noThings }

    public struct Preview: Equatable, Sendable {
        public var exportedAt: String
        /// Things as they will be added (ids "pk_<Packing id>", so bringing the same file twice adds nothing twice).
        public var things: [Thing]
        /// Room names the things use, in Packing's own order of places.
        public var roomNames: [String]
        public var files: [NewFile]
        /// Photos or papers a thing points at that are not in the file.
        public var missingFiles: Int
        /// Packing's to-do prompts ("Water the plants") are not things and stay in Packing.
        public var reminders: Int
        public var papers: Int { things.reduce(0) { $0 + $1.papers.count } }
        public var photos: Int { things.reduce(0) { $0 + $1.photos.count } }
    }

    /// Reads a backup saved in AMS Packing (Settings ▸ Save a backup…) — nothing is saved yet.
    public static func preview(_ bytes: Data, today: String = Day.today) throws -> Preview {
        guard let raw = try? JSONDecoder.app.decode(JSONValue.self, from: bytes), case .object(let top) = raw else { throw Problem.notJSON }
        guard case .string(let app)? = top["app"], app == "ams-packing-list" else { throw Problem.notAPackingBackup }
        var exported = ""
        if case .string(let e)? = top["exportedAt"] { exported = e }
        // The photo store: id → data: URL.
        var photoStore: [String: String] = [:]
        if case .array(let ps)? = top["photos"] {
            for p in ps { if case .object(let o) = p, case .string(let id)? = o["id"], case .string(let d)? = o["data"] { photoStore[id] = d } }
        }
        // Every thing exactly as stored ("items"); an older file has only templates' rows and "things".
        var rows: [[String: JSONValue]] = []
        if case .array(let items)? = top["items"] { rows = items.compactMap { if case .object(let o) = $0 { o } else { nil } } }
        if rows.isEmpty, case .array(let loose)? = top["things"] { rows = loose.compactMap { if case .object(let o) = $0 { o } else { nil } } }
        guard !rows.isEmpty else { throw Problem.noThings }
        var places: [String] = []
        if case .object(let prefs)? = top["prefs"], case .array(let ps)? = prefs["storageLocations"] {
            places = ps.compactMap { if case .string(let s) = $0 { s } else { nil } }
        }
        var files: [String: Data] = [:]
        var missing = 0, reminders = 0
        var things: [Thing] = []
        func file(_ ref: String) -> String? {
            let data = ref.hasPrefix("data:") ? ref : photoStore[ref]
            guard let d = data, let f = Files.fromDataURL(d) else { missing += 1; return nil }
            let n = Files.name(for: f.bytes, ext: f.ext); files[n] = f.bytes; return n
        }
        for o in rows {
            func s(_ k: String) -> String { if case .string(let v)? = o[k] { v } else if case .number(let v)? = o[k] { String(v) } else { "" } }
            func n(_ k: String) -> Double? { if case .number(let v)? = o[k] { v } else if case .string(let v)? = o[k] { Money.parse(v) } else { nil } }
            guard case .string(let pid)? = o["id"], !pid.isEmpty else { continue }
            if s("itemType") == "reminder" { reminders += 1; continue }
            var ex: [String: JSONValue] = [:]
            if case .object(let e)? = o["extra"] { ex = e }
            var t = Thing(id: "pk_" + pid, name: s("name").ifEmpty("Thing"))
            t.from = "packing:" + pid
            t.extra["room"] = .string(s("storage"))   // the room by name; settled into a room id when brought in
            if case .string(let v)? = ex["spot"] { t.spot = v }
            let cat = s("category")
            t.kind = Kinds.starter.first { $0.lowercased() == cat.lowercased() } ?? ""
            t.brand = s("manufacturer"); t.model = s("model"); t.serial = s("serial")
            t.bought = Day.date(s("acquired")) != nil ? s("acquired") : ""
            if case .string(let v)? = ex["shop"] { t.shop = v }
            if let p = n("price"), p > 0 { t.price = p }
            t.currency = Rates.code(s("currency")) == "SEK" ? "" : Rates.code(s("currency"))
            if case .number(let v)? = ex["valueNow"], v >= 0 { t.valueNow = v }
            t.warrantyUntil = Day.date(s("warranty")) != nil ? s("warranty") : ""
            if let q = n("qtyOwned"), q >= 1 { t.count = Int(safe: q) ?? 1 }
            t.note = s("note")
            if case .array(let ps)? = o["photos"] { t.photos = ps.compactMap { if case .string(let r) = $0 { file(r) } else { nil } } }
            if case .array(let ps)? = ex["papers"] {
                for p in ps {
                    guard case .object(let po) = p, case .string(let id)? = po["id"], let f = file(id) else { continue }
                    var kind = PaperKind.other
                    if case .string(let k)? = po["kind"] { kind = PaperKind(rawValue: k) ?? .other }
                    var name = "", at = today
                    if case .string(let v)? = po["file"] { name = v }
                    if case .string(let v)? = po["at"], !v.isEmpty { at = String(v.prefix(10)) }
                    t.papers.append(Paper(id: "pp_" + id, kind: kind, file: f, name: name, at: at))
                }
            }
            if case .string(let v)? = ex["manualLink"] { t.manualLink = v }
            if case .object(let m)? = o["maintenance"] {
                var every = 0, last = "", notes = "", link = ""
                if case .number(let v)? = m["intervalDays"] { every = Int(safe: v) ?? every }
                if case .string(let v)? = m["lastDone"] { last = v }
                if case .string(let v)? = m["notes"] { notes = v }
                if case .string(let v)? = m["link"] { link = v }
                if every > 0 || !notes.isEmpty || !link.isEmpty {
                    let first = String(notes.split(separator: "\n").first ?? "").prefix(60)
                    t.care.append(CareTask(id: "pc_" + pid, what: String(first).ifEmpty("Care"),
                                           everyDays: every, last: last, note: [notes, link].filter { !$0.isEmpty }.joined(separator: "\n")))
                }
            }
            if case .array(let ps)? = ex["parts"] { t.parts = ps.compactMap { $0.decoded(SparePart.self) } }
            if case .object(let g)? = ex["gone"] {
                var on = "", how = GoneHow.givenAway, sold: Double?
                if case .string(let v)? = g["on"] { on = v }
                if case .string(let v)? = g["how"] { how = GoneHow(rawValue: v) ?? .givenAway }
                if case .number(let v)? = g["soldFor"] { sold = v }
                t.gone = GoneMark(on: on, how: how, soldFor: sold)
            }
            if case .object(let l)? = ex["lent"], case .string(let to)? = l["to"] {
                var on = ""; if case .string(let v)? = l["on"] { on = v }
                t.lent = LentMark(to: to, on: on)
            }
            if case .string(let v)? = ex["lookedAt"] { t.lookedAt = v } else if case .string(let v)? = ex["checked"] { t.lookedAt = v } else { t.lookedAt = "" }
            if case .string(let v)? = ex["labelCode"] { t.labelCode = v.uppercased() }
            if case .array(let ns)? = ex["notSame"] { t.notSame = ns.compactMap { if case .string(let v) = $0 { "pk_" + v } else { nil } } }
            if case .bool(true)? = ex["sample"] { t.extra["sample"] = .bool(true) }
            // Everything else Packing knew (packing fields, stats …) rides along untouched.
            t.extra["packing"] = .object(o)
            things.append(t)
        }
        guard !things.isEmpty else { throw Problem.noThings }
        var names: [String] = []
        for p in places where things.contains(where: { roomName($0) == p }) && !names.contains(p) { names.append(p) }
        for t in things { let r = roomName(t); if !r.isEmpty && !names.contains(r) { names.append(r) } }
        // Photos once each, in a fixed order.
        let list = files.keys.sorted().map { NewFile(name: $0, bytes: files[$0]!) }
        return Preview(exportedAt: exported, things: things, roomNames: names, files: list, missingFiles: missing, reminders: reminders)
    }

    static func roomName(_ t: Thing) -> String {
        if case .string(let r)? = t.extra["room"] { return r.trimmingCharacters(in: .whitespaces) }
        return ""
    }

    public struct Result: Equatable, Sendable {
        public var added: Int; public var alreadyHere: Int; public var roomsMade: Int
        public init(added: Int, alreadyHere: Int, roomsMade: Int) { self.added = added; self.alreadyHere = alreadyHere; self.roomsMade = roomsMade }
    }

    /// Adds the file's things. Rooms are matched by name (case ignored) or made. A thing already here (same id)
    /// is left exactly as it is here, so bringing the same file twice changes nothing.
    public static func bringIn(_ p: Preview, into d: inout InventoryData, now: Date = .stamp) -> Result {
        var made = 0
        var byName: [String: String] = [:]
        for r in d.liveRooms { byName[r.name.lowercased()] = r.id }
        var rank = (d.liveRooms.map(\.rank).max() ?? -1) + 1
        // Packing names a place in one go ("Hallway closet 1"); here it is a room ("Hallway") and a spot ("Closet 1").
        let names = Array(Set(p.roomNames.map { PlaceSplit.split($0).room })).sorted()
        for name in names where byName[name.lowercased()] == nil {
            let look = StarterRooms.look(for: name, index: rank)
            let r = Room(name: name, colour: look.colour, symbol: look.symbol, rank: rank, now: now)
            d.rooms.append(r); byName[name.lowercased()] = r.id; rank += 1; made += 1
        }
        let have = Set(d.things.map(\.id))
        var added = 0, here = 0
        for var t in p.things {
            if have.contains(t.id) { here += 1; continue }
            let place = PlaceSplit.split(roomName(t))
            t.room = byName[place.room.lowercased()] ?? ""
            if t.spot.isEmpty { t.spot = place.spot }
            t.extra["room"] = nil
            if !t.spot.isEmpty, let i = d.rooms.firstIndex(where: { $0.id == t.room }), !d.rooms[i].spots.contains(t.spot) {
                d.rooms[i].spots.append(t.spot)
            }
            t.meta = Meta(now: now)
            d.things.append(t); added += 1
        }
        d.imports.append(ImportRecord(at: now, from: "AMS Packing" + (p.exportedAt.isEmpty ? "" : " (saved \(p.exportedAt.prefix(10)))"),
                                      things: added, rooms: made, files: p.files.count, alreadyHere: here))
        return Result(added: added, alreadyHere: here, roomsMade: made)
    }

    /// Proof after bringing in: every thing of the file is here with at least its photos, papers, care and parts.
    public static func proves(_ p: Preview, _ d: InventoryData) -> Bool {
        let byID = Dictionary(d.things.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return p.things.allSatisfy { t in
            guard let h = byID[t.id] else { return false }
            if h.isRemoved { return true }     // he removed it here on purpose earlier
            return h.photos.count >= t.photos.count && h.papers.count >= t.papers.count && h.care.count >= t.care.count && h.parts.count >= t.parts.count
        }
    }
}

// MARK: - From AMS Order Journey

/// One thing handed over by AMS Order Journey (named pasteboard, then `amsinventory://add-thing`).
public struct Handoff: Equatable, Sendable {
    public static let pasteboards = ["com.schabbauer.handoff.inventory", "com.schabbauer.handoff.packing"]
    public static let types = ["com.schabbauer.inventory.thing", "com.schabbauer.packing.thing"]
    public var name: String, shop: String, price: Double?, currency: String, boughtOn: String, warrantyUntil: String, serial: String, orderNo: String
    public var photo: Data?
    public var receipt: Data?

    public static func read(_ bytes: Data) -> Handoff? {
        guard let raw = try? JSONDecoder.app.decode(JSONValue.self, from: bytes), case .object(let o) = raw else { return nil }
        func s(_ k: String) -> String { if case .string(let v)? = o[k] { v.trimmingCharacters(in: .whitespacesAndNewlines) } else { "" } }
        func b(_ k: String) -> Data? { if case .string(let v)? = o[k], !v.isEmpty { Data(base64Encoded: v, options: .ignoreUnknownCharacters) } else { nil } }
        var price: Double?
        if case .number(let v)? = o["price"] { price = v } else if case .string(let v)? = o["price"] { price = Money.parse(v) }
        let name = s("name")
        guard !name.isEmpty else { return nil }
        return Handoff(name: name, shop: s("shop"), price: price, currency: s("currency"), boughtOn: s("boughtOn"), warrantyUntil: s("warrantyUntil"),
                       serial: s("serial"), orderNo: s("orderNo"), photo: b("photo"), receipt: b("receipt"))
    }

    /// The thing to open for him (he picks the room), and its files. The same order's thing comes in once.
    public func thing(today: String = Day.today) -> (Thing, [NewFile]) {
        var t = Thing(name: name)
        t.shop = shop; t.price = price; t.currency = Rates.code(currency) == "SEK" ? "" : Rates.code(currency)
        t.bought = Day.date(boughtOn) != nil ? boughtOn : today
        t.warrantyUntil = Day.date(warrantyUntil) != nil ? warrantyUntil : ""
        t.serial = serial
        t.from = "order:" + (orderNo.isEmpty ? name : orderNo)
        var files: [NewFile] = []
        if let p = photo { let n = Files.name(for: p, ext: "jpg"); files.append(NewFile(name: n, bytes: p)); t.photos = [n] }
        if let r = receipt {
            let pdf = r.prefix(4) == Data("%PDF".utf8)
            let n = Files.name(for: r, ext: pdf ? "pdf" : "jpg")
            files.append(NewFile(name: n, bytes: r))
            t.papers = [Paper(kind: .receipt, file: n, name: pdf ? "Receipt \(shop).pdf" : "", at: today)]
        }
        return (t, files)
    }
}

// MARK: - Own backup, and the proofs

public extension InventoryData {
    struct Counts: Equatable { public var things = 0, rooms = 0, buy = 0, unreadable = 0 }
    var counts: Counts { Counts(things: things.count, rooms: rooms.count, buy: buy.count, unreadable: unreadableThings.count) }
    /// A file that holds nothing is never written: it could only ever replace something.
    var holdsNothing: Bool { things.isEmpty && rooms.isEmpty && buy.isEmpty && unreadableThings.isEmpty && imports.isEmpty }
    var isEmpty: Bool { things.isEmpty && rooms.isEmpty }
}

public enum DataGuard {
    /// The proof before a file is written: the bytes decode again and hold as many records as memory.
    public static func bytesHold(_ bytes: Data, _ data: InventoryData) -> Bool {
        guard let back = try? JSONDecoder.app.decode(InventoryData.self, from: bytes) else { return false }
        return back.counts == data.counts
    }
    /// Everything as it was in a safety copy, in a form that holds on every device: the copy's records are stamped
    /// now; what exists now but not in the copy is removed with a tombstone, never silently.
    public static func restored(copy: InventoryData, current: InventoryData, now: Date = .stamp) -> InventoryData {
        func keep<T: Record>(_ c: [T], _ m: [T]) -> [T] {
            var l = c; let ids = Set(c.map(\.id))
            for i in l.indices { l[i].meta.modifiedAt = now }
            for var x in m where !ids.contains(x.id) { if !x.isRemoved { x.meta.deletedAt = now }; x.meta.modifiedAt = now; l.append(x) }
            return l
        }
        var out = copy
        out.things = keep(copy.things, current.things); out.rooms = keep(copy.rooms, current.rooms); out.buy = keep(copy.buy, current.buy)
        out.imports = InventoryData.merged(current, copy).imports
        out.unreadableThings = InventoryData.merged(current, copy).unreadableThings
        out.format = max(copy.format, current.format)
        return out
    }

    /// AMS Inventory's own backup: every record, also removed ones (so a restore can carry removals).
    public static func backup(_ d: InventoryData, now: Date = .stamp) throws -> Data {
        struct Envelope: Encodable { let app: String; let format: String; let version: Int; let exportedAt: String; let data: InventoryData }
        return try JSONEncoder.app.encode(Envelope(app: "AMS Inventory", format: "amsinv-backup", version: 1, exportedAt: Moment.text(now), data: d))
    }
    /// Reads AMS Inventory's own backup (or a bare data file).
    public static func readBackup(_ bytes: Data) -> InventoryData? {
        struct Envelope: Decodable { let format: String; let data: InventoryData }
        if let e = try? JSONDecoder.app.decode(Envelope.self, from: bytes), e.format == "amsinv-backup" { return e.data }
        if let raw = try? JSONDecoder.app.decode(JSONValue.self, from: bytes), case .object(let o) = raw, o["things"] != nil {
            return try? JSONDecoder.app.decode(InventoryData.self, from: bytes)
        }
        return nil
    }

    /// The thing list as a spreadsheet (one row per thing), for insurance or a yearly snapshot.
    public static func csv(_ d: InventoryData, today: String = Day.today, rates: Rates = .builtIn) -> String {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var rows = ["Room;Spot;Thing;Kind;Brand;Model;Serial;Count;Bought;Shop;Price;Currency;Value today (kr);Warranty until;Gone"]
        let names = Dictionary(d.rooms.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        for t in d.liveThings.sorted(by: { (names[$0.room] ?? "~", $0.name) < (names[$1.room] ?? "~", $1.name) }) {
            rows.append([names[t.room] ?? "", t.spot, t.name, t.kind, t.brand, t.model, t.serial, String(t.count), t.bought, t.shop,
                         t.price.map { String(format: "%.2f", $0) } ?? "", Rates.code(t.currency),
                         Value.today(t, today: today, rates: rates).map { String(Int($0.rounded())) } ?? "", t.warrantyUntil,
                         t.gone.map { "\($0.how.word) \($0.on)" } ?? ""].map(q).joined(separator: ";"))
        }
        return rows.joined(separator: "\n") + "\n"
    }
}


/// Splits one of Packing's place names into a room and a spot inside it.
/// "Hallway closet 1" → Hallway / Closet 1 · "Basement / cellar" → Basement / Cellar · "Kitchen" → Kitchen / "" ·
/// a name that starts with no known room ("Golf bag") stays a room of its own.
public enum PlaceSplit {
    /// Known rooms: the words a name may start with, and the room they mean. Longest first.
    static let rooms: [(String, String)] = [
        ("living room", "Living room"), ("shower room", "Shower room"), ("shower", "Shower room"),
        ("bedroom", "Bedroom"), ("hallway", "Hallway"), ("kitchen", "Kitchen"), ("basement", "Basement"),
        ("toilet", "Toilet"), ("bathroom", "Bathroom"), ("utility room", "Utility room"), ("garage", "Garage"),
    ]
    public static func split(_ name: String) -> (room: String, spot: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return ("", "") }
        let low = n.lowercased()
        for (word, room) in rooms where low.hasPrefix(word) {
            let after = low.index(low.startIndex, offsetBy: word.count)
            // Whole words only: "Hallwayish" is not Hallway.
            if after < low.endIndex, let c = low[after...].first, c.isLetter { continue }
            var rest = String(n[n.index(n.startIndex, offsetBy: word.count)...])
            rest = rest.trimmingCharacters(in: CharacterSet(charactersIn: " -/–:,"))
            guard let first = rest.first else { return (room, "") }
            return (room, first.uppercased() + rest.dropFirst())
        }
        return (n, "")
    }
}
