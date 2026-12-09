import Foundation

// The rules of AMS Inventory, with no screens: money and value today, the starter rooms and kinds, what needs
// looking after, claim-ready, reading serials and receipts, labels, look-alikes, and the Swedish letters.
// Tested with `swift test --package-path Core`.

// MARK: - Money

public enum Money {
    /// "1 299,50 kr", "1299.5", "€549" → 1299.5 / 549. nil when no number is in it.
    public static func parse(_ text: String) -> Double? {
        var s = text.replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: " ", with: "")
        s = String(s.filter { $0.isNumber || $0 == "," || $0 == "." || $0 == "-" })
        guard s.contains(where: \.isNumber) else { return nil }
        // "1.299,50" → comma is the decimal mark; "1,299.50" → dot is.
        if let c = s.lastIndex(of: ","), let d = s.lastIndex(of: ".") {
            s = c > d ? s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") : s.replacingOccurrences(of: ",", with: "")
        } else if s.contains(",") {
            let tail = s.split(separator: ",").last ?? ""
            s = tail.count == 3 && s.filter({ $0 == "," }).count >= 1 && !s.hasPrefix("0,") ? s.replacingOccurrences(of: ",", with: "") : s.replacingOccurrences(of: ",", with: ".")
        }
        return Double(s)
    }
    /// "1 299 kr" (whole kronor, spaces between thousands).
    public static func kr(_ v: Double) -> String { grouped(Int(v.rounded())) + " kr" }
    public static func grouped(_ n: Int) -> String {
        let digits = String(abs(n)); var out = ""
        for (i, ch) in digits.reversed().enumerated() { if i > 0 && i % 3 == 0 { out.append(" ") }; out.append(ch) }
        return (n < 0 ? "−" : "") + String(out.reversed())
    }
    /// A price in its own currency: "549 EUR", or "1 299 kr" for kronor.
    public static func words(_ v: Double, currency: String) -> String {
        let code = Rates.code(currency)
        if code == "SEK" { return kr(v) }
        let whole = v == v.rounded() ? grouped(Int(v)) : String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",")
        return whole + " " + code
    }
}

/// Kronor for foreign prices. The built-in rates are used until the day's rates are fetched (the app keeps those).
public struct Rates: Codable, Equatable, Sendable {
    /// Kronor for ONE unit of each currency.
    public var perUnit: [String: Double]
    public var day: String
    public static let builtIn = Rates(perUnit: ["SEK": 1, "EUR": 11.5, "USD": 10.6, "GBP": 13.4, "NOK": 1.0, "DKK": 1.54, "CHF": 12.1, "JPY": 0.07], day: "")
    public init(perUnit: [String: Double], day: String) { self.perUnit = perUnit; self.day = day }
    /// "€" → EUR, "kr"/"" → SEK, "$" → USD, "£" → GBP.
    public static func code(_ c: String) -> String {
        let t = c.trimmingCharacters(in: .whitespaces).uppercased()
        switch t { case "", "KR", "SEK", ":-": return "SEK"; case "€": return "EUR"; case "$": return "USD"; case "£": return "GBP"; default: return t }
    }
    public func kronor(_ v: Double, _ currency: String) -> Double? { perUnit[Rates.code(currency)].map { v * $0 } }
    /// The day's rates from frankfurter.app (`?from=SEK` gives units per kronor); nil when the answer cannot be read.
    public static func parse(_ data: Data, day: String) -> Rates? {
        struct A: Decodable { let rates: [String: Double] }
        guard let a = try? JSONDecoder().decode(A.self, from: data), !a.rates.isEmpty else { return nil }
        var out: [String: Double] = ["SEK": 1]
        for (k, v) in a.rates where v > 0 { out[k] = 1 / v }
        return Rates(perUnit: out, day: day)
    }
}

// MARK: - Value

