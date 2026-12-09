import Foundation

// What AMS Inventory knows: every thing he owns, the rooms it lives in, and the To buy list for spare parts.
// One JSON file in iCloud Drive (`inventory.json`), merged record by record between devices. Photos and papers are
// separate files in the `Files` folder beside it, named by their content, and only their names live here.
// A field this version does not know is kept as it was (`extra`) and written back, so an older device never throws
// a newer field away. Days are text "2026-12-08" (a calendar day, never a moment).

/// The stamps every record carries for merging between devices.
public struct Meta: Codable, Equatable, Sendable {
    public var createdAt: Date
    public var modifiedAt: Date
    /// Removed records stay as a tombstone so the removal reaches the other devices.
    public var deletedAt: Date?
    public init(now: Date = .stamp) { createdAt = now; modifiedAt = now; deletedAt = nil }
    enum CodingKeys: String, CodingKey { case createdAt, modifiedAt, deletedAt }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        createdAt = try c.get(.createdAt, Date(timeIntervalSince1970: 0))
        modifiedAt = try c.get(.modifiedAt, createdAt)
        deletedAt = try c.opt(.deletedAt)
    }
}

/// Any key, for reading and keeping fields this version does not know.
struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

func unknownFields(_ d: Decoder, known: Set<String>) -> [String: JSONValue] {
    guard let c = try? d.container(keyedBy: AnyKey.self) else { return [:] }
    var out: [String: JSONValue] = [:]
    for k in c.allKeys where !known.contains(k.stringValue) {
        if let v = try? c.decode(JSONValue.self, forKey: k) { out[k.stringValue] = v }
    }
    return out
}
func writeUnknown(_ extra: [String: JSONValue], _ e: Encoder) throws {
    guard !extra.isEmpty else { return }
    var c = e.container(keyedBy: AnyKey.self)
    for (k, v) in extra { try c.encode(v, forKey: AnyKey(k)) }
}
extension KeyedDecodingContainer {
    /// Text, also when the file holds a number there.
    func text(_ key: Key) -> String {
        if let v = try? decodeIfPresent(String.self, forKey: key) { return v }
        if let v = try? decodeIfPresent(Int.self, forKey: key) { return String(v) }
        if let v = try? decodeIfPresent(Double.self, forKey: key) { return String(v) }
        return ""
    }
    func number(_ key: Key) -> Double? {
        if let v = try? decodeIfPresent(Double.self, forKey: key) { return v }
        if let v = try? decodeIfPresent(String.self, forKey: key) { return Money.parse(v) }
        return nil
    }
    func whole(_ key: Key, _ fallback: Int) -> Int {
        if let v = try? decodeIfPresent(Int.self, forKey: key) { return v }
        if let v = try? decodeIfPresent(Double.self, forKey: key) { return Int(safe: v) ?? fallback }
        if let v = try? decodeIfPresent(String.self, forKey: key), let n = Int(v.trimmingCharacters(in: .whitespaces)) { return n }
        return fallback
    }
}

// MARK: - Parts of a thing

/// What a paper is. The raw value is what is stored (the same words AMS Packing used).
public enum PaperKind: String, CaseIterable, Codable, Sendable {
    case receipt, deliveryNote, warrantyCard, manual, invoice, insurance, other
    public var word: String {
        switch self {
        case .receipt: "Receipt"; case .deliveryNote: "Delivery note"; case .warrantyCard: "Warranty card"; case .manual: "Manual"
        case .invoice: "Invoice"; case .insurance: "Insurance paper"; case .other: "Other"
        }
    }
    public var symbol: String {
        switch self {
        case .receipt: "receipt"; case .deliveryNote: "shippingbox"; case .warrantyCard: "checkmark.shield"; case .manual: "book.closed"
        case .invoice: "doc.text"; case .insurance: "umbrella"; case .other: "doc"
        }
    }
    /// Counts as proof of purchase for "claim-ready".
    public var isProof: Bool { self == .receipt || self == .invoice || self == .deliveryNote }
}

