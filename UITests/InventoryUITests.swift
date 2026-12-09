import XCTest

// Screen tests: they find things by identifier. With TEST_SHOTS set (a folder), they also save pictures of each
// screen for the guide and the check before shipping. Invented sample data only (`-demo`).
final class InventoryUITests: XCTestCase {
    var app: XCUIApplication!
    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-uiTesting"]
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["TEST_SHOTS"] ?? ProcessInfo.processInfo.environment["TEST_RUNNER_TEST_SHOTS"] else { return }
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    /// 0.4: the Inventory front page — totals line, room cards, kinds; the full list one tap away, not on the front.
    func testInventoryFrontPage() {
        app.launch()
        let things = app.descendants(matching: .any)["inventory-total-things"]
        XCTAssertTrue(things.waitForExistence(timeout: 10), "Inventory is not the first tab")
        XCTAssertTrue(app.buttons["inventory-room-0"].waitForExistence(timeout: 5), "no room cards")
        XCTAssertFalse(app.buttons["thing-row-espresso-machine"].exists, "things are listed on the front page")
        shot("inventory")
        app.buttons["inventory-all"].tap()
        XCTAssertTrue(app.buttons["thing-row-espresso-machine"].waitForExistence(timeout: 5), "All things A–Z misses a thing")
        shot("inventory-all")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["inventory-room-0"].tap()
        XCTAssertTrue(app.buttons["room-new-thing"].waitForExistence(timeout: 5), "a room card does not open its room")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["inventory-add"].tap()
        XCTAssertTrue(app.buttons["inventory-add-scan"].waitForExistence(timeout: 5), "+ Add has no Scan")
        shot("inventory-add")
    }

    func testEveryTabAndAThingsPage() {
        app.launch()
        app.tabBars.buttons["Rooms"].tap()
        XCTAssertTrue(app.staticTexts["rooms-total"].waitForExistence(timeout: 10))
        shot("rooms")
        app.buttons["room-tile-0"].tap()
        XCTAssertTrue(app.buttons["room-new-thing"].waitForExistence(timeout: 5))
        shot("room")
        app.buttons["thing-row-espresso-machine"].tap()
        XCTAssertTrue(app.textFields["thing-name"].waitForExistence(timeout: 5))
        shot("thing")
        app.swipeUp(); shot("thing-2")
        app.swipeUp(); shot("thing-3")
        app.buttons["thing-cancel"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.tabBars.buttons["Look after"].tap()
        sleep(1); shot("lookafter")
        app.buttons["lookafter-papers"].tap()
        sleep(1); shot("papers")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Settings"].tap()
        sleep(1); shot("settings")
        for _ in 0..<4 { app.swipeUp() }
        let version = app.descendants(matching: .any)["settings-version"]
        XCTAssertTrue(version.waitForExistence(timeout: 5))
        app.swipeDown(); app.swipeDown(); app.swipeDown(); app.swipeDown()
        app.buttons["settings-guide"].tap(); sleep(1); shot("guide")
    }

    func testScanAndRoomWalk() {
        app.launch()
        XCTAssertTrue(app.buttons["inventory-add"].waitForExistence(timeout: 10))
        sleep(2)
        app.buttons["inventory-add"].tap()
        app.buttons["inventory-add-scan"].tap()
        sleep(2); shot("scan")
        if !app.buttons["scan-cancel"].waitForExistence(timeout: 5) { print("TREE", app.debugDescription) }
        XCTAssertTrue(app.buttons["scan-cancel"].exists)
        shot("scan")
        app.buttons["scan-cancel"].tap()
        app.buttons["inventory-add"].tap()
        app.buttons["inventory-add-walk"].tap()
        XCTAssertTrue(app.buttons["walk-cancel"].waitForExistence(timeout: 5))
        shot("walk")
    }

    /// 0.2 "one home": a change saved on a thing's page goes into the shared (here: in-memory) database and comes back.
    func testSavedThingComesBackFromTheSharedDatabase() {
        app.launch()
        XCTAssertTrue(app.buttons["thing-row-espresso-machine"].waitForExistence(timeout: 10))
        app.buttons["thing-row-espresso-machine"].tap()
        let name = app.textFields["thing-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["thing-packing-line"].waitForExistence(timeout: 5), "no Seen in Packing line")
        name.tap(); name.typeText(" Pro")
        app.buttons["thing-save"].tap()
        XCTAssertTrue(app.buttons["thing-row-espresso-machine-pro"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings-home"].waitForExistence(timeout: 5))
        shot("settings-home")
    }
}
