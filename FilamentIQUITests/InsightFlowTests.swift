import XCTest

final class InsightFlowTests: AppFlowTestCase {
    func testSampleDataAnalyticsAndTools() throws {
        launch(reset: true, extra: ["-testHoursLeft", "30"])
        XCTAssertTrue(app.tabBars.buttons["AI"].firstMatch.waitForExistence(timeout: 30))
        openTab("AI")
        tapButton("inventory.scan")
        XCTAssertTrue(app.textFields["scan.search"].waitForExistence(timeout: 10))
        capture("25-scan")
        // The list inside the app fills in everything from a name.
        fill("scan.search", "bambu pla basic jade white")
        let item = app.buttons["scan.item"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 20), "The filament list did not answer")
        capture("25a-scan-search")
        item.tap()
        XCTAssertTrue(app.buttons["scan.add"].waitForExistence(timeout: 10))
        tapButton("scan.edit")
        XCTAssertTrue(app.textFields["material.brand"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["material.brand"].value as? String, "Bambu Lab", "The form must start with what was found")
        app.buttons["Cancel"].firstMatch.tap()
        let discard = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Discard'")).firstMatch
        if discard.waitForExistence(timeout: 2) { discard.tap() }
        XCTAssertTrue(app.buttons["scan.add"].waitForExistence(timeout: 10))
        fill("scan.price", "19.99")
        capture("25b-scan-product")
        tapButton("scan.add")
        XCTAssertTrue(app.buttons["scan.label"].waitForExistence(timeout: 10))
        capture("25c-scan-added")
        tapButton("scan.label")
        XCTAssertTrue(app.buttons["label.print"].waitForExistence(timeout: 10))
        sleep(2)
        capture("25d-spool-label")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["scan.again"].waitForExistence(timeout: 10))
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(text("Jade White").waitForExistence(timeout: 10))
        capture("25e-ai-tab")

        openTab("More")
        capture("26-more")
        tapButton("more.backup")
        XCTAssertTrue(app.buttons["backup.now"].waitForExistence(timeout: 10))
        capture("27-backup")
        tapButton("demo.start")

        let banner = text("You are looking at sample data")
        XCTAssertTrue(banner.waitForExistence(timeout: 60))
        capture("28-sample-dashboard")

        // The chart follows the chosen period and measure, and reads out one bar when touched.
        app.buttons["Year"].firstMatch.tap()
        let year = Calendar.current.component(.year, from: .now)
        let period = app.staticTexts["analytics.period"]
        XCTAssertTrue(period.waitForExistence(timeout: 10))
        XCTAssertEqual(period.label, "\(year)")
        app.buttons["Earlier"].firstMatch.tap()
        XCTAssertEqual(period.label, "\(year - 1)")
        app.buttons["Later"].firstMatch.tap()
        tapButton("analytics.revenue")
        XCTAssertTrue(app.buttons["analytics.revenue"].isSelected)
        let chart = app.descendants(matching: .any)["dashboard.chart"].firstMatch
        XCTAssertTrue(chart.exists)
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.6)).press(forDuration: 1)
        XCTAssertTrue(app.buttons["dashboard.showTotal"].waitForExistence(timeout: 5), "Touching a bar must show its numbers")
        capture("29-dashboard-year")
        tapButton("dashboard.report")
        XCTAssertTrue(app.descendants(matching: .any)["report.preview"].firstMatch.waitForExistence(timeout: 15))
        sleep(2)
        capture("29a-report")
        app.buttons["Close"].firstMatch.tap()
        app.swipeDown()
        app.buttons["dashboard.showTotal"].firstMatch.tap()
        XCTAssertFalse(app.buttons["dashboard.showTotal"].exists)
        for (index, name) in ["Customers", "Materials", "Printers", "Projects"].enumerated() {
            let segment = app.segmentedControls.buttons[name].firstMatch
            scroll(to: segment)
            segment.tap()
            if index == 0 { capture("30-dashboard-breakdown") }
        }
        let project = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Drone mounts' AND label CONTAINS '$'")).firstMatch
        XCTAssertTrue(project.waitForExistence(timeout: 5))
        capture("30a-dashboard-lower")
        app.swipeUp()
        capture("30b-dashboard-work")
        app.swipeUp()
        capture("30c-dashboard-stock")

        // The look-up works on every iPhone, with or without Apple Intelligence.
        openTab("More")
        XCTAssertTrue(app.buttons["more.quotes"].waitForExistence(timeout: 10))
        capture("31-more-sample")
        openTab("AI")
        capture("31a-ai-sample")
        tapButton("ai.open")
        capture("32-ai-studio")
        app.buttons["Who still owes me money?"].firstMatch.tap()
        let answered = app.buttons["Which quotes are waiting for an answer?"].firstMatch
        XCTAssertTrue(answered.waitForExistence(timeout: 60))
        capture("33-ai-answer")
        openTab("More")

        // The countdown warns in time and restarts after a refresh.
        let card = app.buttons["sideload.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(card.label.contains("1 day 6 hours") || card.label.contains("1 day 5 hours"), card.label)
        app.swipeDown()
        card.tap()
        XCTAssertTrue(app.descendants(matching: .any)["sideload.countdown"].firstMatch.waitForExistence(timeout: 10))
        sleep(1)
        capture("34-sideload")
        tapButton("sideload.refreshed")
        app.buttons["Restart from now"].firstMatch.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(card.label.contains("7 days") || card.label.contains("6 days"), card.label)
        capture("35-more-countdown")

        tapButton("more.settings")
        let credit = app.descendants(matching: .any)["settings.credit"].firstMatch
        XCTAssertTrue(credit.waitForExistence(timeout: 10))
        app.swipeUp()
        sleep(1)
        capture("36-settings-credit")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Leaving sample data shows the user's own, empty records again.
        tapButton("more.backup")
        tapButton("demo.end")
        XCTAssertTrue(app.buttons["dashboard.setup"].waitForExistence(timeout: 30))
        XCTAssertFalse(banner.exists)
        openTab("AI")
        XCTAssertTrue(text("Jade White").waitForExistence(timeout: 10), "The user's own stock must still be there")
    }

    private func text(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }
}
