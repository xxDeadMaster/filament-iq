import XCTest

/// Shared steps for the interface tests.
@MainActor
class AppFlowTestCase: XCTestCase {
    let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    /// Keeps a picture and the screen's contents when something goes wrong.
    override func tearDown() async throws {
        guard let run = testRun, run.totalFailureCount > 0 else { return }
        capture("99-failure-\(name.filter(\.isLetter))")
        print("SCREEN AT FAILURE, state \(app.state.rawValue)\n\(app.debugDescription)")
    }

    func launch(reset: Bool, extra: [String] = []) {
        app.launchArguments = reset ? ["-uiTesting", "-resetTestStore"] : ["-uiTesting"]
        app.launchArguments += extra
        app.launch()
    }

    func fill(_ identifier: String, _ text: String) {
        let field = app.textFields[identifier].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "\(identifier) is missing")
        scroll(to: field)
        field.tap()
        field.typeText(text)
        closeKeyboard()
    }

    /// Clears a field first. Tapping can put the cursor anywhere in the text that is there.
    func replace(_ identifier: String, _ text: String) {
        let field = app.textFields[identifier].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "\(identifier) is missing")
        scroll(to: field)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        // A slow simulator sometimes loses a key.
        for _ in 0..<3 where field.value as? String != text {
            let old = field.value as? String ?? ""
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
        }
        XCTAssertEqual(field.value as? String, text)
        closeKeyboard()
    }

    func tapButton(_ identifier: String) {
        let button = app.buttons[identifier].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "\(identifier) is missing")
        scroll(to: button)
        button.tap()
    }

    /// Moves in short steps so that small fields are not skipped.
    func scroll(to element: XCUIElement) {
        let window = app.windows.firstMatch.frame
        for _ in 0..<20 {
            let frame = element.frame
            if element.isHittable && frame.minY > window.height * 0.12 && frame.maxY < window.height * 0.78 { return }
            let goesDown = frame.midY > window.height * 0.45
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: goesDown ? 0.65 : 0.35))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: goesDown ? 0.35 : 0.65))
            let before = frame
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            // The end of the page has been reached.
            if element.frame == before && element.isHittable { return }
        }
    }

    func closeKeyboard() {
        let done = app.buttons["Done"].firstMatch
        if done.exists && done.isHittable { done.tap() }
    }

    func openTab(_ name: String) {
        app.tabBars.buttons[name].firstMatch.tap()
    }

    func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
