import XCTest
@testable import Aria___Music_Browser

@MainActor
final class TrackSourceTests: XCTestCase {
    private func track(_ id: String) -> Track {
        Track(id: id, title: "T", artist: "A", thumbnailURL: nil)
    }

    func test_localUUID_isLibrary() {
        let uuid = UUID()
        XCTAssertEqual(track("local:\(uuid.uuidString)").source, .library(uuid))
    }

    func test_libraryID_roundTrips() {
        let uuid = UUID()
        XCTAssertEqual(Track.libraryID(uuid), "local:\(uuid.uuidString)")
        XCTAssertEqual(track(Track.libraryID(uuid)).source, .library(uuid))
    }

    func test_bareVideoID_isStream() {
        XCTAssertEqual(track("dQw4w9WgXcQ").source, .stream("dQw4w9WgXcQ"))
        XCTAssertTrue(track("dQw4w9WgXcQ").isStreamed)
    }

    func test_subsonicID_isRetired() {
        XCTAssertEqual(track("subsonic:abc123").source, .retired)
        XCTAssertFalse(track("subsonic:abc123").isStreamed)
    }

    func test_localPrefixWithoutUUID_isRetired_notAStream() {
        XCTAssertEqual(track("local:abc").source, .retired)
    }

    func test_libraryTrack_isNotStreamed() {
        XCTAssertFalse(track(Track.libraryID(UUID())).isStreamed)
    }
}