/// A paper kept with a thing: a photo or a PDF in the Files folder.
public struct Paper: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: PaperKind
    /// The file's name in the Files folder ("f_1a2b….jpg").
    public var file: String
    /// What the file was called when it came in ("Manual Bosch.pdf"); "" for a photo.
    public var name: String
    /// The day it was added.
    public var at: String
    public init(id: String = newID("p"), kind: PaperKind, file: String, name: String = "", at: String = Day.today) {
        self.id = id; self.kind = kind; self.file = file; self.name = name; self.at = at
    }
    enum K: String, CodingKey { case id, kind, file, name, at }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = c.text(.id); kind = PaperKind(rawValue: c.text(.kind)) ?? .other
        file = c.text(.file); name = c.text(.name); at = c.text(.at)
    }
    public var isPDF: Bool { file.lowercased().hasSuffix(".pdf") || name.lowercased().hasSuffix(".pdf") }
}

/// Something to do again and again: descale every 60 days, change the filter every 180.
public struct CareTask: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var what: String
    /// 0 = no schedule (a note only).
    public var everyDays: Int
    /// The last time it was done ("" = never).
    public var last: String
    public var note: String
    public init(id: String = newID("c"), what: String, everyDays: Int, last: String = "", note: String = "") {
        self.id = id; self.what = what; self.everyDays = everyDays; self.last = last; self.note = note
    }
    enum K: String, CodingKey { case id, what, everyDays, last, note }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = c.text(.id); what = c.text(.what); everyDays = c.whole(.everyDays, 0); last = c.text(.last); note = c.text(.note)
    }
    /// When it is due next: last + every; with no "last" it is due from the day it was set up (today).
    public func nextDue(createdDay: String) -> String {
        guard everyDays > 0 else { return "" }
        return Day.adding(Day.date(last) != nil ? last : createdDay, days: everyDays) ?? ""
    }
    public static let presets: [(String, Int)] = [("Every week", 7), ("Every 2 weeks", 14), ("Every month", 30), ("Every 2 months", 60),
                                                    ("Every 3 months", 91), ("Every 6 months", 182), ("Every year", 365), ("Every 2 years", 730)]
}

/// A part that wears out: a filter, a vacuum bag, a bulb. Every `months` months (0 = bought when needed).
public struct SparePart: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var months: Int
    public var last: String
    /// Where to buy it (a shop's page), "" = none.
    public var link: String
    public init(id: String = newID("s"), name: String, months: Int = 0, last: String = "", link: String = "") {
        self.id = id; self.name = name; self.months = months; self.last = last; self.link = link
    }
    enum K: String, CodingKey { case id, name, months, last, link }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = c.text(.id); name = c.text(.name); months = c.whole(.months, 0); last = c.text(.last); link = c.text(.link)
    }
    public var nextDue: String {
        guard months > 0, let d = Day.date(last), let n = Calendar.current.date(byAdding: .month, value: months, to: d) else { return "" }
        return Day.text(n)
    }
}

public enum GoneHow: String, CaseIterable, Codable, Sendable {
    case sold, givenAway, broken, lost, stolen
    public var word: String {
        switch self { case .sold: "Sold"; case .givenAway: "Given away"; case .broken: "Broken"; case .lost: "Lost"; case .stolen: "Stolen" }
    }
}

/// The thing is no longer his. It stays in the app (and in the insurance list's "Gone this year").
public struct GoneMark: Codable, Equatable, Sendable {
    public var on: String
    public var how: GoneHow
    public var soldFor: Double?
    public init(on: String, how: GoneHow, soldFor: Double? = nil) { self.on = on; self.how = how; self.soldFor = soldFor }
    enum K: String, CodingKey { case on, how, soldFor }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        on = c.text(.on); how = GoneHow(rawValue: c.text(.how)) ?? .givenAway; soldFor = c.number(.soldFor)
    }
}

/// Lent to someone, since a day.
public struct LentMark: Codable, Equatable, Sendable {
    public var to: String
    public var on: String
    public init(to: String, on: String) { self.to = to; self.on = on }
}

// MARK: - The records

