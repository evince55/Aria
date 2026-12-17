import XCTest
@testable import Aria___Music_Browser

@MainActor
final class LibraryPlaybackSourceTests: XCTestCase {
    private var catalog: StubLibraryCatalog!
    private var source: LibraryPlaybackSource!

    override func setUp() {
        super.setUp()
        catalog = StubLibraryCatalog()
        source = LibraryPlaybackSource(catalog: catalog)
    }

    private func track(for local: LocalTrack) -> Track {
        Track(id: Track.libraryID(local.id), title: local.title, artist: "A")
    }

    func test_knownPresentTrack_isAvailable_withCatalogURL() {
        let local = LocalTrack.fixture()
        let url = URL(fileURLWithPath: "/current/AriaLibrary/song.flac")
        catalog.add(local, at: url, artwork: URL(fileURLWithPath: "/current/art.jpg"))

        XCTAssertEqual(source.availability(of: track(for: local)), .available)
        XCTAssertEqual(source.immediateItem(for: track(for: local)),
                       PlayableItem(url: url, knownDuration: 30, refreshable: false))
        XCTAssertEqual(source.artworkURL(for: track(for: local)), URL(fileURLWithPath: "/current/art.jpg"))
    }

    func test_trackFlaggedMissingByTheLibrary_isMissing() {
        let local = LocalTrack.fixture(isMissing: true)
        catalog.add(local, at: URL(fileURLWithPath: "/x.flac"))
        XCTAssertEqual(source.availability(of: track(for: local)), .missing)
    }

    func test_unknownLibraryUUID_isMissing() {
        let orphan = Track(id: Track.libraryID(UUID()), title: "Gone", artist: "A")
        XCTAssertEqual(source.availability(of: orphan), .missing)
        XCTAssertNil(source.immediateItem(for: orphan))
        XCTAssertNil(source.artworkURL(for: orphan))
    }

    func test_streamAndRetiredTracks_areUnsupported() {
        XCTAssertEqual(source.availability(of: Track(id: "dQw4w9WgXcQ", title: "S", artist: "A")), .unsupported)
        XCTAssertEqual(source.availability(of: Track(id: "subsonic:1", title: "S", artist: "A")), .unsupported)
    }

    func test_sources_firstClaimingSourceAnswers() {
        let local = LocalTrack.fixture()
        catalog.add(local, at: URL(fileURLWithPath: "/a.flac"))
        let sources = PlaybackSources([source])

        XCTAssertEqual(sources.availability(of: track(for: local)), .available)
        XCTAssertEqual(sources.availability(of: Track(id: "dQw4w9WgXcQ", title: "S", artist: "A")), .unsupported)
        XCTAssertEqual(sources.immediateItem(for: track(for: local))?.url, URL(fileURLWithPath: "/a.flac"))
        XCTAssertNil(PlaybackSources().immediateItem(for: track(for: local)))
    }

    /// The real catalog: lookups by id follow the library as it changes.
    func test_localLibraryManager_findsTracksByID_andForgetsRemovedOnes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lpst_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = LocalTrack.fixture(title: "A", fileName: "a.mp3")
        let b = LocalTrack.fixture(title: "B", fileName: "b.mp3")
        for t in [a, b] {
            try Data(repeating: 0x42, count: 100).write(to: dir.appendingPathComponent(t.fileName))
        }
        let seed = try JSONEncoder().encode(
            VersionedEnvelope(schemaVersion: LocalLibraryManager.schemaVersion, items: [a, b]))
        let manager = LocalLibraryManager(store: InMemoryKeyValueStore(seed: seed),
                                          libraryDirectory: dir, coverFetcher: NoCoverFetcher())

        XCTAssertEqual(manager.localTrack(withID: a.id)?.title, "A")
        XCTAssertEqual(manager.localTrack(withID: b.id)?.title, "B")
        XCTAssertNil(manager.localTrack(withID: UUID()))

        manager.remove(a)

        XCTAssertNil(manager.localTrack(withID: a.id), "the id index must be rebuilt after a change")
        XCTAssertEqual(manager.localTrack(withID: b.id)?.title, "B")
    }
}