public enum Value {
    /// Price of ONE in kronor (nil when no price or an unknown currency).
    public static func priceKr(_ t: Thing, rates: Rates = .builtIn) -> Double? {
        guard let p = t.price, p > 0 else { return nil }
        return rates.kronor(p, t.currency)
    }
    /// Worth today for ONE, in kronor: his own figure, else the price less 15 % a year, never under 10 % of it.
    public static func todayOne(_ t: Thing, today: String = Day.today, rates: Rates = .builtIn) -> Double? {
        if let v = t.valueNow, v >= 0 { return v }
        guard let p = priceKr(t, rates: rates) else { return nil }
        guard let b = Day.date(t.bought), let now = Day.date(today) else { return p }
        let years = max(0, now.timeIntervalSince(b) / (365.25 * 86_400))
        return max(p * 0.10, p * pow(0.85, years))
    }
    /// Worth today for all of them (× count).
    public static func today(_ t: Thing, today: String = Day.today, rates: Rates = .builtIn) -> Double? {
        todayOne(t, today: today, rates: rates).map { $0 * Double(t.count) }
    }
    public struct Total: Equatable { public var things: Int; public var value: Double; public var unpriced: Int }
    public static func total(_ list: [Thing], today: String = Day.today, rates: Rates = .builtIn) -> Total {
        var v = 0.0, n = 0, none = 0
        for t in list where !t.isGone && !t.isRemoved {
            n += t.count
            if let x = Value.today(t, today: today, rates: rates) { v += x } else { none += 1 }
        }
        return Total(things: n, value: v, unpriced: none)
    }
    /// The 3-year complaint right (reklamationsrätt) ends 3 years after the day bought.
    public static func complaintUntil(_ t: Thing) -> String { Day.date(t.bought) == nil ? "" : (Day.addingYears(t.bought, 3) ?? "") }
    /// The last day a claim can be made: the later of the complaint right and the warranty.
    public static func claimUntil(_ t: Thing) -> String { max(complaintUntil(t), Day.date(t.warrantyUntil) == nil ? "" : t.warrantyUntil) }
    public static func canClaim(_ t: Thing, today: String = Day.today) -> Bool {
        let u = claimUntil(t); return !u.isEmpty && today <= u && !t.isGone
    }
    /// Warranty chips: "1 year" … from the day bought (or today when no day).
    public static func warranty(years: Int, from t: Thing, today: String = Day.today) -> String {
        Day.addingYears(Day.date(t.bought) != nil ? t.bought : today, years) ?? ""
    }
}

public extension Day {
    static func addingYears(_ text: String, _ years: Int, calendar: Calendar = .current) -> String? {
        guard let d = date(text, calendar: calendar), let out = calendar.date(byAdding: .year, value: years, to: d) else { return nil }
        return self.text(out, calendar: calendar)
    }
    /// Days from a to b (b − a), nil when either is not a day.
    static func between(_ a: String, _ b: String, calendar: Calendar = .current) -> Int? {
        guard let x = date(a, calendar: calendar), let y = date(b, calendar: calendar) else { return nil }
        return calendar.dateComponents([.day], from: x, to: y).day
    }
    /// "9 Dec 2026".
    static func words(_ text: String) -> String {
        guard let d = date(text) else { return text }
        return d.formatted(.dateTime.day().month(.abbreviated).year())
    }
    /// "9 december 2026" (Swedish, for letters).
    static func swedish(_ text: String) -> String {
        let months = ["januari", "februari", "mars", "april", "maj", "juni", "juli", "augusti", "september", "oktober", "november", "december"]
        let b = text.split(separator: "-").compactMap { Int($0) }
        guard b.count == 3, (1...12).contains(b[1]) else { return text }
        return "\(b[2]) \(months[b[1] - 1]) \(b[0])"
    }
}

// MARK: - Rooms and kinds

