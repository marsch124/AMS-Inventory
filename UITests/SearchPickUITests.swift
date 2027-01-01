import XCTest

/// 0.6.2: Kind on a thing's page opens with search; a typed kind is picked and shows on the row.
final class SearchPickUITests: XCTestCase {
    func testKindIsFoundByTypingAndPicked() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-uiTesting"]
        app.launch()
        XCTAssertTrue(app.buttons["inventory-all"].waitForExistence(timeout: 10))
        app.buttons["inventory-all"].tap()
        XCTAssertTrue(app.buttons["thing-row-espresso-machine"].waitForExistence(timeout: 5))
        app.buttons["thing-row-espresso-machine"].tap()
        let row = app.buttons["thing-kind"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        let box = app.textFields["thing-kind-search"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        box.typeText("too")
        let picture = XCTAttachment(screenshot: app.screenshot()); picture.name = "kind list typed"; picture.lifetime = .keepAlways; add(picture)
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'thing-kind-row-'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let picked = first.identifier.replacingOccurrences(of: "thing-kind-row-", with: "")
        XCTAssertTrue(picked.lowercased().contains("too"), picked)
        first.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains(picked), row.label)
        let after = XCTAttachment(screenshot: app.screenshot()); after.name = "kind picked"; after.lifetime = .keepAlways; add(after)
    }
}
