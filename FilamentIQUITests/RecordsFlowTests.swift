import XCTest

final class RecordsFlowTests: AppFlowTestCase {
    func testStockAndPrintersFromEntryToDashboard() throws {
        launch(reset: true)
        XCTAssertTrue(app.tabBars.buttons["Inventory"].firstMatch.waitForExistence(timeout: 30))
        openTab("Inventory")
        capture("03-inventory-empty")
        tapButton("emptyState.action")

        // A form with missing fields must not save.
        XCTAssertTrue(app.textFields["material.brand"].waitForExistence(timeout: 10))
        app.buttons["editor.save"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Enter the brand."].waitForExistence(timeout: 5))
        capture("04-material-errors")
        fill("material.brand", "Test Brand")
        fill("material.color", "Black")
        fill("stock.price", "22")
        fill("material.lowStock", "800")
        app.buttons["editor.save"].firstMatch.tap()

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Test Brand PLA'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        capture("05-inventory-list")
        row.tap()

        tapButton("purchase.actions")
        app.buttons["Record use"].firstMatch.tap()
        // More than a full spool must be refused.
        fill("use.amount", "1200")
        app.buttons["editor.save"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["That is more than this spool or bottle has left."].waitForExistence(timeout: 5))
        let amount = app.textFields["use.amount"]
        amount.tap()
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "250")
        closeKeyboard()
        app.buttons["editor.save"].firstMatch.tap()

        XCTAssertTrue(text(containing: "750 g of 1 kg").waitForExistence(timeout: 10))
        fill("material.perPrint", "120")
        XCTAssertTrue(text(containing: "About 6 prints").waitForExistence(timeout: 5))
        capture("06-material-detail")

        openTab("More")
        tapButton("more.printers")
        tapButton("emptyState.action")
        fill("printer.name", "Printer A")
        fill("printer.watts", "200")
        fill("printer.hours", "500")
        fill("printer.price", "600")
        fill("printer.lifespan", "3000")
        tapButton("printer.useSuggested")
        XCTAssertEqual(app.textFields["printer.rate"].value as? String, "0.2")
        capture("07-printer-form")
        app.buttons["editor.save"].firstMatch.tap()

        let printer = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Printer A'")).firstMatch
        XCTAssertTrue(printer.waitForExistence(timeout: 10))
        printer.tap()
        tapButton("printer.addMaintenance")
        fill("maintenance.title", "Replace nozzle")
        fill("maintenance.cost", "9.50")
        let toggle = app.switches["maintenance.byHours"].firstMatch
        scroll(to: toggle)
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        fill("maintenance.dueHours", "10")
        app.buttons["editor.save"].firstMatch.tap()
        XCTAssertTrue(text(containing: "Maintenance due soon").waitForExistence(timeout: 10))
        capture("08-printer-detail")

        // Everything must still be there, and add up, after a restart.
        app.terminate()
        launch(reset: false)
        XCTAssertTrue(text(containing: "Test Brand PLA, Black").waitForExistence(timeout: 30))
        XCTAssertTrue(text(containing: "Printer A: Replace nozzle").exists)
        XCTAssertTrue(text(containing: "$16.50").exists)
        XCTAssertTrue(text(containing: "$31.50").exists)
        capture("09-dashboard")
        app.swipeUp()
        capture("10-dashboard-lower")
    }

    /// Finds text whether it stands alone or inside a combined row or button.
    private func text(containing words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }
}