public enum StarterRooms {
    /// Swedish-home starter rooms with their colour and symbol (no teal). Offered on the first start, all editable.
    public static let list: [(name: String, colour: String, symbol: String)] = [
        ("Kitchen", "185FA5", "fork.knife"), ("Living room", "993C1D", "sofa"), ("Bedroom", "534AB7", "bed.double"),
        ("Office", "3C3489", "desktopcomputer"), ("Bathroom", "1F62A6", "shower"), ("Hall", "854F0B", "door.left.hand.open"),
        ("Laundry", "72243E", "washer"), ("Storage", "5F5E5A", "archivebox"), ("Garage", "3B6D11", "wrench.and.screwdriver"),
        ("Car", "A32D2D", "car"), ("Garden", "27500A", "leaf"),
    ]
    /// Colours offered for a new room (none of them teal).
    public static let colours = ["185FA5", "993C1D", "534AB7", "3C3489", "1F62A6", "854F0B", "72243E", "5F5E5A", "3B6D11", "A32D2D", "27500A", "B5602A"]
    public static func rooms(now: Date = .stamp) -> [Room] {
        list.enumerated().map { i, r in Room(name: r.name, colour: r.colour, symbol: r.symbol, rank: i, now: now) }
    }
    /// The look of a room made from a name alone (a Packing "storage" place): a starter's look when the name matches.
    public static func look(for name: String, index: Int) -> (colour: String, symbol: String) {
        let n = name.lowercased()
        if let s = list.first(where: { n.contains($0.name.lowercased()) }) { return (s.colour, s.symbol) }
        let words: [(String, String)] = [("kök", "fork.knife"), ("vardag", "sofa"), ("sovrum", "bed.double"), ("kontor", "desktopcomputer"),
                                         ("badrum", "shower"), ("hall", "door.left.hand.open"), ("tvätt", "washer"), ("förråd", "archivebox"),
                                         ("garage", "wrench.and.screwdriver"), ("bil", "car"), ("källare", "archivebox"), ("vind", "archivebox"),
                                         ("closet", "cabinet"), ("wardrobe", "cabinet"), ("basement", "archivebox"), ("attic", "archivebox")]
        let symbol = words.first { n.contains($0.0) }?.1 ?? "square.grid.2x2"
        return (colours[index % colours.count], symbol)
    }
}

public enum Kinds {
    public static let starter = ["Electronics", "Appliances", "Furniture", "Kitchen", "Tools", "Sport", "Clothes", "Books and media",
                                 "Decor", "Garden", "Vehicle", "Jewellery", "Other"]
    public static func symbol(_ kind: String) -> String {
        switch kind {
        case "Electronics": "tv"; case "Appliances": "refrigerator"; case "Furniture": "chair.lounge"; case "Kitchen": "frying.pan"
        case "Tools": "hammer"; case "Sport": "figure.run"; case "Clothes": "tshirt"; case "Books and media": "books.vertical"
        case "Decor": "photo.artframe"; case "Garden": "leaf"; case "Vehicle": "bicycle"; case "Jewellery": "sparkles"
        default: "shippingbox"
        }
    }
    /// Kinds where a serial number belongs (claim-ready asks for it only there).
    public static let withSerial: Set<String> = ["Electronics", "Appliances", "Tools", "Vehicle"]

    /// A kind from what the camera's on-device classifier saw ("computer_keyboard", "sofa" …), best label first.
    public static func guess(_ labels: [String]) -> String? {
        for l in labels.map({ $0.lowercased() }) {
            for (kind, words) in map where words.contains(where: { l.contains($0) }) { return kind }
        }
        return nil
    }

    /// A kind suggested by a thing's name (0.5, "Give kinds"): a word of the name that starts with one of a kind's words.
    /// "Bosch drill" → Tools, "Coffee mugs" → Appliances (coffee) — only a suggestion, he taps the kind himself.
    public static func guess(name: String) -> String? {
        let words = name.lowercased().split { !$0.isLetter }.map(String.init)
        for w in words {
            for (kind, keys) in map where keys.contains(where: { w.hasPrefix($0) }) { return kind }
        }
        return nil
    }

