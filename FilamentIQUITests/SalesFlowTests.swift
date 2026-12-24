import XCTest

final class SalesFlowTests: AppFlowTestCase {
    func testQuoteToPaidProject() throws {
        launch(reset: true)
        XCTAssertTrue(app.tabBars.buttons["Inventory"].firstMatch.waitForExistence(timeout: 30))

        openTab("Inventory")
        tapButton("emptyState.action")
        fill("material.brand", "Test Brand")
        fill("material.color", "Black")
        fill("stock.price", "22")
        app.buttons["editor.save"].firstMatch.tap()
        XCTAssertTrue(text("Test Brand PLA").waitForExistence(timeout: 10))

        openTab("More")
        tapButton("more.quotes")
        tapButton("emptyState.action")
        // Saving an empty quote must explain what is missing.
        XCTAssertTrue(app.textFields["quote.title"].waitForExistence(timeout: 10))
        app.buttons["editor.save"].firstMatch.tap()
        XCTAssertTrue(text("Enter what this item is.").waitForExistence(timeout: 5))
        fill("quote.title", "Bracket order")
        app.buttons["customer.picker"].firstMatch.tap()
        app.buttons["New customer"].firstMatch.tap()
        fill("customer.name", "Dana Reyes")
        app.buttons.matching(identifier: "editor.save").allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(text("Dana Reyes").waitForExistence(timeout: 10))
        fill("quote.line0.title", "Wall bracket")
        fill("quote.line0.price", "25")
        fill("quote.taxRate", "8.25")
        XCTAssertTrue(text("$27.06").waitForExistence(timeout: 5))
        capture("16-quote-editor")
        app.buttons["editor.save"].firstMatch.tap()

        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Bracket order'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        tapButton("quote.markSent")
        XCTAssertTrue(app.buttons["quote.accept"].firstMatch.waitForExistence(timeout: 5))
        capture("17-quote-detail")
        tapButton("quote.pdf")
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 10))
        sleep(2)
        capture("18-quote-pdf")
        app.buttons["Close"].firstMatch.tap()
        tapButton("quote.accept")

        // Accepting opens the new project with a part for the quoted item.
        tapButton("part.addJob")
        XCTAssertEqual(app.textFields["job.name"].value as? String, "Wall bracket")
        fill("job.hours", "10")
        fill("job.cost", "12")
        tapButton("job.addMaterial")
        fill("job.amount0", "250")
        app.buttons["editor.save"].firstMatch.tap()
        tapButton("project.job")
        tapButton("job.record")
        XCTAssertTrue(app.textFields["run.pieces"].waitForExistence(timeout: 10))
        capture("19-record-print")
        app.buttons["editor.save"].firstMatch.tap()
        XCTAssertTrue(text("1 of 1").waitForExistence(timeout: 10))
        XCTAssertTrue(text("$5.50").exists)
        capture("20-job-detail")

        openTab("More")
        tapButton("quote.addPayment")
        XCTAssertEqual(app.textFields["payment.amount"].value as? String, "27.06")
        XCTAssertEqual(app.textFields["payment.tax"].value as? String, "2.06")
        capture("21-payment")
        app.buttons["editor.save"].firstMatch.tap()
        XCTAssertTrue(text("Paid in full").waitForExistence(timeout: 10))
        tapButton("quote.invoice")
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 10))
        sleep(2)
        capture("21a-invoice")
        app.buttons["Close"].firstMatch.tap()

        app.terminate()
        launch(reset: false)
        openTab("Projects")
        let project = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Bracket order'")).firstMatch
        XCTAssertTrue(project.waitForExistence(timeout: 30))
        capture("22-projects")
        project.tap()
        let profit = text("$19.50")
        XCTAssertTrue(profit.waitForExistence(timeout: 10))
        app.swipeUp()
        capture("23-project-detail")
        openTab("Inventory")
        XCTAssertTrue(text("750 g").waitForExistence(timeout: 10))
        openTab("Dashboard")
        app.swipeUp()
        XCTAssertTrue(text("$19.50").waitForExistence(timeout: 10))
        capture("24-dashboard-business")
    }

    private func text(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }
}
