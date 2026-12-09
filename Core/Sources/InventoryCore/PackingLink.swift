import Foundation

// "One home" (0.2, his yes of 9 Dec 2026): a thing lives ONCE, in AMS Packing's iCloud database (the "items" table),
// and both apps read and write that same record. This file is the only place that knows how a Packing item and an
// Inventory thing map onto each other.
//
// THE RULE THAT KEEPS HIS DATA SAFE: a save writes ONLY the fields that changed on the page, onto the item exactly
// as it was read. Every other key — Packing's packing fields, stats, kits, keys this app has never heard of — stays
// byte for byte. So a thing opened and saved unchanged writes nothing at all (`apply` returns the item unchanged),
// which the data test proves on a whole library.
//
// Where each field lives in the item (Packing shows the ones it knows):
//   name · manufacturer (brand) · model · serial · acquired (bought) · price · currency · warranty (until) ·
//   qtyOwned (count) · note · photos (photo record ids) · storage (ROOM NAME) + spot · shop · valueNow · papers ·
//   manualLink · parts · gone · lent · lookedAt · labelCode · notSame       ← Packing knows these
//   invKind · barcode · invCare · invCutout · invFrom                       ← Inventory only; Packing keeps them
// Packing's to-do prompts (itemType "reminder") are not things and are never shown or touched.

public enum PackingLink {
    public typealias Object = [String: JSONValue]

    /// An item record as the store holds it.
    public struct ItemRecord: Equatable, Sendable {
        public var key: String
        public var json: Object
        public var updatedAt: Date
        public init(key: String, json: Object, updatedAt: Date) { self.key = key; self.json = json; self.updatedAt = updatedAt }
    }

    /// Is this item a thing (not one of Packing's to-do prompts)?
    public static func isThing(_ o: Object) -> Bool { s(o, "itemType") != "reminder" }

    // MARK: Rooms