/// One thing he owns (a set counts as one thing × count).
public struct Thing: Record, Sendable {
    public static let kindName = "Thing"
    public var id: String
    public var meta: Meta
    public var name: String
    /// The room's id ("" = no room yet).
    public var room: String
    /// Where in the room: "Top shelf", "Wardrobe".
    public var spot: String
    /// Electronics, Kitchen, Tools … ("" = none).
    public var kind: String
    public var brand: String
    public var model: String
    public var serial: String
    /// The barcode number on the box (EAN/UPC), "" = none.
    public var barcode: String
    /// The day it was bought.
    public var bought: String
    public var shop: String
    /// Price for ONE, in `currency`.
    public var price: Double?
    /// ISO code; "" means kronor.
    public var currency: String
    /// His own value-today for ONE, in kronor; nil = worked out (−15 % a year, never under 10 %).
    public var valueNow: Double?
    public var warrantyUntil: String
    public var count: Int
    public var note: String
    /// Its photos (photo record ids in the shared database), the first shown in lists (max 5, as in AMS Packing).
    public var photos: [String]
    /// A cut-out of the first photo (its background removed), "" = none.
    public var cutout: String
    public var papers: [Paper]
    public var manualLink: String
    public var care: [CareTask]
    public var parts: [SparePart]
    public var gone: GoneMark?
    public var lent: LentMark?
    /// The last day he looked at it in the quarterly check.
    public var lookedAt: String
    /// Four letters/digits printed on its QR label ("" = no label yet).
    public var labelCode: String
    /// Things he said are NOT the same as this one (look-alikes).
    public var notSame: [String]
    /// Where it came from: "packing:<id>", "order:<order number>", "" = made here.
    public var from: String
    public var extra: [String: JSONValue]

    public init(id: String = newID("t"), name: String, room: String = "", now: Date = .stamp) {
        self.id = id; meta = Meta(now: now); self.name = name; self.room = room
        spot = ""; kind = ""; brand = ""; model = ""; serial = ""; barcode = ""; bought = ""; shop = ""; price = nil; currency = ""
        valueNow = nil; warrantyUntil = ""; count = 1; note = ""; photos = []; cutout = ""; papers = []; manualLink = ""
        care = []; parts = []; gone = nil; lent = nil; lookedAt = Day.text(now); labelCode = ""; notSame = []; from = ""; extra = [:]
    }

    enum K: String, CodingKey, CaseIterable {
        case id, meta, name, room, spot, kind, brand, model, serial, barcode, bought, shop, price, currency, valueNow, warrantyUntil,
             count, note, photos, cutout, papers, manualLink, care, parts, gone, lent, lookedAt, labelCode, notSame, from
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        meta = try c.get(.meta, Meta(now: Date(timeIntervalSince1970: 0)))
        name = c.text(.name); room = c.text(.room); spot = c.text(.spot); kind = c.text(.kind); brand = c.text(.brand)
        model = c.text(.model); serial = c.text(.serial); barcode = c.text(.barcode); bought = c.text(.bought); shop = c.text(.shop)
        price = c.number(.price); currency = c.text(.currency); valueNow = c.number(.valueNow); warrantyUntil = c.text(.warrantyUntil)
        count = max(1, c.whole(.count, 1)); note = c.text(.note)
        photos = try c.get(.photos, []); cutout = c.text(.cutout)
        papers = try c.get(.papers, []); manualLink = c.text(.manualLink)
        care = try c.get(.care, []); parts = try c.get(.parts, [])
        gone = try c.opt(.gone); lent = try c.opt(.lent)
        lookedAt = c.text(.lookedAt); labelCode = c.text(.labelCode); notSame = try c.get(.notSame, []); from = c.text(.from)
        extra = unknownFields(d, known: Set(K.allCases.map(\.rawValue)))
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(id, forKey: .id); try c.encode(meta, forKey: .meta); try c.encode(name, forKey: .name)
        for (k, v) in [(K.room, room), (.spot, spot), (.kind, kind), (.brand, brand), (.model, model), (.serial, serial), (.barcode, barcode),
                       (.bought, bought), (.shop, shop), (.currency, currency), (.warrantyUntil, warrantyUntil), (.note, note), (.cutout, cutout),
                       (.manualLink, manualLink), (.lookedAt, lookedAt), (.labelCode, labelCode), (.from, from)] where !v.isEmpty {
            try c.encode(v, forKey: k)
        }
        try c.encodeIfPresent(price, forKey: .price); try c.encodeIfPresent(valueNow, forKey: .valueNow)
        if count != 1 { try c.encode(count, forKey: .count) }
        if !photos.isEmpty { try c.encode(photos, forKey: .photos) }
        if !papers.isEmpty { try c.encode(papers, forKey: .papers) }
        if !care.isEmpty { try c.encode(care, forKey: .care) }
        if !parts.isEmpty { try c.encode(parts, forKey: .parts) }
        try c.encodeIfPresent(gone, forKey: .gone); try c.encodeIfPresent(lent, forKey: .lent)
        if !notSame.isEmpty { try c.encode(notSame, forKey: .notSame) }
        try writeUnknown(extra, e)
    }

