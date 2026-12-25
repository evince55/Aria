import XCTest

/// Two checks that the setup itself works. If one fails, no other UI test means anything.
final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testPlaysASampleSongFromTheLibrary() {
        let app = AriaApp.launch()
        AriaApp.open("Library", in: app)

        let song = app.staticTexts["Sample One"].firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 10), "The sample songs are not in the library")
        song.tap()

        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 10), "The song did not start")
        screenshot("library-song-playing")
    }

    func testFindsAndStreamsASongFromTheServer() {
        let app = AriaApp.launch()
        AriaApp.open("Search", in: app)

        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "No search field")
        field.tap()
        field.typeText("test\n")

        let song = app.staticTexts["Fake Song 1"].firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 10), "The fake server's songs did not appear")
        song.tap()

        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 15), "The stream did not start")
        screenshot("search-song-playing")
    }
}
