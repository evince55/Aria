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

    // MARK: - Decoding files written by earlier builds

    /// A favorites file as a pre-R2 build wrote it: a library track with stale
    /// absolute paths, a streamed track, and a retired Subsonic track.
    static let legacyFavoritesJSON = """
    {"schemaVersion":1,"items":[
     {"id":"local:3F2504E0-4F89-11D3-9A0C-0305E82C3301","title":"Song","artist":"Artist",
      "thumbnailURL":"file://\(staleContainer)/Documents/AriaLibrary/artwork/3F25.jpg",
      "localFileURL":"file://\(staleContainer)/Documents/AriaLibrary/3F25.flac",
      "isMissing":true,"duration":215,"album":"Album"},
     {"id":"dQw4w9WgXcQ","title":"Streamed","artist":"Artist",
      "thumbnailURL":"https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg","isMissing":false},
     {"id":"subsonic:abc123","title":"Old","artist":"Artist",
      "thumbnailURL":"https://music.example/rest/getCoverArt?id=1","isMissing":false}
    ]}
    """

    private func legacyFavorites() throws -> [Track] {
        let store = InMemoryKeyValueStore()
        try store.save(Data(Self.legacyFavoritesJSON.utf8))
        return FavoritesManager(store: store).tracks
    }

    func test_legacyFavorites_decodeEveryTrack_bySource() throws {
        let tracks = try legacyFavorites()
        XCTAssertEqual(tracks.map(\.source), [
            .library(UUID(uuidString: "3F2504E0-4F89-11D3-9A0C-0305E82C3301")!),
            .stream("dQw4w9WgXcQ"),
            .retired,
        ])
        XCTAssertEqual(tracks[0].duration, 215)
        XCTAssertEqual(tracks[0].album, "Album")
    }

    func test_legacyFavorites_dropFileArtwork_keepRemoteArtwork() throws {
        let tracks = try legacyFavorites()
        XCTAssertNil(tracks[0].thumbnailURL, "a file: artwork URL is a stale path")
        XCTAssertEqual(tracks[1].thumbnailURL?.absoluteString, "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg")
    }

    func test_encodedTrack_writesNoPathFields() throws {
        let data = try JSONEncoder().encode(Track(id: Track.libraryID(UUID()), title: "T", artist: "A"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(json["localFileURL"])
        XCTAssertNil(json["isMissing"])
    }

    func test_everyStore_roundTripsLegacyTracksUnchanged() throws {
        let legacy = try legacyFavorites()

        let favStore = InMemoryKeyValueStore()
        let favorites = FavoritesManager(store: favStore)
        legacy.forEach { favorites.add($0) }
        favorites.flushPendingWrites()
        XCTAssertEqual(FavoritesManager(store: favStore).tracks.map(\.id), legacy.map(\.id))

        let listStore = InMemoryKeyValueStore()
        let playlists = PlaylistsManager(store: listStore)
        _ = playlists.create(name: "Mixed", tracks: legacy)
        playlists.flushPendingWrites()
        XCTAssertEqual(PlaylistsManager(store: listStore).playlists.first?.tracks.map(\.id), legacy.map(\.id))

        let played = InMemoryKeyValueStore()
        let recents = RecentlyPlayedManager(playedStore: played, addedStore: InMemoryKeyValueStore(),
                                            statsStore: InMemoryKeyValueStore())
        legacy.reversed().forEach { recents.trackPlayed($0) }
        recents.flushPendingWrites()
        XCTAssertEqual(RecentlyPlayedManager(playedStore: played, addedStore: InMemoryKeyValueStore(),
                                             statsStore: InMemoryKeyValueStore()).recentlyPlayed.map(\.id),
                       legacy.map(\.id))
    }
}