    /// The id of a room made from a Packing place name — the same on every device, so two devices meeting the same
    /// place make ONE room ("Basement" → "r_basement").
    public static func roomID(forName name: String) -> String {
        let slug = name.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "-" }.joined()
        return "r_" + slug
    }

    /// Where an item is kept, as a room NAME and a spot: Packing's own spot when it has one (then `storage` is the
    /// room), else its place name split the way 0.1.1 split it ("Hallway closet 1" → Hallway / Closet 1).
    public static func place(_ o: Object) -> (room: String, spot: String) {
        let storage = s(o, "storage").trimmingCharacters(in: .whitespaces)
        let spot = s(o, "spot")
        if !spot.isEmpty { return (storage, spot) }
        return PlaceSplit.split(storage)
    }

    /// Rooms the items name that the list does not have yet, made with ids from their names.
    public static func missingRooms(for items: [Object], in rooms: [Room], now: Date = .stamp) -> [Room] {
        var have = Set(rooms.filter { !$0.isRemoved }.map { $0.name.lowercased() })
        let ids = Set(rooms.map(\.id))
        var rank = (rooms.map(\.rank).max() ?? -1) + 1
        var out: [Room] = []
        for name in items.filter(isThing).map({ place($0).room }).filter({ !$0.isEmpty }).sorted()
        where !have.contains(name.lowercased()) && !ids.contains(roomID(forName: name)) {
            let look = StarterRooms.look(for: name, index: rank)
            out.append(Room(id: roomID(forName: name), name: name, colour: look.colour, symbol: look.symbol, rank: rank, now: now))
            have.insert(name.lowercased()); rank += 1
        }
        return out
    }

    // MARK: Item → thing

    public static func thing(_ r: ItemRecord, rooms: [Room]) -> Thing {
        let o = r.json
        var t = Thing(id: r.key, name: s(o, "name"), now: r.updatedAt)
        t.meta = Meta(now: r.updatedAt)
        let p = place(o)
        if !p.room.isEmpty {
            t.room = rooms.first { !$0.isRemoved && $0.name.lowercased() == p.room.lowercased() }?.id ?? roomID(forName: p.room)
        }
        t.spot = p.spot
        let kind = s(o, "invKind")
        t.kind = !kind.isEmpty ? kind : (Kinds.starter.first { $0.lowercased() == s(o, "category").lowercased() } ?? "")
        t.brand = s(o, "manufacturer"); t.model = s(o, "model"); t.serial = s(o, "serial"); t.barcode = s(o, "barcode")
        t.bought = day(s(o, "acquired")); t.shop = s(o, "shop")
        if let v = n(o, "price"), v > 0 { t.price = v }
        t.currency = Rates.code(s(o, "currency")) == "SEK" ? "" : Rates.code(s(o, "currency"))
        if let v = n(o, "valueNow"), v >= 0 { t.valueNow = v }
        t.warrantyUntil = day(s(o, "warranty"))
        if let q = n(o, "qtyOwned"), q >= 1 { t.count = Int(safe: q) ?? 1 }
        t.note = s(o, "note")
        t.photos = strings(o["photos"])
        t.cutout = s(o, "invCutout")
        t.papers = rows(o["papers"]).compactMap { row in
            let id = s(row, "id")
            guard !id.isEmpty else { return nil }
            return Paper(id: id, kind: PaperKind(rawValue: s(row, "kind")) ?? .other, file: id, name: s(row, "file"), at: day(s(row, "at")))
        }
        t.manualLink = s(o, "manualLink")
        if case .array(let list)? = o["invCare"] { t.care = list.compactMap { $0.decoded(CareTask.self) } } else { t.care = care(fromMaintenance: o) }
        t.parts = rows(o["parts"]).compactMap { JSONValue.object($0).decoded(SparePart.self) }
        if case .object(let g)? = o["gone"] {
            t.gone = GoneMark(on: s(g, "on"), how: GoneHow(rawValue: s(g, "how")) ?? .givenAway, soldFor: n(g, "soldFor"))
        }
        if case .object(let l)? = o["lent"], !s(l, "to").isEmpty { t.lent = LentMark(to: s(l, "to"), on: s(l, "on")) }
        t.lookedAt = s(o, "lookedAt").ifEmpty(s(o, "checked"))
        t.labelCode = s(o, "labelCode").uppercased()
        t.notSame = strings(o["notSame"])
        t.from = s(o, "invFrom")
        return t
    }

    /// Packing's care record (one schedule and a note) as Inventory's care list, until Inventory saves its own.
    static func care(fromMaintenance o: Object) -> [CareTask] {
        guard case .object(let m)? = o["maintenance"] else { return [] }
        let every = n(m, "intervalDays").flatMap { Int(safe: $0) } ?? 0
        let notes = s(m, "notes"), link = s(m, "link")
        guard every > 0 || !notes.isEmpty || !link.isEmpty else { return [] }
        let first = String(String(notes.split(separator: "\n").first ?? "").prefix(60))
        return [CareTask(id: "pc_" + s(o, "id"), what: first.ifEmpty("Care"), everyDays: every, last: day(s(m, "lastDone")),
                         note: [notes, link].filter { !$0.isEmpty }.joined(separator: "\n"))]
    }

    // MARK: Thing → item (only what changed)

    /// The item with the thing's changes written in. `rooms` names the thing's room. A field that reads the same as
    /// before is not written, so an unchanged thing gives back the item exactly as it was.
    public static func apply(_ t: Thing, onto r: ItemRecord, rooms: [Room]) -> Object {
        let was = thing(r, rooms: rooms)
        var o = r.json
        func set(_ k: String, _ v: JSONValue?) { o[k] = v }
        func text(_ v: String) -> JSONValue? { v.isEmpty ? nil : .string(v) }
        if t.name != was.name { set("name", .string(t.name)) }
        if t.room != was.room || t.spot != was.spot {
            let name = rooms.first { $0.id == t.room }?.name ?? ""
            set("storage", .string(name)); set("spot", text(t.spot))
        }
        if t.kind != was.kind { set("invKind", text(t.kind)) }
        if t.brand != was.brand { set("manufacturer", .string(t.brand)) }
        if t.model != was.model { set("model", .string(t.model)) }
        if t.serial != was.serial { set("serial", .string(t.serial)) }
        if t.barcode != was.barcode { set("barcode", text(t.barcode)) }
        if t.bought != was.bought { set("acquired", .string(t.bought)) }
        if t.shop != was.shop { set("shop", text(t.shop)) }
        if t.price != was.price { set("price", .number(t.price ?? 0)) }
        if t.currency != was.currency { set("currency", .string(t.currency.isEmpty ? "SEK" : t.currency)) }
        if t.valueNow != was.valueNow { set("valueNow", t.valueNow.map { .number($0) }) }
        if t.warrantyUntil != was.warrantyUntil { set("warranty", .string(t.warrantyUntil)) }
        if t.count != was.count { set("qtyOwned", .number(Double(t.count))) }
        if t.note != was.note { set("note", .string(t.note)) }
        if t.photos != was.photos {
            set("photos", .array(t.photos.map { .string($0) }))
            if t.photos.first != was.photos.first { set("thumb", .string("")) }   // Packing's small list picture was of the old first photo
        }
        if t.cutout != was.cutout { set("invCutout", text(t.cutout)) }
        if t.papers != was.papers {
            // Packing's own rows are kept as they were (their moment "at", keys only Packing knows); changes go on top.
            let old = Dictionary(rows(r.json["papers"]).map { (s($0, "id"), $0) }, uniquingKeysWith: { a, _ in a })
            let list: [JSONValue] = t.papers.map { p in
                var row = old[p.id] ?? [:]
                row["id"] = .string(p.id); row["kind"] = .string(p.kind.rawValue)
                if day(s(row, "at")) != p.at { row["at"] = .string(p.at) }
                if s(row, "file") != p.name { row["file"] = text(p.name) }
                return .object(row)
            }
            set("papers", list.isEmpty ? nil : .array(list))
        }
        if t.manualLink != was.manualLink { set("manualLink", text(t.manualLink)) }
        if t.care != was.care { set("invCare", t.care.isEmpty ? .array([]) : encoded(t.care)) }
        if t.parts != was.parts {
            let old = Dictionary(rows(r.json["parts"]).map { (s($0, "id"), $0) }, uniquingKeysWith: { a, _ in a })
            let list: [JSONValue] = t.parts.map { p in
                var row = old[p.id] ?? [:]
                if case .object(let mine)? = encoded(p) { for (k, v) in mine { row[k] = v } }
                for k in ["last", "link"] where s(row, k).isEmpty { row[k] = nil }
                if (n(row, "months") ?? 0) == 0 { row["months"] = nil }
                return .object(row)
            }
            set("parts", list.isEmpty ? nil : .array(list))
        }
        if t.gone != was.gone { set("gone", t.gone.flatMap { encoded($0) }) }
        if t.lent != was.lent { set("lent", t.lent.flatMap { encoded($0) }) }
        if t.lookedAt != was.lookedAt { set("lookedAt", text(t.lookedAt)) }
        if t.labelCode != was.labelCode { set("labelCode", text(t.labelCode)) }
        if t.notSame != was.notSame { set("notSame", t.notSame.isEmpty ? nil : .array(t.notSame.map { .string($0) })) }
        if t.from != was.from { set("invFrom", text(t.from)) }
        return o
    }

    /// A new item for a thing made in Inventory: what Packing's own "new thing" carries, with the thing written in.
    /// It can be packed like any other (Packing offers it on its lists).
    public static func newItem(_ t: Thing, rooms: [Room]) -> Object {
        let base: Object = [
            "id": .string(t.id), "name": .string(""), "swedish": .string(""), "qty": .string(""),
            "category": .string("Comfort & misc"), "container": .string(""), "phase": .string("week"), "itemType": .string("item"),
            "charging": .bool(false), "chargeType": .string(""), "shortList": .bool(false),
            "seasons": .array([]), "contexts": .array([]), "transports": .array([]), "catering": .array([]), "weather": .array([]),
            "sub": .array([]), "note": .string(""), "weight": .number(0), "liquid": .bool(false), "restricted": .bool(false),
            "perNight": .bool(false), "consumable": .bool(false), "section": .string(""), "kit": .string(""), "packer": .string(""),
            "storage": .string(""), "photos": .array([]), "thumb": .string(""), "maintenance": .null,
            "stats": .object(["packed": .number(0), "used": .number(0), "unused": .number(0), "skipped": .number(0), "lastReviewed": .string("")]),
            "color": .string(""), "size": .string(""), "manufacturer": .string(""), "model": .string(""), "ownedBy": .string(""),
            "acquired": .string(""), "price": .number(0), "currency": .string(""), "purchaseLink": .string(""), "expiry": .string(""),
            "condition": .string(""), "retired": .bool(false), "retiredReason": .string(""), "serial": .string(""),
            "qtyOwned": .number(0), "warranty": .string(""), "capacityL": .number(0), "maxKg": .number(0), "keep": .bool(false),
        ]
        return apply(t, onto: ItemRecord(key: t.id, json: base, updatedAt: .distantPast), rooms: rooms)
    }

    /// A photo record's small JSON, as Packing writes it.
    public static func photoJSON(id: String, createdAt: Date, mime: String) -> Object {
        ["id": .string(id), "createdAt": .string(Moment.text(createdAt)), "mime": .string(mime)]
    }

    /// A new record id in Packing's own form ("mvalax7b-18e-qbvgw7"): time, a counter, six random letters.
    public static func newID(now: Date = Date()) -> String {
        let t = String(Int(now.timeIntervalSince1970 * 1000), radix: 36)
        let letters = "abcdefghijklmnopqrstuvwxyz0123456789"
        let rnd = String((0..<6).map { _ in letters.randomElement()! })
        return "\(t)-\(String(Int.random(in: 0..<1296), radix: 36))-\(rnd)"
    }

    // MARK: Twins

    /// CloudKit cannot keep a key unique: two rows may hold one item. Packing's rule decides which one counts — the
    /// newer, then the greater JSON text — so both apps show the same one.
    public static func winner(_ a: ItemRecord, _ b: ItemRecord) -> ItemRecord {
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt ? a : b }
        return text(a.json) >= text(b.json) ? a : b
    }
    public static func settled(_ all: [ItemRecord]) -> [ItemRecord] {
        var best: [String: ItemRecord] = [:]
        var order: [String] = []
        for r in all { if let h = best[r.key] { best[r.key] = winner(h, r) } else { best[r.key] = r; order.append(r.key) } }
        return order.compactMap { best[$0] }
    }

    // MARK: Small readers

    public static func s(_ o: Object, _ k: String) -> String {
        switch o[k] { case .string(let v)?: v; case .number(let v)?: v == v.rounded() ? String(Int(safe: v) ?? 0) : String(v); default: "" }
    }
    public static func n(_ o: Object, _ k: String) -> Double? {
        switch o[k] { case .number(let v)?: v; case .string(let v)?: Money.parse(v); default: nil }
    }
    public static func strings(_ v: JSONValue?) -> [String] {
        guard case .array(let a)? = v else { return [] }
        return a.compactMap { if case .string(let x) = $0, !x.isEmpty { x } else { nil } }
    }
    public static func rows(_ v: JSONValue?) -> [Object] {
        guard case .array(let a)? = v else { return [] }
        return a.compactMap { if case .object(let o) = $0 { o } else { nil } }
    }
    /// A calendar day from Packing's text: "2026-12-08" as it is, an ISO moment cut to its day, anything else "".
    static func day(_ v: String) -> String {
        let d = String(v.prefix(10))
        return Day.date(d) != nil ? d : ""
    }
    static func encoded<T: Encodable>(_ v: T) -> JSONValue? {
        guard let bytes = try? JSONEncoder().encode(v) else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: bytes)
    }
    public static func text(_ o: Object) -> String {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        return (try? e.encode(JSONValue.object(o))).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
