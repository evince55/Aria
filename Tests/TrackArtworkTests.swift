import XCTest
@testable import Aria___Music_Browser

@MainActor
final class TrackArtworkTests: XCTestCase {
    func test_libraryTrack_usesLibraryArtwork() {
        let local = LocalTrack.fixture()
        let catalog = StubLibraryCatalog()
        let art = URL(fileURLWithPath: "/current/AriaLibrary/artwork/a.jpg")
        catalog.add(local, at: URL(fileURLWithPath: "/a.flac"), artwork: art)

        XCTAssertEqual(TrackArtwork.url(for: local.asTrack, library: catalog), art)
    }

    func test_streamTrack_usesSavedRemoteArtwork() {
        let remote = URL(string: "https://i.ytimg.com/vi/x/hqdefault.jpg")!
        let track = Track(id: "dQw4w9WgXcQ", title: "S", artist: "A", thumbnailURL: remote)
        XCTAssertEqual(TrackArtwork.url(for: track, library: StubLibraryCatalog()), remote)
    }

    func test_unknownLibraryTrack_andNil_haveNoArtwork() {
        let orphan = Track(id: Track.libraryID(UUID()), title: "G", artist: "A")
        XCTAssertNil(TrackArtwork.url(for: orphan, library: StubLibraryCatalog()))
        XCTAssertNil(TrackArtwork.url(for: nil, library: StubLibraryCatalog()))
    }
}
