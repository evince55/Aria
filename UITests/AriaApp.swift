import XCTest

/// Starts Aria the way every UI test needs it: pointed at the fake server the
/// test runner starts on this Mac, never at the real one.
///
/// The app is reset only by the runner, before the whole suite. Tests share one
/// library, so a test must not depend on another test's changes.
enum AriaApp {
    static let server = "http://127.0.0.1:8765"

    static func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-backend_url_override", server]
        app.launch()
        return app
    }

    /// Opens a tab in Aria's own tab bar: Favorites, Playlists, Library, Search or More.
    static func open(_ tab: String, in app: XCUIApplication) {
        let button = app.buttons[tab].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "No \(tab) tab")
        button.tap()
    }
}

extension XCTestCase {
    /// Saves a screenshot in the test results, where the QA agent looks at it.
    func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
