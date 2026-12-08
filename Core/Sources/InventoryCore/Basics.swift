import Foundation

// Every record decodes TOLERANTLY towards what is MISSING: a missing key gets its default and an unknown key is
// ignored — so a newer version never fails to read an older file, and an older device never fails to read a newer one.
// But a key that is THERE with the wrong kind of value makes the record unreadable, and an unreadable record is kept
// exactly as it is in the file (see `lossy`), never replaced by defaults: defaults would be saved back and the real
// content lost (the safe-reading rule).

public extension KeyedDecodingContainer {
    /// The value, or the fallback when the key is missing or null. Throws when the value is of the wrong kind.
    func get<T: Decodable>(_ key: Key, _ fallback: T) throws -> T { try decodeIfPresent(T.self, forKey: key) ?? fallback }
    func opt<T: Decodable>(_ key: Key) throws -> T? { try decodeIfPresent(T.self, forKey: key) }

    /// A list read element by element. What cannot be read is handed back untouched, to be written back as it was.
    /// Throws only when an entry cannot even be KEPT as it is (a number no computer number can hold): then the whole
    /// file counts as damaged and a person decides — the rest of the list is never silently dropped.
    func lossy<T: Decodable>(_ key: Key) throws -> (items: [T], unreadable: [JSONValue]) {
        guard contains(key) else { return ([], []) }
        guard var list = try? nestedUnkeyedContainer(forKey: key) else {
            // The key holds something that is not a list: keep it whole.
            if let raw = try? decode(JSONValue.self, forKey: key), raw != .null { return ([], [raw]) }
            return ([], [])
        }
        var items: [T] = [], bad: [JSONValue] = []
        while !list.isAtEnd {
            let raw = try list.decode(JSONValue.self)
            if raw != .null, let item = raw.decoded(T.self) { items.append(item) } else if raw != .null { bad.append(raw) }
        }
        return (items, bad)
    }
}

/// Any JSON value, kept exactly — for records this version cannot read.
public enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): if v == v.rounded(), abs(v) < 9_007_199_254_740_992 { try c.encode(Int64(v)) } else { try c.encode(v) }
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
    public func decoded<T: Decodable>(_ type: T.Type) -> T? {
        guard let bytes = try? JSONEncoder().encode(self) else { return nil }
        return try? JSONDecoder.app.decode(T.self, from: bytes)
    }
}

public extension Date {
    /// A moment cut to whole milliseconds — what the file holds. Stamps are made with this, so a record read back
    /// from the file is exactly equal to the one in memory.
    var toMillisecond: Date { Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate * 1000).rounded() / 1000) }
    static var stamp: Date { Date().toMillisecond }
}

/// A record that can be merged between devices: the newest change wins, removed ones carry a tombstone.
public protocol Record: Codable, Identifiable, Equatable where ID == String {
    var id: String { get set }
    var meta: Meta { get set }
    /// The English word for this kind of record ("Step", "List").
    static var kindName: String { get }
}
public extension Record {
    var isRemoved: Bool { meta.deletedAt != nil }
}

/// Newest change per record wins; records only one side knows are kept. Order: a's order, then b's new ones.
/// Two different versions with the very same time are settled the same way on every device (never by which side
/// was given first), so two devices cannot each keep their own.
public func mergeRecords<T: Record>(_ a: [T], _ b: [T]) -> [T] {
    var byID: [String: T] = [:]
    var order: [String] = []
    for r in a { if byID[r.id] == nil { order.append(r.id) }; byID[r.id] = r }
    for r in b {
        if let have = byID[r.id] {
            if r.meta.modifiedAt > have.meta.modifiedAt { byID[r.id] = r }
            else if r.meta.modifiedAt == have.meta.modifiedAt, r != have, tieKey(r) > tieKey(have) { byID[r.id] = r }
        } else { byID[r.id] = r; order.append(r.id) }
    }
    return order.compactMap { byID[$0] }
}
private func tieKey<T: Record>(_ r: T) -> String {
    ((try? JSONEncoder.line.encode(r)).flatMap { String(data: $0, encoding: .utf8) }) ?? r.id
}

public func newID(_ prefix: String) -> String { prefix + "_" + UUID().uuidString.prefix(12).lowercased() }

public extension JSONDecoder {
    /// Reads moments with or without parts of a second (older files have none).
    static let app: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let text = try dec.singleValueContainer().decode(String.self)
            if let v = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return v.toMillisecond }
            if let v = try? Date(text, strategy: Date.ISO8601FormatStyle()) { return v }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "not a moment: \(text)"))
        }
        return d
    }()
}
public extension JSONEncoder {
    private static func moments(_ e: JSONEncoder) {
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(Moment.text(date))
        }
    }
    static let app: JSONEncoder = { let e = JSONEncoder(); moments(e); e.outputFormatting = [.sortedKeys, .prettyPrinted]; return e }()
    /// One line, for the change log.
    static let line: JSONEncoder = { let e = JSONEncoder(); moments(e); e.outputFormatting = [.sortedKeys]; return e }()
}

/// A moment as the file holds it: "2026-11-30T10:00:00.163Z", from WHOLE milliseconds counted by ourselves.
public enum Moment {
    public static func text(_ date: Date) -> String {
        let ms = (date.timeIntervalSince1970 * 1000).rounded()
        let whole = (ms / 1000).rounded(.down)
        let part = Int(ms - whole * 1000)
        let base = Date(timeIntervalSince1970: whole).formatted(Date.ISO8601FormatStyle())      // "…T10:00:00Z"
        return base.dropLast() + "." + String(format: "%03d", part) + "Z"
    }
}

// MARK: - Days as text

/// A day as text: "2026-12-08", read in the DEVICE's own calendar and time zone. Kept as text so nothing is ever
/// shifted by a time zone later: the day an evening walk-through belongs to is decided once, when it starts.
public enum Day {
    public static func text(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    public static var today: String { text(Date()) }
    /// The start of that day; nil when the text is not "yyyy-MM-dd" or not a real day.
    public static func date(_ text: String, calendar: Calendar = .current) -> Date? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        guard let out = calendar.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        // A made-up day ("2026-02-31") would roll over into March: it does not count.
        let back = calendar.dateComponents([.year, .month, .day], from: out)
        return back.year == y && back.month == m && back.day == d ? calendar.startOfDay(for: out) : nil
    }
    public static func adding(_ text: String, days: Int, calendar: Calendar = .current) -> String? {
        guard let d = date(text, calendar: calendar), let out = calendar.date(byAdding: .day, value: days, to: d) else { return nil }
        return self.text(out, calendar: calendar)
    }
}
