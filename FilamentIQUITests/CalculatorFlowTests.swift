import XCTest

final class CalculatorFlowTests: AppFlowTestCase {
    func testPriceSaveReopenAndChange() throws {
        launch(reset: true)
        XCTAssertTrue(app.tabBars.buttons["Calculator"].firstMatch.waitForExistence(timeout: 30))
        openTab("Calculator")
        capture("11-calculator-home")
        tapButton("calculator.new.fdm")

        fill("calc.name", "Wall bracket")
        fill("calc.material0.price", "22")
        fill("calc.material0.amount", "250")
        // The price must react right away, with no calculate button.
        XCTAssertTrue(price("$5.50"))
        fill("calc.printingHours", "10")
        fill("calc.watts", "200")
        fill("calc.electricityRate", "0.15")
        fill("calc.hourlyRate", "0.75")
        fill("calc.laborRate", "25")
        fill("calc.designHours", "0.5")
        fill("calc.packaging", "1.20")
        fill("calc.wasteRate", "10")
        fill("calc.markup", "30")
        XCTAssertTrue(price("$36.83"))
        capture("12-fdm-pricing")
        for _ in 0..<3 { app.swipeUp() }
        XCTAssertTrue(text("23.08%").waitForExistence(timeout: 5))
        XCTAssertTrue(text("$28.33").exists)
        capture("13-fdm-breakdown")
        app.buttons["editor.save"].firstMatch.tap()

        app.terminate()
        launch(reset: false)
        openTab("Calculator")
        let saved = app.buttons["calculator.saved"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 30))
        XCTAssertTrue(saved.label.contains("Wall bracket") && saved.label.contains("$36.83"), saved.label)
        capture("14-calculator-saved")
        saved.tap()
        XCTAssertTrue(price("$36.83"))
        replace("calc.quantity", "10")
        XCTAssertTrue(price("$36.80"))
        replace("calc.quantity", "0")
        XCTAssertTrue(text("Fix the fields marked in red").waitForExistence(timeout: 10))
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Discard changes"].firstMatch.tap()

        tapButton("calculator.new.resin")
        fill("calc.name", "Figure")
        fill("calc.material0.price", "35")
        fill("calc.material0.amount", "80")
        XCTAssertTrue(price("$2.80"))
        capture("15-resin")
        app.buttons["editor.save"].firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Figure'")).firstMatch.waitForExistence(timeout: 10))
    }

    private func price(_ amount: String) -> Bool {
        let label = app.staticTexts["calc.price"].firstMatch
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", amount), object: label)
        return XCTWaiter().wait(for: [matches], timeout: 5) == .completed
    }

    private func text(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }
}
