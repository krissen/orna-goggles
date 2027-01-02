// What only a tap can show, in the simulator, as tools/intro_probe.sh runs it: when iOS asks about notifications beside
// the introduction (issue #184), and the two buttons of the War page's hint about names (issue #183). `probeOut` is the
// folder for the pictures.

import XCTest

final class Probe: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Whatever the language of the Mac, since the buttons are found by their words.
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + arguments
        app.launch()
        return app
    }

    private func picture(_ name: String) {
        try! XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(probeOut)/\(name).png"))
    }

    /// A clean installation: the sheet, no question under it, and the question once the sheet is closed.
    private func closes(_ picture: String, _ close: (XCUIApplication) -> Void) {
        let app = launch()
        XCTAssert(app.buttons["Got it"].waitForExistence(timeout: 90), "no introduction")
        XCTAssertFalse(springboard.alerts.firstMatch.waitForExistence(timeout: 8), "asked under the sheet")
        close(app)
        let alert = springboard.alerts.firstMatch
        XCTAssert(alert.waitForExistence(timeout: 20), "never asked")
        XCTAssertFalse(app.buttons["Got it"].exists, "the sheet stayed")
        sleep(1)
        self.picture(picture)
        // The second button allows, in every language.
        alert.buttons.element(boundBy: 1).tap()
        app.terminate()
        app.launch()
        XCTAssert(app.buttons["Start capture"].waitForExistence(timeout: 90))
        XCTAssertFalse(app.buttons["Got it"].waitForExistence(timeout: 8), "the introduction came back")
    }

    func testButton() { closes("notification-question") { $0.buttons["Got it"].tap() } }

    func testDragged() {
        closes("notification-question-dragged") { app in
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        }
    }

    /// The file emptied after an installation that has answered: the sheet again, without the step about the question.
    func testEmptiedFile() {
        let app = launch()
        XCTAssert(app.buttons["Got it"].waitForExistence(timeout: 90), "an empty file showed no introduction")
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Allow notifications'")).firstMatch.waitForExistence(timeout: 3))
        picture("shown-again")
        app.buttons["Got it"].tap()
        XCTAssertFalse(springboard.alerts.firstMatch.waitForExistence(timeout: 8), "asked a second time")
    }

    /// Run after the others: the introduction is seen and the question answered. The wars are the preview's, invented.
    func testNamesHint() {
        let kingdom = ["-part-kingdom", "<true/>"]
        var app = launch(kingdom)
        var hint = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Names can be misread'")).firstMatch
        var cross = app.buttons["Dismiss the hint about names"]
        openWar(app)
        scroll(app, to: cross)
        XCTAssert(hint.isHittable && cross.isHittable, "no hint")
        XCTAssert(cross.frame.width >= 44 && cross.frame.height >= 44, "the cross is \(cross.frame.size)")
        XCTAssertFalse(hint.frame.intersects(cross.frame), "the words and the cross lie over each other")
        XCTAssertNotEqual(hint.label, cross.label)
        picture("names-hint")

        hint.tap()
        XCTAssert(app.buttons["Fetch names"].waitForExistence(timeout: 20), "the words did not open Names")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssert(cross.waitForExistence(timeout: 20), "opening Names took the hint away")

        cross.tap()
        XCTAssert(cross.waitForNonExistence(timeout: 20), "the cross left the hint")
        XCTAssertFalse(app.buttons["Fetch names"].waitForExistence(timeout: 3), "the cross opened Names")
        XCTAssertFalse(hint.exists)

        app.terminate()
        app = launch(kingdom)
        hint = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Names can be misread'")).firstMatch
        cross = app.buttons["Dismiss the hint about names"]
        openWar(app)
        // The hint stands over the lists: with their picker in view it would be there.
        scroll(app, to: app.buttons["Defense"])
        XCTAssert(app.buttons["Defense"].isHittable)
        XCTAssertFalse(hint.exists || cross.exists, "the hint came back")
        picture("names-hint-dismissed")
    }

    private func openWar(_ app: XCUIApplication) {
        let tab = app.tabBars.buttons["Kingdom"]
        XCTAssert(tab.waitForExistence(timeout: 90), "no Kingdom tab")
        tab.tap()
    }

    private func scroll(_ app: XCUIApplication, to element: XCUIElement) {
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
    }
}