    static let map: [(String, [String])] = [
            ("Electronics", ["computer", "laptop", "television", "tv", "monitor", "phone", "camera", "speaker", "headphone", "keyboard", "tablet", "console", "printer", "router", "electronic"]),
            ("Appliances", ["refrigerator", "fridge", "washing", "washer", "dryer", "dishwasher", "oven", "microwave", "vacuum", "coffee", "espresso", "kettle", "toaster", "blender", "appliance", "fan", "heater"]),
            ("Furniture", ["sofa", "couch", "chair", "table", "desk", "bed", "shelf", "cabinet", "dresser", "wardrobe", "bench", "stool", "furniture"]),
            ("Kitchen", ["pan", "pot", "knife", "cutlery", "plate", "bowl", "cup", "mug", "glass", "kitchen", "utensil"]),
            ("Tools", ["drill", "saw", "hammer", "screwdriver", "wrench", "tool", "ladder"]),
            ("Sport", ["bicycle", "ski", "ball", "racket", "dumbbell", "helmet", "sport", "tent", "backpack"]),
            ("Clothes", ["shirt", "jacket", "coat", "shoe", "boot", "dress", "trousers", "jeans", "clothing", "hat"]),
            ("Books and media", ["book", "magazine", "vinyl", "record"]),
            ("Decor", ["painting", "art", "lamp", "vase", "plant", "rug", "mirror", "candle", "decor"]),
            ("Jewellery", ["watch", "ring", "necklace", "jewelry", "jewellery", "bracelet"]),
        ]
    /// A readable name from a classifier label: "computer_keyboard" → "Computer keyboard".
    public static func nameFrom(label: String) -> String {
        let s = label.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}

// MARK: - Claim-ready

public enum ClaimReady {
    public enum Missing: String, CaseIterable, Sendable {
        case photo, receipt, serial
        public var word: String { switch self { case .photo: "photo"; case .receipt: "receipt"; case .serial: "serial number" } }
    }
    public static func hasReceipt(_ t: Thing) -> Bool { t.papers.contains { $0.kind.isProof } }
    /// What a claim would still need. A serial number is asked for only where one belongs.
    public static func missing(_ t: Thing) -> [Missing] {
        var out: [Missing] = []
        if t.photos.isEmpty { out.append(.photo) }
        if !hasReceipt(t) { out.append(.receipt) }
        if Kinds.withSerial.contains(t.kind) && t.serial.trimmingCharacters(in: .whitespaces).isEmpty { out.append(.serial) }
        return out
    }
    /// Share of owned things with nothing missing, 0…100.
    public static func percent(_ list: [Thing]) -> Int {
        let own = list.filter { !$0.isGone && !$0.isRemoved }
        guard !own.isEmpty else { return 100 }
        return Int((Double(own.filter { missing($0).isEmpty }.count) / Double(own.count) * 100).rounded(.down))
    }
}

// MARK: - Look after (and the reminders at 9:00)

public struct LookAfterItem: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        case care, warranty, complaint, part, lent, check
        public var word: String {
            switch self {
            case .care: "Care"; case .warranty: "Warranty ends"; case .complaint: "Complaint right ends"; case .part: "Spare part"
            case .lent: "Lent out"; case .check: "Quarterly check"
            }
        }
        public var symbol: String {
            switch self {
            case .care: "wrench.and.screwdriver"; case .warranty: "checkmark.shield"; case .complaint: "scalemass"
            case .part: "cart"; case .lent: "person.2"; case .check: "eye"
            }
        }
    }
    public var id: String
    public var kind: Kind
    public var thing: String
    /// The day it is due (the reminder day).
    public var day: String
    public var text: String
}

public enum LookAfter {
    /// Everything due within `days` days (or already overdue), soonest first.
    public static func items(_ d: InventoryData, today: String = Day.today, days: Int = 30) -> [LookAfterItem] {
        let until = Day.adding(today, days: days) ?? today
        var out: [LookAfterItem] = []
        for t in d.owned {
            for c in t.care {
                let due = c.nextDue(createdDay: Day.text(t.meta.createdAt))
                if !due.isEmpty && due <= until {
                    out.append(.init(id: "care-\(t.id)-\(c.id)", kind: .care, thing: t.id, day: due, text: "\(c.what) — \(t.name)"))
                }
            }
            if Day.date(t.warrantyUntil) != nil, t.warrantyUntil >= today, let warn = Day.adding(t.warrantyUntil, days: -30), warn <= until {
                out.append(.init(id: "warranty-\(t.id)", kind: .warranty, thing: t.id, day: max(warn, today),
                                 text: "\(t.name): warranty ends \(Day.words(t.warrantyUntil))"))
            }
            let right = Value.complaintUntil(t)
            if !right.isEmpty, right >= today, right != t.warrantyUntil, let warn = Day.adding(right, days: -30), warn <= until {
                out.append(.init(id: "complaint-\(t.id)", kind: .complaint, thing: t.id, day: max(warn, today),
                                 text: "\(t.name): the 3-year complaint right ends \(Day.words(right))"))
            }
            for p in t.parts where !p.nextDue.isEmpty && p.nextDue <= until {
                out.append(.init(id: "part-\(t.id)-\(p.id)", kind: .part, thing: t.id, day: p.nextDue, text: "\(p.name) for \(t.name)"))
            }
            if let l = t.lent, Day.date(l.on) != nil, let ask = lentAsk(l.on, today: today), ask <= until {
                out.append(.init(id: "lent-\(t.id)", kind: .lent, thing: t.id, day: ask, text: "\(t.name) is with \(l.to) since \(Day.words(l.on))"))
            }
        }
        let open = Quarter.notLookedAt(d, today: today)
        if !open.isEmpty {
            out.append(.init(id: "check-\(Quarter.start(today))", kind: .check, thing: "", day: Quarter.start(today),
                             text: "Quarterly check: \(open.count) things not looked at this quarter"))
        }
        return out.sorted { ($0.day, $0.text) < ($1.day, $1.text) }
    }
    /// Lent out: asked about every 21 days after the day lent.
    static func lentAsk(_ on: String, today: String) -> String? {
        guard let gone = Day.between(on, today) else { return nil }
        let n = max(1, Int((Double(gone) / 21).rounded(.up)))
        return Day.adding(on, days: n * 21)
    }
}

