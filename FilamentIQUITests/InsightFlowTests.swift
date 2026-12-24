import XCTest

final class InsightFlowTests: AppFlowTestCase {
    func testSampleDataAnalyticsAndTools() throws {
        launch(reset: true)
        XCTAssertTrue(app.tabBars.buttons["Inventory"].firstMatch.waitForExistence(timeout: 30))
        openTab("Inventory")
        tapButton("inventory.scan")
        XCTAssertTrue(app.staticTexts["Scan a label"].firstMatch.waitForExistence(timeout: 10))
        capture("25-scanner")
        app.buttons["Cancel"].firstMatch.tap()

        openTab("More")
        capture("26-more")
        tapButton("more.backup")
        XCTAssertTrue(app.buttons["backup.now"].waitForExistence(timeout: 10))
        capture("27-backup")
        tapButton("demo.start")

        let banner = text("You are looking at sample data")
        XCTAssertTrue(banner.waitForExistence(timeout: 60))
        capture("28-sample-dashboard")

        openTab("More")
        tapButton("more.analytics")
        XCTAssertTrue(app.staticTexts["analytics.period"].waitForExistence(timeout: 10))
        app.buttons["Year"].firstMatch.tap()
        XCTAssertTrue(text("Revenue and costs").waitForExistence(timeout: 10))
        capture("29-analytics-year")
        app.swipeUp()
        capture("30-analytics-lower")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        tapButton("more.assistant")
        XCTAssertTrue(text("What the assistant can see").waitForExistence(timeout: 10))
        capture("31-ai-studio")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Leaving sample data shows the user's own, empty records again.
        tapButton("more.backup")
        tapButton("demo.end")
        XCTAssertTrue(app.buttons["emptyState.action"].waitForExistence(timeout: 30))
        XCTAssertFalse(banner.exists)
        openTab("Inventory")
        XCTAssertTrue(text("No materials yet").waitForExistence(timeout: 10))
    }

    private func text(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }
}
