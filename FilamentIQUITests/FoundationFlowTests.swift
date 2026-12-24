import XCTest

final class FoundationFlowTests: AppFlowTestCase {
    func testSettingsSurviveRestart() throws {
        launch(reset: true)
        XCTAssertTrue(app.buttons["dashboard.setup"].waitForExistence(timeout: 30))
        capture("01-dashboard-new-user")
        app.buttons["dashboard.setup"].tap()

        XCTAssertTrue(app.textFields["settings.businessName"].waitForExistence(timeout: 10))
        // Saving without a name must explain the problem instead of saving.
        app.buttons["settings.save"].tap()
        XCTAssertTrue(app.staticTexts["Enter your business name."].waitForExistence(timeout: 5))

        fill("settings.businessName", "Test Prints")
        capture("02-settings-business")
        save()

        openTab("More")
        capture("02a-more-new-user")
        tapButton("more.settings")
        capture("02b-settings")
        tapButton("settings.page.rates")
        fill("settings.electricityRate", "0.1534")
        fill("settings.laborRate", "25")
        fill("settings.printerRate", "0.75")
        fill("settings.markup", "30")
        capture("02c-settings-rates")
        save()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tapButton("settings.page.quotes")
        fill("settings.taxRate", "8.25")
        save()

        app.terminate()
        launch(reset: false)
        let businessName = app.staticTexts["dashboard.businessName"]
        XCTAssertTrue(businessName.waitForExistence(timeout: 30))
        XCTAssertEqual(businessName.label, "Test Prints")

        openTab("More")
        tapButton("more.settings")
        tapButton("settings.page.rates")
        let rate = app.textFields["settings.electricityRate"]
        XCTAssertTrue(rate.waitForExistence(timeout: 10))
        XCTAssertEqual(rate.value as? String, "0.1534")
    }

    private func save() {
        let button = app.buttons["settings.save"]
        button.tap()
        wait(for: [expectation(for: NSPredicate(format: "label == 'Saved'"), evaluatedWith: button)], timeout: 10)
    }
}