public enum Quarter {
    /// The first day of the quarter that `day` is in.
    public static func start(_ day: String) -> String {
        let b = day.split(separator: "-").compactMap { Int($0) }
        guard b.count == 3 else { return day }
        let m = ((b[1] - 1) / 3) * 3 + 1
        return String(format: "%04d-%02d-01", b[0], m)
    }
    public static func notLookedAt(_ d: InventoryData, today: String) -> [Thing] {
        let s = start(today)
        return d.owned.filter { $0.lookedAt < s }
    }
}

// MARK: - Reading labels and receipts

public enum Reading {
    /// What the camera read as a serial, with the label in front ("S/N:", "Serial No.", "Serienummer") dropped.
    public static func cleanSerial(_ scanned: String) -> String {
        var s = scanned.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        let labels = ["serial number", "serial no.", "serial no", "serial nr.", "serial nr", "serial #", "serial", "seriennummer", "serienummer",
                      "serienr.", "serienr", "ser. nr.", "ser. nr", "ser.no.", "ser.no", "s/n", "s / n", "s.n.", "sn", "no."]
        let lower = s.lowercased()
        for l in labels where lower.hasPrefix(l) {
            let rest = s.dropFirst(l.count)
            if l == "sn" || l == "no.", let c = rest.first, c.isLetter { continue }
            s = String(rest); break
        }
        s = s.trimmingCharacters(in: .whitespaces)
        while let c = s.first, c == ":" || c == "-" || c == "#" || c == "." { s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces) }
        return s
    }
    /// A serial number from the lines on a label: only one that has a label in front of it (or on the line above).
    public static func serial(_ lines: [String]) -> String? {
        labelled(lines, ["serial", "s/n", "s / n", "s.n.", "sn ", "sn:", "sn.", "seriennummer", "serienummer", "serienr", "ser. nr", "ser.no"])
    }
    /// A model from the lines on a label ("Model: WAT28400SN", "Type", "Modell", "Art.nr").
    public static func model(_ lines: [String]) -> String? {
        labelled(lines, ["model no", "model nr", "model:", "model ", "modell", "type:", "typ:", "art.nr", "art. nr", "item no", "e-nr", "mod."])
            .map { m in
                let lower = m.lowercased()
                for l in ["model no.", "model no", "model nr.", "model nr", "model", "modell", "type", "typ", "art.nr.", "art.nr", "art. nr", "item no.", "item no", "e-nr", "mod."] where lower.hasPrefix(l) {
                    return String(m.dropFirst(l.count)).trimmingCharacters(in: CharacterSet(charactersIn: " :.#-"))
                }
                return m
            }
    }
    private static func labelled(_ lines: [String], _ labels: [String]) -> String? {
        func ok(_ s: String) -> Bool { s.count >= 4 && s.contains(where: \.isNumber) }
        for (n, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces), lower = line.lowercased()
            guard let at = labels.compactMap({ l in lower.range(of: l).map { ($0, l) } }).min(by: { $0.0.lowerBound < $1.0.lowerBound }) else { continue }
            if at.1.hasPrefix("sn"), at.0.lowerBound > lower.startIndex, lower[lower.index(before: at.0.lowerBound)].isLetter { continue }
            let s = cleanSerial(String(line[at.0.lowerBound...]))
            if ok(s) { return s }
            if n + 1 < lines.count { let next = cleanSerial(lines[n + 1]); if ok(next) { return next } }
        }
        return nil
    }

    public struct Receipt: Equatable, Sendable {
        public var shop = ""
        public var day = ""
        public var total: Double?
        public var currency = ""
        /// Lines that look like bought things (text and a price), first few.
        public var lines: [String] = []
        public init() {}
    }
    /// Shop, day and total from the lines of a receipt (Swedish and English words). Every field may stay empty.
    public static func receipt(_ lines: [String]) -> Receipt {
        var r = Receipt()
        let clean = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // Shop: the first line with letters that is not a word like "Kvitto".
        let skip = ["kvitto", "receipt", "kassakvitto", "välkommen", "welcome", "tel", "org", "www", "http"]
        r.shop = clean.prefix(5).first { l in
            l.contains(where: \.isLetter) && !skip.contains(where: { l.lowercased().hasPrefix($0) }) && l.filter(\.isNumber).count < 5
        } ?? ""
        r.day = clean.lazy.compactMap(dayIn).first ?? ""
        let totalWords = ["att betala", "totalt", "total", "summa", "belopp", "amount due", "to pay", "kortköp"]
        for l in clean {
            let lower = l.lowercased()
            if totalWords.contains(where: { lower.contains($0) }), !lower.contains("moms"), !lower.contains("vat"), let v = lastNumber(l) {
                r.total = v
                if lower.contains("€") || lower.contains("eur") { r.currency = "EUR" } else if lower.contains("$") || lower.contains("usd") { r.currency = "USD" }
                break
            }
        }
        r.lines = clean.filter { l in l.contains(where: \.isLetter) && lastNumber(l) != nil && !totalWords.contains(where: { l.lowercased().contains($0) }) }
            .prefix(6).map { $0 }
        return r
    }
    /// A day in a line: 2026-12-08, 08.12.2026, 8/12/2026, 08-12-26.
    public static func dayIn(_ line: String) -> String? {
        let patterns = [#"(20\d\d)[-./](\d{1,2})[-./](\d{1,2})"#, #"(\d{1,2})[-./](\d{1,2})[-./](20\d\d)"#, #"(\d{2})[-./](\d{2})[-./](\d{2})\b"#]
        for (i, p) in patterns.enumerated() {
            guard let m = line.range(of: p, options: .regularExpression) else { continue }
            let parts = line[m].split(whereSeparator: { "-./".contains($0) }).compactMap { Int($0) }
            guard parts.count == 3 else { continue }
            let (y, mo, d) = i == 0 ? (parts[0], parts[1], parts[2]) : i == 1 ? (parts[2], parts[1], parts[0]) : (2000 + parts[2], parts[1], parts[0])
            let text = String(format: "%04d-%02d-%02d", y, mo, d)
            if Day.date(text) != nil { return text }
        }
        return nil
    }
    static func lastNumber(_ line: String) -> Double? {
        guard let m = line.range(of: #"-?\d[\d\s]*[.,]?\d*"#, options: [.regularExpression, .backwards]) else { return nil }
        return Money.parse(String(line[m]))
    }
    /// Barcode numbers worth keeping: 8–14 digits (EAN-8, UPC, EAN-13, GTIN-14).
    public static func barcode(_ payload: String) -> String? {
        let d = payload.filter(\.isNumber)
        return (8...14).contains(d.count) && d.count == payload.trimmingCharacters(in: .whitespaces).count ? d : nil
    }
}

// MARK: - Labels

public enum Labels {
    public static let scheme = "amsinventory"
    /// A new four-character code not used by any thing yet (no 0/O, 1/I to keep it readable).
    public static func newCode(_ d: InventoryData, using rnd: () -> Int = { Int.random(in: 0..<1_000_000) }) -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let used = Set(d.things.map(\.labelCode))
        while true {
            var n = rnd(), s = ""
            for _ in 0..<4 { s.append(chars[n % chars.count]); n /= chars.count }
            if !used.contains(s) { return s }
        }
    }
    public static func url(_ code: String) -> String { "\(scheme)://t/\(code)" }
    /// The code from a scanned label (also AMS Packing's own label links: AMSPACKING://T/CODE).
    public static func code(from url: URL) -> String? {
        guard let s = url.scheme?.lowercased(), s == scheme || s == "amspacking" else { return nil }
        guard (url.host ?? "").lowercased() == "t" else { return nil }
        let c = url.lastPathComponent.uppercased()
        return c.isEmpty || c == "/" ? nil : c
    }
}

