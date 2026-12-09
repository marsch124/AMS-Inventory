import XCTest
@testable import InventoryCore

// "One home" (0.2): the mapping between a Packing item and an Inventory thing. Invented values only.
final class PackingLinkTests: XCTestCase {
    let rooms = [Room(id: "r1", name: "Hallway", colour: "185FA5", symbol: "door.left.hand.open", rank: 0)]
    func record(_ o: PackingLink.Object) -> PackingLink.ItemRecord { .init(key: "it1", json: o, updatedAt: Date(timeIntervalSince1970: 1_000)) }

    let item: PackingLink.Object = [
        "id": .string("it1"), "name": .string("Head torch"), "itemType": .string("item"), "storage": .string("Hallway closet 1"),
        "manufacturer": .string("Petzl"), "acquired": .string("2024-05-02"), "price": .number(499), "currency": .string("SEK"),
        "container": .string("Daypack"), "stats": .object(["packed": .number(4)]), "pockets": .array([.string("lid")]),
        "papers": .array([.object(["id": .string("ph1"), "kind": .string("receipt"), "at": .string("2024-05-02T10:00:00.000Z")])]),
    ]

    func testUnchangedThingWritesNothingAndChangesTouchOnlyTheirKeys() {
        let r = record(item)
        let t = PackingLink.thing(r, rooms: rooms)
        XCTAssertEqual(t.room, "r1"); XCTAssertEqual(t.spot, "Closet 1"); XCTAssertEqual(t.brand, "Petzl")
        XCTAssertEqual(t.papers.first?.at, "2024-05-02"); XCTAssertEqual(t.currency, "")
        XCTAssertEqual(PackingLink.apply(t, onto: r, rooms: rooms), item)            // nothing changed → the same item
        var c = t; c.serial = "SN-1"; c.kind = "Tools"; c.spot = "Shelf"
        let o = PackingLink.apply(c, onto: r, rooms: rooms)
        XCTAssertEqual(o["serial"], .string("SN-1")); XCTAssertEqual(o["invKind"], .string("Tools"))
        XCTAssertEqual(o["storage"], .string("Hallway")); XCTAssertEqual(o["spot"], .string("Shelf"))
        for k in ["container", "stats", "pockets", "papers", "price", "acquired"] { XCTAssertEqual(o[k], item[k], k) }
        // A new paper keeps Packing's own row for the old one exactly.
        var p = t; p.papers.append(Paper(id: "ph2", kind: .manual, file: "ph2", name: "Manual.pdf", at: "2026-12-09"))
        guard case .array(let rows)? = PackingLink.apply(p, onto: r, rooms: rooms)["papers"] else { return XCTFail() }
        XCTAssertEqual(rows.first, .object(["id": .string("ph1"), "kind": .string("receipt"), "at": .string("2024-05-02T10:00:00.000Z")]))
        XCTAssertEqual(rows.count, 2)
    }

    func testNewThingBecomesAPackableItemAndRemindersAreNotThings() {
        var t = Thing(id: "x1", name: "Drill", room: "r1"); t.count = 2
        let o = PackingLink.newItem(t, rooms: rooms)
        XCTAssertEqual(o["itemType"], .string("item")); XCTAssertEqual(o["storage"], .string("Hallway")); XCTAssertEqual(o["qtyOwned"], .number(2))
        XCTAssertEqual(PackingLink.thing(record(o), rooms: rooms).name, "Drill")
        XCTAssertFalse(PackingLink.isThing(["itemType": .string("reminder")]))
        XCTAssertEqual(PackingLink.missingRooms(for: [["storage": .string("Golf bag")]], in: rooms).map(\.id), ["r_golf-bag"])
        let old = PackingLink.ItemRecord(key: "k", json: ["name": .string("a")], updatedAt: Date(timeIntervalSince1970: 1))
        let new = PackingLink.ItemRecord(key: "k", json: ["name": .string("b")], updatedAt: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(PackingLink.settled([new, old]).map(\.json), [new.json])
    }

    /// His real library, read-only, on this Mac only (never in the repository): set INVENTORY_REAL_ITEMS to a JSON file
    /// {"items":[{"key","json","updatedAt"}]} or a Packing backup. Every thing round-trips unchanged, and a change to one
    /// field changes only that field's keys.
    func testRealLibraryRoundTripsUnchanged() throws {
        guard let path = ProcessInfo.processInfo.environment["INVENTORY_REAL_ITEMS"] else { throw XCTSkip("no real file on this machine") }
        let raw = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        guard case .object(let top) = raw, case .array(let list)? = top["items"] else { return XCTFail("not readable") }
        let records: [PackingLink.ItemRecord] = list.compactMap {
            guard case .object(let e) = $0 else { return nil }
            if case .object(let j)? = e["json"] { return .init(key: PackingLink.s(e, "key"), json: j, updatedAt: Date()) }
            return .init(key: PackingLink.s(e, "id"), json: e, updatedAt: Date())
        }
        let things = records.filter { PackingLink.isThing($0.json) }
        let roomList = PackingLink.missingRooms(for: things.map(\.json), in: [])
        var touched = 0
        for r in things {
            let t = PackingLink.thing(r, rooms: roomList)
            XCTAssertEqual(PackingLink.apply(t, onto: r, rooms: roomList), r.json, r.key)
            var c = t; c.note += " x"
            let o = PackingLink.apply(c, onto: r, rooms: roomList)
            XCTAssertEqual(Set(o.keys.filter { o[$0] != r.json[$0] }), ["note"], r.key)
            XCTAssertFalse(t.name.isEmpty && !PackingLink.s(r.json, "name").isEmpty)
            touched += 1
        }
        print("REAL CHECK: \(records.count) records, \(things.count) things, \(roomList.count) rooms, all unchanged: \(touched)")
    }
}