    public var isGone: Bool { gone != nil }
    /// "Bosch Serie 6" or "".
    public var brandModel: String { [brand, model].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ") }
    /// Every file this thing uses (photos, cut-out, papers).
    public var files: [String] { photos + (cutout.isEmpty ? [] : [cutout]) + papers.map(\.file) }
}

/// A room of the home, with its spots in his order.
public struct Room: Record, Sendable {
    public static let kindName = "Room"
    public var id: String
    public var meta: Meta
    public var name: String
    /// Its colour as hex ("185FA5"); never teal.
    public var colour: String
    /// An SF Symbol.
    public var symbol: String
    /// A photo of the room for its tile ("" = colour only).
    public var photo: String
    /// Place in his list (lower first).
    public var rank: Int
    public var spots: [String]
    public var extra: [String: JSONValue]

    public init(id: String = newID("r"), name: String, colour: String, symbol: String, rank: Int, spots: [String] = [], now: Date = .stamp) {
        self.id = id; meta = Meta(now: now); self.name = name; self.colour = colour; self.symbol = symbol; photo = ""
        self.rank = rank; self.spots = spots; extra = [:]
    }
    enum K: String, CodingKey, CaseIterable { case id, meta, name, colour, symbol, photo, rank, spots }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        meta = try c.get(.meta, Meta(now: Date(timeIntervalSince1970: 0)))
        name = c.text(.name); colour = c.text(.colour); symbol = c.text(.symbol); photo = c.text(.photo)
        rank = c.whole(.rank, 0); spots = try c.get(.spots, [])
        extra = unknownFields(d, known: Set(K.allCases.map(\.rawValue)))
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(id, forKey: .id); try c.encode(meta, forKey: .meta); try c.encode(name, forKey: .name)
        try c.encode(colour, forKey: .colour); try c.encode(symbol, forKey: .symbol); try c.encode(rank, forKey: .rank)
        if !photo.isEmpty { try c.encode(photo, forKey: .photo) }
        if !spots.isEmpty { try c.encode(spots, forKey: .spots) }
        try writeUnknown(extra, e)
    }
}

/// A line on Inventory's own To buy list, usually a spare part ("Water filter for Fridge").
public struct BuyLine: Record, Sendable {
    public static let kindName = "To buy"
    public var id: String
    public var meta: Meta
    public var text: String
    /// The thing and part it is for ("" = typed by hand).
    public var thing: String
    public var part: String
    /// The day it was bought ("" = still to buy).
    public var done: String
    public var extra: [String: JSONValue]
    public init(id: String = newID("b"), text: String, thing: String = "", part: String = "", now: Date = .stamp) {
        self.id = id; meta = Meta(now: now); self.text = text; self.thing = thing; self.part = part; done = ""; extra = [:]
    }
    enum K: String, CodingKey, CaseIterable { case id, meta, text, thing, part, done }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        meta = try c.get(.meta, Meta(now: Date(timeIntervalSince1970: 0)))
        text = c.text(.text); thing = c.text(.thing); part = c.text(.part); done = c.text(.done)
        extra = unknownFields(d, known: Set(K.allCases.map(\.rawValue)))
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(id, forKey: .id); try c.encode(meta, forKey: .meta); try c.encode(text, forKey: .text)
        for (k, v) in [(K.thing, thing), (.part, part), (.done, done)] where !v.isEmpty { try c.encode(v, forKey: k) }
        try writeUnknown(extra, e)
    }
}

/// One time something was brought in (the AMS Packing move, an Order Journey hand-over), for the record.
public struct ImportRecord: Codable, Equatable, Sendable {
    public var at: Date
    public var from: String
    public var things: Int
    public var rooms: Int
    public var files: Int
    public var alreadyHere: Int
    public init(at: Date, from: String, things: Int, rooms: Int, files: Int, alreadyHere: Int) {
        self.at = at; self.from = from; self.things = things; self.rooms = rooms; self.files = files; self.alreadyHere = alreadyHere
    }
}

// MARK: - The whole file

public struct InventoryData: Codable, Equatable, Sendable {
    /// Raised when a change means an older version must not write the file any more.
    public static let currentFormat = 2
    public var format: Int
    public var things: [Thing]
    public var rooms: [Room]
    public var buy: [BuyLine]
    /// His own kinds, once he changed them ([] = the starter kinds).
    public var kinds: [String]
    /// When he last changed the kinds: the newer list wins when two devices meet ("" = never).
    public var kindsChangedAt: String
    public var imports: [ImportRecord]
    /// Entries this version could not read, kept exactly as they were.
    public var unreadableThings: [JSONValue]
    public var extra: [String: JSONValue]

