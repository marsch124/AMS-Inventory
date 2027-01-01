import XCTest
@testable import InventoryCore

// One small data test per rule (invented values only).
final class InventoryCoreTests: XCTestCase {
    func testValueTodayDropsFifteenPercentAYearNeverUnderTenPercent() {
        var t = Thing(name: "Sofa"); t.price = 10_000; t.bought = "2024-12-09"
        XCTAssertEqual(Value.todayOne(t, today: "2026-12-09")!, 10_000 * pow(0.85, 2), accuracy: 60)
        t.bought = "1990-01-01"
        XCTAssertEqual(Value.todayOne(t, today: "2026-12-09")!, 1_000, accuracy: 0.1)
        t.valueNow = 4_000
        XCTAssertEqual(Value.todayOne(t, today: "2026-12-09"), 4_000)
    }

    func testForeignPriceInKronorAndMoneyWords() {
        var t = Thing(name: "Espresso machine"); t.price = 549; t.currency = "EUR"
        XCTAssertEqual(Value.priceKr(t)!, 549 * 11.5, accuracy: 0.01)
        XCTAssertEqual(Money.kr(12_345.4), "12 345 kr")
        XCTAssertEqual(Money.parse("1 299,50 kr"), 1299.5)
        XCTAssertEqual(Money.parse("1,299.50"), 1299.5)
    }

    func testClaimUntilIsTheLaterOfComplaintRightAndWarranty() {
        var t = Thing(name: "Fridge"); t.bought = "2024-01-10"; t.warrantyUntil = "2029-01-10"
        XCTAssertEqual(Value.complaintUntil(t), "2027-01-10")
        XCTAssertEqual(Value.claimUntil(t), "2029-01-10")
        t.warrantyUntil = ""
        XCTAssertTrue(Value.canClaim(t, today: "2026-12-09"))
        XCTAssertFalse(Value.canClaim(t, today: "2027-01-11"))
    }

    func testClaimReadyAsksForASerialOnlyWhereOneBelongs() {
        var sofa = Thing(name: "Sofa"); sofa.kind = "Furniture"; sofa.photos = ["f_a.jpg"]
        sofa.papers = [Paper(kind: .receipt, file: "f_r.jpg")]
        XCTAssertEqual(ClaimReady.missing(sofa), [])
        var tv = sofa; tv.kind = "Electronics"
        XCTAssertEqual(ClaimReady.missing(tv), [.serial])
        XCTAssertEqual(ClaimReady.missing(Thing(name: "X")), [.photo, .receipt])
    }

    func testLookAfterListsCareWarrantyPartsLentAndTheQuarterlyCheck() {
        var d = InventoryData()
        var t = Thing(name: "Espresso machine"); t.lookedAt = "2026-12-01"
        t.care = [CareTask(what: "Descale", everyDays: 60, last: "2026-10-15")]
        t.warrantyUntil = "2026-12-28"
        t.parts = [SparePart(name: "Filter", months: 2, last: "2026-10-20")]
        t.lent = LentMark(to: "Johan", on: "2026-11-20")
        var old = Thing(name: "Bed"); old.lookedAt = "2026-09-01"
        d.things = [t, old]
        let kinds = Set(LookAfter.items(d, today: "2026-12-09").map(\.kind))
        XCTAssertEqual(kinds, [.care, .warranty, .part, .lent, .check])
    }

    func testReadingSerialModelAndReceipt() {
        XCTAssertEqual(Reading.serial(["Bosch", "S/N: 4512 0877 AB"]), "4512 0877 AB")
        XCTAssertNil(Reading.serial(["SNOW1234"]))
        XCTAssertEqual(Reading.model(["Model: WAT28400SN"]), "WAT28400SN")
        let r = Reading.receipt(["Elbutiken AB", "Kvitto", "2026-11-28 14:02", "Kaffebryggare 1 299,00", "Moms 259,80", "Att betala 1 299,00"])
        XCTAssertEqual(r.shop, "Elbutiken AB"); XCTAssertEqual(r.day, "2026-11-28"); XCTAssertEqual(r.total, 1299)
        XCTAssertEqual(Reading.dayIn("Datum 28.11.2026"), "2026-11-28")
        XCTAssertEqual(Reading.barcode("7310865004703"), "7310865004703")
    }