// MARK: - Look-alikes

public enum LookAlikes {
    static func key(_ t: Thing) -> String {
        (t.name + "|" + t.brand + "|" + t.model).lowercased().filter { $0.isLetter || $0.isNumber || $0 == "|" }
    }
    /// Pairs that look like the same thing entered twice (same name, brand and model, or the same serial).
    public static func pairs(_ d: InventoryData) -> [(Thing, Thing)] {
        let list = d.owned
        var out: [(Thing, Thing)] = []
        for i in list.indices {
            for j in list.indices where j > i {
                let a = list[i], b = list[j]
                if a.notSame.contains(b.id) || b.notSame.contains(a.id) { continue }
                let sa = Reading.cleanSerial(a.serial).lowercased(), sb = Reading.cleanSerial(b.serial).lowercased()
                if (sa.count >= 4 && sa == sb) || (key(a) == key(b) && !a.name.isEmpty) { out.append((a, b)) }
            }
        }
        return out
    }
    /// One thing from two: `keep` gets what it lacks from `from` (photos up to 5, papers, care, parts, count stays),
    /// and `from` is removed with a tombstone.
    public static func merge(keep: String, from: String, in d: inout InventoryData, now: Date = .stamp) {
        guard let ki = d.things.firstIndex(where: { $0.id == keep }), let fi = d.things.firstIndex(where: { $0.id == from }) else { return }
        var k = d.things[ki]; let f = d.things[fi]
        for path in [\Thing.room, \.spot, \.kind, \.brand, \.model, \.serial, \.barcode, \.bought, \.shop, \.currency, \.warrantyUntil,
                     \.manualLink, \.labelCode, \.note] where k[keyPath: path].isEmpty { k[keyPath: path] = f[keyPath: path] }
        if k.price == nil { k.price = f.price }
        if k.valueNow == nil { k.valueNow = f.valueNow }
        k.photos = Array((k.photos + f.photos.filter { !k.photos.contains($0) }).prefix(5))
        k.papers += f.papers.filter { p in !k.papers.contains { $0.file == p.file } }
        k.care += f.care.filter { c in !k.care.contains { $0.what == c.what } }
        k.parts += f.parts.filter { p in !k.parts.contains { $0.name == p.name } }
        if k.lent == nil { k.lent = f.lent }
        k.meta.modifiedAt = now
        d.things[ki] = k
        d.things[fi].meta.deletedAt = now; d.things[fi].meta.modifiedAt = now
        for i in d.buy.indices where d.buy[i].thing == from { d.buy[i].thing = keep; d.buy[i].meta.modifiedAt = now }
    }
}