    public init() { format = InventoryData.currentFormat; things = []; rooms = []; buy = []; kinds = []; kindsChangedAt = ""; imports = []; unreadableThings = []; extra = [:] }

    enum K: String, CodingKey, CaseIterable { case format, things, rooms, buy, kinds, kindsChangedAt, imports, unreadableThings }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        format = c.whole(.format, 1)
        let t: (items: [Thing], unreadable: [JSONValue]) = try c.lossy(.things)
        things = t.items
        let r: (items: [Room], unreadable: [JSONValue]) = try c.lossy(.rooms)
        rooms = r.items
        let b: (items: [BuyLine], unreadable: [JSONValue]) = try c.lossy(.buy)
        buy = b.items
        kinds = try c.get(.kinds, [])
        kindsChangedAt = (try? c.decodeIfPresent(String.self, forKey: .kindsChangedAt)) ?? ""
        imports = (try? c.get(.imports, [ImportRecord]())) ?? []
        unreadableThings = (try c.get(.unreadableThings, [JSONValue]())) + t.unreadable + r.unreadable + b.unreadable
        extra = unknownFields(d, known: Set(K.allCases.map(\.rawValue)))
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(format, forKey: .format); try c.encode(things, forKey: .things); try c.encode(rooms, forKey: .rooms)
        try c.encode(buy, forKey: .buy)
        if !kinds.isEmpty { try c.encode(kinds, forKey: .kinds) }
        if !kindsChangedAt.isEmpty { try c.encode(kindsChangedAt, forKey: .kindsChangedAt) }
        if !imports.isEmpty { try c.encode(imports, forKey: .imports) }
        if !unreadableThings.isEmpty { try c.encode(unreadableThings, forKey: .unreadableThings) }
        try writeUnknown(extra, e)
    }

    public var isFromNewerVersion: Bool { format > InventoryData.currentFormat }

    /// Two copies become one: per record, the newest change wins.
    public static func merged(_ a: InventoryData, _ b: InventoryData) -> InventoryData {
        var out = a
        out.format = max(a.format, b.format)
        out.things = mergeRecords(a.things, b.things)
        out.rooms = mergeRecords(a.rooms, b.rooms)
        out.buy = mergeRecords(a.buy, b.buy)
        // The list changed last wins (ISO moments sort as text); a stamped list also wins over an unstamped one.
        let newer = b.kindsChangedAt > a.kindsChangedAt ? b : a
        out.kinds = newer.kindsChangedAt.isEmpty ? (a.kinds.isEmpty ? b.kinds : a.kinds) : newer.kinds
        out.kindsChangedAt = newer.kindsChangedAt
        out.imports = a.imports + b.imports.filter { i in !a.imports.contains(i) }
        out.unreadableThings = a.unreadableThings + b.unreadableThings.filter { !a.unreadableThings.contains($0) }
        for (k, v) in b.extra where out.extra[k] == nil { out.extra[k] = v }
        return out
    }

    // Live views (no tombstones).
    public var liveThings: [Thing] { things.filter { !$0.isRemoved } }
    /// Things he still owns.
    public var owned: [Thing] { liveThings.filter { !$0.isGone } }
    public var liveRooms: [Room] { rooms.filter { !$0.isRemoved }.sorted { ($0.rank, $0.name) < ($1.rank, $1.name) } }
    public var liveBuy: [BuyLine] { buy.filter { !$0.isRemoved } }
    public var kindList: [String] { kinds.isEmpty ? Kinds.starter : kinds }
    public func thing(_ id: String) -> Thing? { things.first { $0.id == id && !$0.isRemoved } }
    public func room(_ id: String) -> Room? { rooms.first { $0.id == id && !$0.isRemoved } }
    /// Every file any record uses (so nothing in the Files folder is ever cleared while in use).
    public var filesInUse: Set<String> { Set(things.flatMap(\.files) + rooms.map(\.photo).filter { !$0.isEmpty }) }
}


public extension Int {
    /// A whole number from any Double, without crashing on NaN, infinity or huge values (nil then).
    init?(safe v: Double) {
        guard v.isFinite, v > Double(Int.min), v < Double(Int.max) else { return nil }
        self = Int(v)
    }
}