    func testLabelsAreUniqueAndReadBothSchemes() {
        var d = InventoryData(); var t = Thing(name: "Drill"); t.labelCode = "ABCD"; d.things = [t]
        var n = 0
        let code = Labels.newCode(d) { n += 1; return n == 1 ? 0 : 12345 }
        XCTAssertNotEqual(code, "AAAA" == code ? "" : "ABCD")
        XCTAssertEqual(code.count, 4)
        XCTAssertEqual(Labels.code(from: URL(string: "amsinventory://t/ABCD")!), "ABCD")
        XCTAssertEqual(Labels.code(from: URL(string: "AMSPACKING://T/BAG1")!), "BAG1")
    }

    func testLookAlikesFindAndMerge() {
        var d = InventoryData()
        var a = Thing(name: "Drill"); a.brand = "Kraft"; a.photos = ["f_1.jpg"]
        var b = Thing(name: "drill"); b.brand = "kraft"; b.serial = "KD-1234"; b.photos = ["f_2.jpg"]
        d.things = [a, b]
        XCTAssertEqual(LookAlikes.pairs(d).count, 1)
        LookAlikes.merge(keep: a.id, from: b.id, in: &d)
        XCTAssertEqual(d.liveThings.count, 1)
        XCTAssertEqual(d.liveThings[0].serial, "KD-1234"); XCTAssertEqual(d.liveThings[0].photos.count, 2)
    }

    func testMergeKeepsTheNewestChangeAndTombstones() {
        var a = InventoryData(), b = InventoryData()
        var t = Thing(name: "Lamp", now: Date(timeIntervalSince1970: 100)); a.things = [t]
        t.name = "Floor lamp"; t.meta.modifiedAt = Date(timeIntervalSince1970: 200); b.things = [t]
        XCTAssertEqual(InventoryData.merged(a, b).things.first?.name, "Floor lamp")
        XCTAssertEqual(InventoryData.merged(b, a).things.first?.name, "Floor lamp")
        let bytes = try! JSONEncoder.app.encode(b)
        XCTAssertTrue(DataGuard.bytesHold(bytes, b))
    }

    func testPackingBackupMovesEveryThingWithPhotosPapersAndRoomsAndTwiceAddsNothing() throws {
        let photo = "data:image/jpeg;base64," + Data([1, 2, 3, 4]).base64EncodedString()
        let pdf = "data:application/pdf;base64," + Data("%PDF-1".utf8).base64EncodedString()
        let file: [String: Any] = [
            "app": "ams-packing-list", "version": 2, "exportedAt": "2026-12-01T10:00:00Z",
            "photos": [["id": "ph1", "data": photo, "createdAt": ""], ["id": "pdf1", "data": pdf, "createdAt": ""]],
            "prefs": ["storageLocations": ["Kitchen", "Storage"]],
            "items": [
                ["id": "a1", "name": "Espresso machine", "storage": "Kitchen", "category": "Appliances", "manufacturer": "Lumo", "model": "B2",
                 "serial": "S1", "acquired": "2024-03-14", "price": 549, "currency": "EUR", "warranty": "2026-12-28", "qtyOwned": 1,
                 "photos": ["ph1"], "maintenance": ["notes": "Descale", "intervalDays": 60, "lastDone": "2026-10-01", "link": ""],
                 "extra": ["spot": "Counter", "shop": "Kökshuset", "papers": [["id": "pdf1", "kind": "manual", "at": "2024-03-14", "file": "Manual.pdf"]],
                           "lent": ["to": "Johan", "on": "2026-11-10"], "labelCode": "ab12"]],
                ["id": "a2", "name": "Water the plants", "itemType": "reminder"],
                ["id": "a3", "name": "Old lamp", "storage": "Attic", "extra": ["gone": ["on": "2026-10-05", "how": "sold", "soldFor": 200]]],
            ],
        ]
        let bytes = try JSONSerialization.data(withJSONObject: file)
        let p = try PackingMove.preview(bytes)
        XCTAssertEqual(p.things.count, 2); XCTAssertEqual(p.reminders, 1); XCTAssertEqual(p.files.count, 2); XCTAssertEqual(p.missingFiles, 0)
        var d = InventoryData()
        let r = PackingMove.bringIn(p, into: &d)
        XCTAssertEqual(r.added, 2); XCTAssertEqual(r.roomsMade, 2)
        XCTAssertTrue(PackingMove.proves(p, d))
        let e = d.liveThings.first { $0.name == "Espresso machine" }!
        XCTAssertEqual(d.room(e.room)?.name, "Kitchen"); XCTAssertEqual(e.spot, "Counter"); XCTAssertEqual(e.currency, "EUR")
        XCTAssertEqual(e.papers.first?.kind, .manual); XCTAssertTrue(e.papers.first!.isPDF)
        XCTAssertEqual(e.care.first?.everyDays, 60); XCTAssertEqual(e.lent?.to, "Johan"); XCTAssertEqual(e.labelCode, "AB12")
        XCTAssertEqual(d.liveThings.first { $0.name == "Old lamp" }?.gone?.how, .sold)
        let again = PackingMove.bringIn(p, into: &d)
        XCTAssertEqual(again.added, 0); XCTAssertEqual(again.alreadyHere, 2); XCTAssertEqual(d.liveRooms.count, 2)
    }