// MARK: - Letters (Swedish)

public enum Letters {
    /// A ready "reklamation" letter to the shop.
    public static func claim(_ t: Thing, problem: String, today: String = Day.today) -> String {
        let what = t.brandModel
        var l: [String] = ["Reklamation: \(what.isEmpty ? t.name : what)", "", "Hej!", ""]
        var bought = "Jag köpte \(t.name.lowercased())"
        if !what.isEmpty && !what.lowercased().contains(t.name.lowercased()) { bought += " (\(what))" }
        if !t.shop.isEmpty { bought += " hos \(t.shop)" }
        if Day.date(t.bought) != nil { bought += " den \(Day.swedish(t.bought))" }
        if let p = t.price, p > 0 { bought += " för \(Money.words(p, currency: t.currency))" }
        l.append(bought + ".")
        if !t.serial.isEmpty { l.append("Serienummer: \(t.serial).") }
        l.append("")
        let p = problem.trimmingCharacters(in: .whitespacesAndNewlines)
        l.append("Varan har nu följande fel: \(p.isEmpty ? "[beskriv felet]" : p)")
        l.append("")
        let right = Value.complaintUntil(t)
        if !right.isEmpty, today <= right { l.append("Enligt konsumentköplagen har jag rätt att reklamera fel som funnits sedan köpet inom tre år.") }
        if Day.date(t.warrantyUntil) != nil, today <= t.warrantyUntil { l.append("Varan har dessutom garanti till och med \(Day.swedish(t.warrantyUntil)).") }
        l += ["Jag begär därför att ni reparerar varan eller ersätter den med en ny.", "",
              ClaimReady.hasReceipt(t) ? "Kvitto bifogas." : "Köpet kan styrkas på begäran.", "", "Vänliga hälsningar"]
        return l.joined(separator: "\n")
    }

