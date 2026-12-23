import XCTest

final class FoundationFlowTests: AppFlowTestCase {
    func testSettingsSurviveRestart() throws {
        launch(reset: true)
        XCTAssertTrue(app.buttons["emptyState.action"].waitForExistence(timeout: 30))
        capture("01-dashboard-new-user")
        app.buttons["emptyState.action"].tap()

        XCTAssertTrue(app.textFields["settings.businessName"].waitForExistence(timeout: 10))
        // Saving without a name must explain the problem instead of saving.
        app.buttons["settings.save"].tap()
        XCTAssertTrue(app.staticTexts["Enter your business name."].waitForExistence(timeout: 5))

        fill("settings.businessName", "Test Prints")
        fill("settings.electricityRate", "0.1534")
        fill("settings.laborRate", "25")
        fill("settings.printerRate", "0.75")
        fill("settings.markup", "30")
        fill("settings.taxRate", "8.25")
        capture("02-settings")

        let save = app.buttons["settings.save"]
        save.tap()
        let saved = expectation(for: NSPredicate(format: "label == 'Saved'"), evaluatedWith: save)
        wait(for: [saved], timeout: 10)

        app.terminate()
        launch(reset: false)
        let businessName = app.staticTexts["dashboard.businessName"]
        XCTAssertTrue(businessName.waitForExistence(timeout: 30))
        XCTAssertEqual(businessName.label, "Test Prints")

        openTab("More")
        tapButton("more.settings")
        let rate = app.textFields["settings.electricityRate"]
        XCTAssertTrue(rate.waitForExistence(timeout: 10))
        XCTAssertEqual(rate.value as? String, "0.1534")
    }
}