    func testOrderJourneyHandoff() {
        let json = #"{"name":"Kettle","shop":"Elbutiken","price":499,"currency":"SEK","boughtOn":"2026-12-01","warrantyUntil":"2028-12-01","serial":"K1","orderNo":"A-77","photo":null,"receipt":"JVBERi0x"}"#
        let h = Handoff.read(Data(json.utf8))!
        let (t, files) = h.thing()
        XCTAssertEqual(t.name, "Kettle"); XCTAssertEqual(t.price, 499); XCTAssertEqual(t.currency, ""); XCTAssertEqual(t.from, "order:A-77")
        XCTAssertEqual(files.count, 1); XCTAssertTrue(t.papers.first!.isPDF)
    }

    func testLettersAndInsuranceList() {
        var t = Thing(name: "Fridge"); t.brand = "Nordfrost"; t.bought = "2025-06-02"; t.shop = "Elbutiken"; t.price = 11_990
        let letter = Letters.claim(t, problem: "Den kyler inte", today: "2026-12-09")
        XCTAssertTrue(letter.contains("konsumentköplagen")); XCTAssertTrue(letter.contains("Elbutiken"))
        XCTAssertEqual(Letters.sellAd(t, today: "2026-12-09").price % 50, 0)
        var d = InventoryData(); let r = Room(name: "Kitchen", colour: "185FA5", symbol: "fork.knife", rank: 0); t.room = r.id
        d.rooms = [r]; d.things = [t]
        XCTAssertEqual(Insurance.list(d, today: "2026-12-09").groups.first?.room, "Kitchen")
        XCTAssertEqual(Guide.parts.filter { $0.lines.contains { $0.text.count > 120 } }.count, 0)
        XCTAssertEqual(ChangeLog.entries.first?.version, "0.6.2")
    }

    func testKindsNewestWinsAndSafeNumbers() {
        var a = InventoryData(); a.kinds = ["A", "B", "C"]; a.kindsChangedAt = "2026-12-01T10:00:00Z"
        var b = InventoryData(); b.kinds = ["A"]; b.kindsChangedAt = "2026-12-02T10:00:00Z"
        XCTAssertEqual(InventoryData.merged(a, b).kinds, ["A"])
        XCTAssertEqual(InventoryData.merged(b, a).kinds, ["A"])
        XCTAssertNil(Int(safe: .nan)); XCTAssertNil(Int(safe: 1e300)); XCTAssertEqual(Int(safe: 3.7), 3)
    }

    func testPackingPlacesSplitIntoRoomAndSpot() {
        XCTAssertTrue(PlaceSplit.split("Hallway closet 1") == ("Hallway", "Closet 1"))
        XCTAssertTrue(PlaceSplit.split("Basement / cellar") == ("Basement", "Cellar"))
        XCTAssertTrue(PlaceSplit.split("Living room - Höga Malmen") == ("Living room", "Höga Malmen"))
        XCTAssertTrue(PlaceSplit.split("Shower shelf") == ("Shower room", "Shelf"))
        XCTAssertTrue(PlaceSplit.split("Kitchen") == ("Kitchen", ""))
        XCTAssertTrue(PlaceSplit.split("Golf bag") == ("Golf bag", ""))
    }

    func testKindGuessFromName() {
        XCTAssertEqual(Kinds.guess(name: "Bosch drill 18V"), "Tools")
        XCTAssertEqual(Kinds.guess(name: "Winter jacket"), "Clothes")
        XCTAssertNil(Kinds.guess(name: "Charger"))   // "ring" inside a word does not count
        XCTAssertNil(Kinds.guess(name: ""))
    }
}
