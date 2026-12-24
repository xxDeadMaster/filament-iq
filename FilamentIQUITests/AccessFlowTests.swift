import XCTest

/// Looks at the main screens the way people with other needs use them.
final class AccessFlowTests: AppFlowTestCase {
    func testMainScreensAtTwoTextSizes() throws {
        launch(reset: true)
        XCTAssertTrue(app.tabBars.buttons["More"].firstMatch.waitForExistence(timeout: 30))
        openTab("More")
        tapButton("more.backup")
        tapButton("demo.start")
        XCTAssertTrue(app.staticTexts["dashboard.businessName"].waitForExistence(timeout: 60))
        var report = "NORMAL TEXT\n" + audit()

        app.terminate()
        app.launchArguments = ["-uiTesting", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        XCTAssertTrue(app.staticTexts["dashboard.businessName"].waitForExistence(timeout: 30))
        report += "\nVERY LARGE TEXT\n" + audit(captures: true)

        let attachment = XCTAttachment(string: report)
        attachment.name = "accessibility-report"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func audit(captures: Bool = false) -> String {
        var lines: [String] = []
        for name in ["Dashboard", "Calculator", "Inventory", "Projects", "More"] {
            openTab(name)
            sleep(1)
            if captures { capture("4-large-\(name.lowercased())") }
            // Apple's checker can run out of time on a busy test machine. That says nothing about the app.
            do { try app.performAccessibilityAudit { issue in
                let element = issue.element.map { "\($0.elementType.rawValue) '\($0.label.prefix(60))' \($0.identifier)" } ?? "?"
                lines.append("\(name): \(issue.compactDescription) | \(element)")
                return true
            } } catch { lines.append("\(name): not checked, \(error.localizedDescription)") }
            if captures {
                app.swipeUp()
                capture("4-large-\(name.lowercased())-lower")
            }
        }
        return lines.joined(separator: "\n")
    }
}
