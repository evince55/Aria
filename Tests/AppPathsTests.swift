import XCTest
@testable import Aria___Music_Browser

/// `AppPaths` must return exactly the locations the app used before it existed,
/// so this PR moves no user data.
@MainActor
final class AppPathsTests: XCTestCase {
    private var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    func test_dataDirectory_isDocuments() {
        XCTAssertEqual(AppPaths.dataDirectory, documents)
    }

    func test_libraryDirectory_isDocumentsAriaLibrary() {
        XCTAssertEqual(AppPaths.libraryDirectory,
                       documents.appendingPathComponent("AriaLibrary", isDirectory: true))
    }

    func test_artworkDirectory_isInsideLibrary() {
        XCTAssertEqual(AppPaths.artworkDirectory,
                       documents.appendingPathComponent("AriaLibrary", isDirectory: true)
                           .appendingPathComponent("artwork", isDirectory: true))
    }

    func test_downloadsDirectory_isDocumentsDownloads() {
        XCTAssertEqual(AppPaths.downloadsDirectory,
                       documents.appendingPathComponent("Downloads", isDirectory: true))
    }

    func test_jsonFileStore_defaultsToDataDirectory() {
        let store = JSONFileStore(filename: "paths-test.json")
        XCTAssertEqual(store.url, AppPaths.dataDirectory.appendingPathComponent("paths-test.json"))
    }
}
