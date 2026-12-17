import XCTest
@testable import Aria___Music_Browser

/// Saved data from builds that stored absolute file paths must keep playing:
/// the path is ignored and the library supplies the current file.
@MainActor
final class TrackIdentityMigrationTests: XCTestCase {
    static let staleContainer = "/var/mobile/Containers/Data/Application/00000000-0000-0000-0000-000000000000"

    private func tempAudioFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mig_\(UUID().uuidString).flac")
        try Data(repeating: 0, count: 100).write(to: url)
        return url
    }

    /// The reported symptom end to end: a session saved by an earlier install
    /// resumes from the library's current file, not the stale saved path.
    func test_restoredSession_fromEarlierInstall_playsTheCatalogFile() throws {
        let current = try tempAudioFile()
        defer { try? FileManager.default.removeItem(at: current) }
        let local = LocalTrack.fixture(fileName: current.lastPathComponent)
        let catalog = StubLibraryCatalog()
        catalog.add(local, at: current)

        let saved: [String: Any] = [
            "schemaVersion": PlayerManager.playbackSchemaVersion,
            // isMissing: true is a stale snapshot from the old build; the file is
            // present now, so it must play.
            "currentTrack": ["id": Track.libraryID(local.id), "title": "T", "artist": "A",
                             "isMissing": true,
                             "localFileURL": "file://\(Self.staleContainer)/Documents/AriaLibrary/old.flac"],
            "queue": [],
            "positionSeconds": 0,
            "durationSeconds": 0,
        ]
        let store = InMemoryKeyValueStore()
        try store.save(JSONSerialization.data(withJSONObject: saved))
        let player = PlayerManager(urlSession: MockURLSession(), playbackStore: store,
                                   sources: PlaybackSources([LibraryPlaybackSource(catalog: catalog)]))

        player.togglePlayPause()

        XCTAssertNil(player.playerError)
        XCTAssertEqual(player.currentStreamURL?.path, current.path)
    }

    func test_retiredTrack_reportsUnplayable_withoutNetwork() {
        let session = MockURLSession()
        let player = PlayerManager(urlSession: session)
        let before = session.recordedRequests.count + session.recordedRequestObjects.count

        player.play(Track(id: "subsonic:abc", title: "Old", artist: "A"))

        XCTAssertEqual(player.playerError, .trackMissing(trackID: "subsonic:abc"))
        XCTAssertEqual(player.playbackState, .ended)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(session.recordedRequests.count + session.recordedRequestObjects.count, before,
                       "a retired track must never hit the server")
    }

    func test_playSlice_skipsRetiredAndMissing_keepsStreams() throws {
        let present = try tempAudioFile()
        defer { try? FileManager.default.removeItem(at: present) }
        let ok = LocalTrack.fixture(title: "OK", fileName: present.lastPathComponent)
        let catalog = StubLibraryCatalog()
        catalog.add(ok, at: present)
        let player = PlayerManager(urlSession: MockURLSession(),
                                   sources: PlaybackSources([LibraryPlaybackSource(catalog: catalog)]))
        let tracks = [
            Track(id: "subsonic:1", title: "Retired", artist: "A"),
            Track(id: Track.libraryID(UUID()), title: "Deleted", artist: "A"),
            Track(id: Track.libraryID(ok.id), title: "OK", artist: "A"),
            Track(id: "dQw4w9WgXcQ", title: "Stream", artist: "A"),
        ]

        player.playSlice(tracks, startIndex: 0)

        XCTAssertEqual(player.currentTrack?.title, "OK")
        XCTAssertEqual(player.queue.map(\.title), ["Stream"])
    }
}
