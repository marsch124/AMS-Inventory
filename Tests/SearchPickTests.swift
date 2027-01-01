import XCTest
@testable import AMSInventory

/// 0.6.2: the search in long lists, and what the app hands to it.
final class SearchPickTests: XCTestCase {
    func testSearchPickFindsAndOrders() {
        let names = ["Zürich note", "Alpha", "Beta", "Alpine tent", "Crème", "Øre", "New Alpha"] + (1...60).map { "Thing \($0)" }
        let sample = [PickItem(id: -1, name: "None", pinned: true)] + names.enumerated().map { i, n in PickItem(id: i, name: n, detail: i == 2 ? "garden" : "", section: i < 7 ? "First" : "Many", symbol: "tag") }
        let n = { (t: String) in PickSearch.hits(t, in: sample).map(\.name) }
        XCTAssertEqual(n("alp"), ["Alpha", "Alpine tent", "New Alpha"])
        XCTAssertEqual(n("creme"), ["Crème"]); XCTAssertEqual(n("ore"), ["Øre"]); XCTAssertEqual(n("GARDEN"), ["Beta"])
        XCTAssertEqual(n("tent alp"), ["Alpine tent"]); XCTAssertEqual(n("  ").first, "None"); XCTAssertEqual(n("qqq"), [])
        XCTAssertNil(PickSearch.newName("alpha ", in: sample)); XCTAssertEqual(PickSearch.newName(" Gamma ", in: sample), "Gamma")
    }

    func testKindsKeepNoKindOnTopAndAKindThatLeftTheList() {
        XCTAssertEqual(Picks.kinds(["Tool", "Toy"], chosen: "Tool").map(\.id), ["", "Tool", "Toy"])
        XCTAssertEqual(Picks.kinds(["Tool"], chosen: "Camping").map(\.name), ["No kind", "Tool", "Camping"])
        XCTAssertEqual(Picks.rooms([]).map(\.name), ["No room yet"])
        XCTAssertEqual(Picks.matching(["Kitchen", "Cellar", "Garage"], "ell") { $0 }, ["Cellar"])
        XCTAssertEqual(Picks.matching(["Kitchen", "Cellar"], " ") { $0 }, ["Kitchen", "Cellar"])
    }
}