    public struct SellAd: Equatable, Sendable { public var title: String; public var price: Int; public var text: String }
    /// A Blocket ad: title, price (value today rounded to 50 kr, at least 50) and text.
    public static func sellAd(_ t: Thing, today: String = Day.today, rates: Rates = .builtIn) -> SellAd {
        let what = t.brandModel
        let title = what.isEmpty ? t.name : (what.lowercased().contains(t.name.lowercased()) ? what : "\(t.name) \(what)")
        var price = 0
        if let v = Value.todayOne(t, today: today, rates: rates) { price = max(50, Int((v / 50).rounded()) * 50) }
        var l = ["Säljer \(title.prefix(1).lowercased() + title.dropFirst())."]
        var b: [String] = []
        if Day.date(t.bought) != nil { b.append("Köpt \(Day.swedish(t.bought))" + (t.shop.isEmpty ? "" : " hos \(t.shop)")) }
        if let p = t.price, p > 0 { b.append("nypris \(Money.words(p, currency: t.currency))") }
        if !b.isEmpty { l.append(b.joined(separator: ", ") + ".") }
        if Day.date(t.warrantyUntil) != nil, today <= t.warrantyUntil { l.append("Garanti kvar till \(Day.swedish(t.warrantyUntil)).") }
        if ClaimReady.hasReceipt(t) { l.append("Kvitto finns.") }
        l.append("Fungerar som den ska. Hämtas eller skickas mot frakt.")
        return SellAd(title: title, price: price, text: l.joined(separator: "\n"))
    }

    /// A web search for the thing's manual.
    public static func manualSearch(_ t: Thing) -> URL? {
        let q = ([t.brand, t.model].filter { !$0.isEmpty }.joined(separator: " ").ifEmpty(t.name)) + " manual pdf"
        var c = URLComponents(string: "https://www.google.com/search")
        c?.queryItems = [URLQueryItem(name: "q", value: q)]
        return c?.url
    }
    /// A web search for a barcode number.
    public static func barcodeSearch(_ code: String) -> URL? {
        var c = URLComponents(string: "https://www.google.com/search")
        c?.queryItems = [URLQueryItem(name: "q", value: code)]
        return c?.url
    }
}

public extension String {
    func ifEmpty(_ other: String) -> String { trimmingCharacters(in: .whitespaces).isEmpty ? other : self }
}

// MARK: - Insurance list

public enum Insurance {
    public struct Group: Equatable, Sendable {
        public var room: String
        public var things: [Thing]
        public var value: Double
    }
    public struct List: Equatable, Sendable {
        public var groups: [Group]
        public var total: Double
        public var count: Int
        /// Gone this year (lost or stolen ones count at their value on the day they went).
        public var goneThisYear: [Thing]
    }
    public static func list(_ d: InventoryData, today: String = Day.today, rates: Rates = .builtIn) -> List {
        var groups: [Group] = []
        let own = d.owned
        let rooms = d.liveRooms
        for r in rooms {
            let ts = own.filter { $0.room == r.id }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            if !ts.isEmpty { groups.append(Group(room: r.name, things: ts, value: Value.total(ts, today: today, rates: rates).value)) }
        }
        let ids = Set(rooms.map(\.id))
        let loose = own.filter { !ids.contains($0.room) }
        if !loose.isEmpty { groups.append(Group(room: "No room yet", things: loose, value: Value.total(loose, today: today, rates: rates).value)) }
        let year = String(today.prefix(4))
        let gone = d.liveThings.filter { ($0.gone?.on ?? "").hasPrefix(year) }
        return List(groups: groups, total: groups.reduce(0) { $0 + $1.value }, count: groups.reduce(0) { $0 + $1.things.reduce(0) { $0 + $1.count } }, goneThisYear: gone)
    }
}
