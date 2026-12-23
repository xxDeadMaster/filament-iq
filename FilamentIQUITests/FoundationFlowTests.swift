import XCTest

@MainActor
final class FoundationFlowTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testSettingsSurviveRestart() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-resetTestStore"]
        app.launch()

        let setUp = app.buttons["emptyState.action"]
        XCTAssertTrue(setUp.waitForExistence(timeout: 30))
        capture(app, "01-dashboard-new-user")
        setUp.tap()

        let name = app.textFields["settings.businessName"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        capture(app, "02-settings-empty")

        // Saving without a name must explain the problem instead of saving.
        app.buttons["settings.save"].tap()
        XCTAssertTrue(app.staticTexts["Enter your business name."].waitForExistence(timeout: 5))
        capture(app, "03-settings-error")

        name.tap()
        name.typeText("Test Prints")
        fill(app, "settings.electricityRate", "0.1534")
        fill(app, "settings.laborRate", "25")
        fill(app, "settings.printerRate", "0.75")
        fill(app, "settings.markup", "30")
        dismissKeyboard(app)
        capture(app, "04-settings-filled")

        let save = app.buttons["settings.save"]
        save.tap()
        let saved = expectation(for: NSPredicate(format: "label == 'Saved'"), evaluatedWith: save)
        wait(for: [saved], timeout: 10)

        app.terminate()
        app.launchArguments = ["-uiTesting"]
        app.launch()

        let businessName = app.staticTexts["dashboard.businessName"]
        XCTAssertTrue(businessName.waitForExistence(timeout: 30))
        XCTAssertEqual(businessName.label, "Test Prints")
        capture(app, "05-dashboard-after-restart")

        app.tabBars.buttons["More"].tap()
        XCTAssertTrue(app.buttons["more.settings"].waitForExistence(timeout: 10))
        capture(app, "06-more")
        app.buttons["more.settings"].tap()
        let rate = app.textFields["settings.electricityRate"]
        XCTAssertTrue(rate.waitForExistence(timeout: 10))
        XCTAssertEqual(rate.value as? String, "0.1534")
    }

    private func fill(_ app: XCUIApplication, _ identifier: String, _ text: String) {
        dismissKeyboard(app)
        let field = app.textFields[identifier]
        for _ in 0..<6 where !field.isHittable { app.swipeUp(velocity: .slow) }
        field.tap()
        field.typeText(text)
    }

    private func dismissKeyboard(_ app: XCUIApplication) {
        let done = app.buttons["Done"]
        if done.exists && done.isHittable { done.tap() }
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
