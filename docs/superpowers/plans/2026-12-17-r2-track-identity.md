# R2 Track Identity Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A saved `Track` records what it is (its id), never where its file was. The player looks
the file up in the library when it plays.

**Architecture:**
- `Track.source` parses the existing id format (`local:<UUID>`, a bare video id, or a retired
  `subsonic:` id), so nothing on disk changes key.
- A `PlaybackSource` protocol, with a `LibraryPlaybackSource` backed by a `LibraryCatalog`
  (`LocalLibraryManager`), hands the player a current file URL and artwork.
- Views find library artwork through `TrackArtwork.url(for:library:)`.
- `Track` loses `localFileURL`, `isMissing`, `isLocal` and the `inCurrentContainer` workaround.

**Tech Stack:** Swift 5, SwiftUI, XCTest, iOS 16.6.

**Spec:** `docs/superpowers/specs/2026-12-17-foundations-refactor-design.md` (section R2).
**Depends on:** R1 merged to `main`.

## Global Constraints

- iOS 16.6, Swift 5, zero third-party dependencies, `ObservableObject` only.
- `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. `Track`/`TrackSource` are value types used from
  `Codable` and non-UI code; anything they need from a nonisolated context must be `nonisolated`.
- The project uses folder-synchronized groups: adding or deleting a `.swift` file is enough, so
  **don't edit `project.pbxproj`**.
- `Track.id` strings stay byte-for-byte the same. Favorites, download records and play stats are
  keyed by them.
- No saved track may be dropped on decode. A source the decoder doesn't recognise becomes
  `.retired`; it never throws.
- Every task ends with the full suite green. A task that changes a test's *assertion* (not just its
  setup) says so in its commit message.
- Never commit the real Tailscale IP.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR bodies end with
  `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- `gh` only works through a login shell: `zsh -lc 'unset GITHUB_TOKEN GH_TOKEN; gh …'`.
- **TEST** means, from the worktree root:

  ```bash
  xcodebuild test -scheme AriaTests -project Aria.xcodeproj \
    -destination 'platform=iOS Simulator,name=Aria Refactor,OS=26.5' \
    CODE_SIGNING_ALLOWED=NO 2>&1 | tail -30
  ```

  Add `-only-testing:AriaTests/<Class>` for one class. The `Aria Refactor` simulator was created
  in R1's Task 0.

---

### Task 0: Workspace and baseline

- [ ] **Step 1: Worktree**

```bash
cd /Users/chait/MusicAppIOS/Aria_Music_Browser
git fetch -q origin
zsh -lc 'unset GITHUB_TOKEN GH_TOKEN; gh pr list --state merged --search "R1: AppPaths" --json number,mergedAt'
git worktree add -b refactor/r2-track-identity .worktrees/r2-track-identity origin/main
cd .worktrees/r2-track-identity
```

Expected: the `gh` call shows R1 merged. If it doesn't, stop; R2 depends on it.

- [ ] **Step 2: Baseline**

Run: TEST
Expected: `** TEST SUCCEEDED **`. Note the executed count.

---

### Task 1: `TrackSource`

**Files:**
- Modify: `Models/Track.swift` (add, remove nothing)
- Create: `Tests/TrackSourceTests.swift`

**Interfaces:**
- Produces:
  - `enum TrackSource: Hashable { case library(UUID); case stream(String); case retired }`
  - `Track.source: TrackSource`
  - `Track.isStreamed: Bool`
  - `static Track.libraryID(_ uuid: UUID) -> String`
  - `static let Track.libraryPrefix = "local:"`

- [ ] **Step 1: Write the failing test**

`Tests/TrackSourceTests.swift`:

```swift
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
```

- [ ] **Step 2: Run it and confirm it fails**

Run: TEST with `-only-testing:AriaTests/TrackSourceTests`
Expected: build failure, `cannot find type 'TrackSource'`.

- [ ] **Step 3: Implement**

In `Models/Track.swift`, add above `struct Track`:

```swift
/// What a saved track *is*, read from `Track.id`. The id's string format is
/// unchanged on disk; this is the only code that parses it.
enum TrackSource: Hashable {
    /// An entry in `LocalLibraryManager` (`"local:<UUID>"`).
    case library(UUID)
    /// A server stream, keyed by its video id.
    case stream(String)
    /// A namespace no build can play any more (Subsonic), or a malformed
    /// library id. Kept in user data, shown as unavailable.
    case retired
}
```

Inside `struct Track`, after the stored properties, add:

```swift
    // MARK: - Identity

    nonisolated static let libraryPrefix = "local:"
    nonisolated private static let retiredPrefixes = ["subsonic:"]

    nonisolated static func libraryID(_ uuid: UUID) -> String {
        libraryPrefix + uuid.uuidString
    }

    var source: TrackSource {
        if id.hasPrefix(Self.libraryPrefix) {
            let rest = String(id.dropFirst(Self.libraryPrefix.count))
            guard let uuid = UUID(uuidString: rest) else { return .retired }
            return .library(uuid)
        }
        if Self.retiredPrefixes.contains(where: { id.hasPrefix($0) }) { return .retired }
        return .stream(id)
    }

    var isStreamed: Bool {
        if case .stream = source { return true }
        return false
    }
```

- [ ] **Step 4: Run the tests**

Run: TEST with `-only-testing:AriaTests/TrackSourceTests`, then the full TEST
Expected: 6 new tests pass; the suite is green at baseline + 6.

- [ ] **Step 5: Commit**

```bash
git add Models/Track.swift Tests/TrackSourceTests.swift
git commit -m "feat: parse a track's source from its id

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Playback sources and the library catalog

**Files:**
- Create: `Services/PlaybackSource.swift`
- Create: `Services/LibraryPlaybackSource.swift`
- Modify: `Managers/LocalLibraryManager.swift` (`tracks` gets an id index, plus
  `localTrack(withID:)`, plus `LibraryCatalog` conformance)
- Create: `Tests/StubLibraryCatalog.swift` (test helper)
- Create: `Tests/LibraryPlaybackSourceTests.swift`

**Interfaces:**
- Consumes: `Track.source`, `Track.libraryID` (Task 1).
- Produces:

```swift
struct PlayableItem: Equatable { let url: URL; let knownDuration: TimeInterval?; let refreshable: Bool }
enum TrackAvailability: Equatable { case available, missing, unsupported }
@MainActor protocol PlaybackSource: AnyObject {
    func availability(of track: Track) -> TrackAvailability
    func artworkURL(for track: Track) -> URL?
    func immediateItem(for track: Track) -> PlayableItem?
}
@MainActor struct PlaybackSources {
    init(_ sources: [PlaybackSource] = [])
    func availability(of track: Track) -> TrackAvailability
    func artworkURL(for track: Track) -> URL?
    func immediateItem(for track: Track) -> PlayableItem?
}
@MainActor protocol LibraryCatalog: AnyObject {
    func localTrack(withID id: UUID) -> LocalTrack?
    func fileURL(for track: LocalTrack) -> URL
    func artworkURL(for track: LocalTrack) -> URL?
}
extension LibraryCatalog { func localTrack(for track: Track) -> LocalTrack? }
@MainActor final class LibraryPlaybackSource: PlaybackSource { init(catalog: LibraryCatalog) }
// Tests only:
@MainActor final class StubLibraryCatalog: LibraryCatalog {
    func add(_ track: LocalTrack, at url: URL, artwork: URL? = nil)
}
```

- [ ] **Step 1: Write the test helper**

`Tests/StubLibraryCatalog.swift`:

```swift
import Foundation
@testable import Aria___Music_Browser

/// A dictionary-backed `LibraryCatalog`, so player tests can place library
/// tracks at arbitrary file URLs without building a real `LocalLibraryManager`.
@MainActor
final class StubLibraryCatalog: LibraryCatalog {
    private var entries: [UUID: (track: LocalTrack, url: URL, artwork: URL?)] = [:]

    func add(_ track: LocalTrack, at url: URL, artwork: URL? = nil) {
        entries[track.id] = (track, url, artwork)
    }

    func localTrack(withID id: UUID) -> LocalTrack? { entries[id]?.track }

    func fileURL(for track: LocalTrack) -> URL {
        entries[track.id]?.url ?? URL(fileURLWithPath: "/nonexistent/\(track.fileName)")
    }

    func artworkURL(for track: LocalTrack) -> URL? { entries[track.id]?.artwork }
}

extension LocalTrack {
    /// Test factory: a present library entry with the given file name.
    static func fixture(title: String = "Song", fileName: String = "song.flac",
                        isMissing: Bool = false, album: String? = nil) -> LocalTrack {
        LocalTrack(id: UUID(), title: title, artist: "Artist", artworkFileName: nil,
                   fileName: fileName, importedAt: Date(timeIntervalSince1970: 0),
                   fileSizeBytes: 100, durationSeconds: 30, album: album, isMissing: isMissing)
    }
}
```

- [ ] **Step 2: Write the failing tests**

`Tests/LibraryPlaybackSourceTests.swift`:

```swift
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
    }

    func test_localLibraryManager_unknownID_isNil() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lpst_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let manager = LocalLibraryManager(store: InMemoryKeyValueStore(), libraryDirectory: dir,
                                          coverFetcher: NoCoverFetcher())
        XCTAssertNil(manager.localTrack(withID: UUID()))
    }
}

/// Never fetches; keeps `LocalLibraryManager` off the network in tests.
struct NoCoverFetcher: CoverFetching {
    func fetchCoverImageData(title: String, artist: String?, durationSeconds: Double?) async -> Data? { nil }
}
```

Before adding `NoCoverFetcher`, run `grep -rn 'CoverFetching' Tests`. If an existing test file
already declares a no-op fetcher, use that one and drop this declaration.

- [ ] **Step 3: Run them and confirm they fail**

Run: TEST with `-only-testing:AriaTests/LibraryPlaybackSourceTests`
Expected: build failure, `cannot find type 'LibraryCatalog'`.

- [ ] **Step 4: Implement the protocol and collection**

`Services/PlaybackSource.swift`:

```swift
import Foundation

/// A file or stream the player can hand to AVPlayer.
struct PlayableItem: Equatable {
    let url: URL
    let knownDuration: TimeInterval?
    /// True when re-resolving can fix a playback failure (streams). Files on
    /// disk can't be refreshed.
    let refreshable: Bool
}

/// `.unsupported` = not this source's kind of track.
/// `.missing` = this source's track, but it can't play now.
enum TrackAvailability: Equatable {
    case available, missing, unsupported
}

/// Turns a `Track` into something playable. One per kind of source; the
/// player asks them through `PlaybackSources`.
@MainActor
protocol PlaybackSource: AnyObject {
    /// Must not do I/O: it runs for every row in a list.
    func availability(of track: Track) -> TrackAvailability
    func artworkURL(for track: Track) -> URL?
    /// A ready item when no waiting is needed (files on disk), else `nil`.
    func immediateItem(for track: Track) -> PlayableItem?
}

/// The ordered list of sources. The first one that doesn't answer
/// `.unsupported` owns the track.
@MainActor
struct PlaybackSources {
    private let sources: [PlaybackSource]

    init(_ sources: [PlaybackSource] = []) {
        self.sources = sources
    }

    func availability(of track: Track) -> TrackAvailability {
        for source in sources {
            let answer = source.availability(of: track)
            if answer != .unsupported { return answer }
        }
        return .unsupported
    }

    func artworkURL(for track: Track) -> URL? {
        owner(of: track)?.artworkURL(for: track)
    }

    func immediateItem(for track: Track) -> PlayableItem? {
        owner(of: track)?.immediateItem(for: track)
    }

    private func owner(of track: Track) -> PlaybackSource? {
        sources.first { $0.availability(of: track) != .unsupported }
    }
}
```

`Services/LibraryPlaybackSource.swift`:

```swift
import Foundation

/// What `LibraryPlaybackSource` needs from the library. `LocalLibraryManager`
/// conforms; tests use `StubLibraryCatalog`.
@MainActor
protocol LibraryCatalog: AnyObject {
    func localTrack(withID id: UUID) -> LocalTrack?
    func fileURL(for track: LocalTrack) -> URL
    func artworkURL(for track: LocalTrack) -> URL?
}

extension LibraryCatalog {
    /// The library entry a saved `Track` refers to, if it's a library track.
    func localTrack(for track: Track) -> LocalTrack? {
        guard case .library(let id) = track.source else { return nil }
        return localTrack(withID: id)
    }
}

/// Plays `.library` tracks from wherever the library keeps their file *now*.
@MainActor
final class LibraryPlaybackSource: PlaybackSource {
    private let catalog: LibraryCatalog

    init(catalog: LibraryCatalog) {
        self.catalog = catalog
    }

    func availability(of track: Track) -> TrackAvailability {
        guard case .library = track.source else { return .unsupported }
        guard let local = catalog.localTrack(for: track), !local.isMissing else { return .missing }
        return .available
    }

    func artworkURL(for track: Track) -> URL? {
        catalog.localTrack(for: track).flatMap { catalog.artworkURL(for: $0) }
    }

    func immediateItem(for track: Track) -> PlayableItem? {
        guard let local = catalog.localTrack(for: track) else { return nil }
        return PlayableItem(url: catalog.fileURL(for: local),
                            knownDuration: local.durationSeconds,
                            refreshable: false)
    }
}
```

- [ ] **Step 5: Make `LocalLibraryManager` a catalog**

In `Managers/LocalLibraryManager.swift`, replace:

```swift
    @Published private(set) var tracks: [LocalTrack] = []
```

with:

```swift
    @Published private(set) var tracks: [LocalTrack] = [] {
        didSet { idIndex = nil }
    }
    /// `id → index in tracks`, rebuilt lazily on the first lookup after a
    /// change, so bulk edits (artwork repair, cover backfill) stay O(n).
    private var idIndex: [UUID: Int]?

    func localTrack(withID id: UUID) -> LocalTrack? {
        if idIndex == nil {
            idIndex = Dictionary(tracks.enumerated().map { ($1.id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        }
        return idIndex?[id].map { tracks[$0] }
    }
```

At the end of the file, add:

```swift
extension LocalLibraryManager: LibraryCatalog {}
```

`fileURL(for:)` and `artworkURL(for:)` already exist with matching signatures.

- [ ] **Step 6: Run the tests**

Run: TEST with `-only-testing:AriaTests/LibraryPlaybackSourceTests`, then the full TEST
Expected: 6 new tests pass; the suite is green.

- [ ] **Step 7: Commit**

```bash
git add Services/PlaybackSource.swift Services/LibraryPlaybackSource.swift \
  Managers/LocalLibraryManager.swift Tests/StubLibraryCatalog.swift Tests/LibraryPlaybackSourceTests.swift
git commit -m "feat: add playback sources and a library-backed source

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: The player plays library tracks through the sources

**Files:**
- Modify: `Managers/PlayerManager.swift` (designated init; `startPlayback`; `play(localTrack:fileURL:)`;
  `playLocal`; `playSlice`; `prefetchNext`; `restorePlaybackState`; new `availability(of:)`,
  `artworkURL(for:)`, `markUnplayable(_:)`)
- Modify: `App/AriaApp.swift` (pass the library source)
- Modify: `Tests/PlayerManagerTests.swift`, `Tests/PlayerManagerMissingTrackTests.swift`
- Create: `Tests/TrackIdentityMigrationTests.swift`
- Modify: `Tests/TrackContainerPathTests.swift` (delete one test)

**Interfaces:**
- Consumes: `PlaybackSources`, `LibraryPlaybackSource`, `LibraryCatalog`,
  `StubLibraryCatalog`, `LocalTrack.fixture` (Task 2).
- Produces:
  - `PlayerManager.init(urlSession:eq:playbackStore:sources:)`, where `sources` defaults to
    `PlaybackSources()`
  - `PlayerManager.availability(of: Track) -> TrackAvailability`
  - `PlayerManager.artworkURL(for: Track) -> URL?`
  - `PlayerManager.play(localTrack: LocalTrack)`, replacing `play(localTrack:fileURL:)`

- [ ] **Step 1: Write the failing tests**

`Tests/TrackIdentityMigrationTests.swift` (Task 5 adds more to this file):

```swift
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
        let before = session.recordedRequests.count

        player.play(Track(id: "subsonic:abc", title: "Old", artist: "A"))

        XCTAssertEqual(player.playerError, .trackMissing(trackID: "subsonic:abc"))
        XCTAssertEqual(player.playbackState, .ended)
        XCTAssertEqual(session.recordedRequests.count, before, "a retired track must never hit the server")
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
```

- [ ] **Step 2: Run them and confirm they fail**

Run: TEST with `-only-testing:AriaTests/TrackIdentityMigrationTests`
Expected: build failure, `extra argument 'sources' in call`.

- [ ] **Step 3: Add `sources` to the player**

In `Managers/PlayerManager.swift`:

- Next to `let eq: EQController`, add `private let sources: PlaybackSources`.
- Change the designated initializer's signature and its first lines from:

```swift
    init(
        urlSession: URLSessionProtocol,
        eq: EQController = EQController(),
        playbackStore: KeyValueStore = InMemoryKeyValueStore()
    ) {
        self.urlSession = urlSession
```

to:

```swift
    init(
        urlSession: URLSessionProtocol,
        eq: EQController = EQController(),
        playbackStore: KeyValueStore = InMemoryKeyValueStore(),
        sources: PlaybackSources = PlaybackSources()
    ) {
        self.sources = sources
        self.urlSession = urlSession
```

`sources` is assigned before `super.init()`, so `restorePlaybackState()` (called from
`commonInit()`) can use it.

- [ ] **Step 4: Route playback by source**

Replace `startPlayback(_:)` with:

```swift
    private func startPlayback(_ track: Track) {
        switch track.source {
        case .library:
            guard availability(of: track) == .available,
                  let item = sources.immediateItem(for: track) else {
                markUnplayable(track)
                return
            }
            playLocal(track: track, fileURL: item.url)
        case .stream:
            if let downloaded = downloads?.localURL(for: track.id) {
                // Prefer an offline download — plays from disk, no network,
                // EQ tap still applies.
                playLocal(track: track, fileURL: downloaded)
            } else {
                playStreamed(track: track)
            }
        case .retired:
            markUnplayable(track)
        }
    }

    /// Whether `track` can play now. Streams are assumed playable (the server
    /// decides); library tracks ask the sources; retired ids never play.
    func availability(of track: Track) -> TrackAvailability {
        switch track.source {
        case .library: return sources.availability(of: track)
        case .stream: return .available
        case .retired: return .unsupported
        }
    }

    /// Artwork for `track`: the library's current file for library tracks,
    /// the saved remote URL otherwise.
    func artworkURL(for track: Track) -> URL? {
        if case .library = track.source { return sources.artworkURL(for: track) }
        return track.thumbnailURL
    }

    /// Shows `track` as current but not playing, with the missing-file banner.
    private func markUnplayable(_ track: Track) {
        currentTrack = track
        currentArtworkURL = artworkURL(for: track)
        isPlaying = false
        playbackState = .ended
        playerError = .trackMissing(trackID: track.id)
        nowPlaying.updateNowPlaying()
    }
```

Replace `play(localTrack:fileURL:)` and its doc comment with:

```swift
    /// Starts playback of a library entry. The file is looked up when it plays.
    func play(localTrack: LocalTrack) {
        play(localTrack.asTrack)
    }
```

`LocalTrack.asTrack` doesn't exist until Task 4. For now, define it at the bottom of
`Models/LocalTrack.swift` next to `asPlayerTrack`:

```swift
    /// The saved form of this library entry: identity and display fields
    /// only. Playback and artwork are looked up from the library.
    var asTrack: Track {
        Track(id: Track.libraryID(id), title: title, artist: artist ?? "This Device",
              thumbnailURL: nil, duration: durationSeconds, album: album)
    }
```

- [ ] **Step 5: Use the sources inside `playLocal`, `playSlice`, `prefetchNext` and restore**

In `playLocal(track:fileURL:)`, replace the `guard FileManager.default.fileExists…` block with:

```swift
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            markUnplayable(track)
            return
        }
```

In the same function, replace:

```swift
        currentArtworkURL = track.thumbnailURL
```

with `currentArtworkURL = artworkURL(for: track)`, and replace:

```swift
        if let artworkURL = track.thumbnailURL {
            nowPlaying.loadArtwork(from: artworkURL)
        }
```

with:

```swift
        if let artwork = currentArtworkURL {
            nowPlaying.loadArtwork(from: artwork)
        }
```

In `playSlice`, replace:

```swift
        let missing = tracks.filter { $0.isLocal && $0.isMissing }
        let playable = tracks.filter { track in
            guard track.isLocal else { return true }
            return !track.isMissing
        }
        if !missing.isEmpty {
            log.notice("playSlice skipped \(missing.count) missing track(s)")
        }
```

with:

```swift
        let playable = tracks.filter { availability(of: $0) == .available }
        let skipped = tracks.count - playable.count
        if skipped > 0 {
            log.notice("playSlice skipped \(skipped) unplayable track(s)")
        }
```

Update its doc comment's last paragraph to "Tracks that can't play now (a missing library file,
a retired id) are filtered out before queuing, so a single bad entry doesn't stop the rest."

In `prefetchNext`, replace:

```swift
            .filter { $0.localFileURL == nil && downloads?.localURL(for: $0.id) == nil && !$0.id.isEmpty }
```

with:

```swift
            .filter { $0.isStreamed && downloads?.localURL(for: $0.id) == nil }
```

In `restorePlaybackState`, replace `currentArtworkURL = track.thumbnailURL` with
`currentArtworkURL = artworkURL(for: track)`.

- [ ] **Step 6: Wire the library into the app's player**

In `App/AriaApp.swift`, change the `PlayerManager(` construction to:

```swift
        _playerManager = StateObject(wrappedValue: PlayerManager(
            urlSession: Self.makeProductionSession(),
            eq: eq,
            playbackStore: JSONFileStore(filename: "playback_state.json"),
            sources: PlaybackSources([LibraryPlaybackSource(catalog: libraryManager)])
        ))
```

- [ ] **Step 7: Move the existing player tests onto the catalog (setup only)**

In `Tests/PlayerManagerTests.swift` and `Tests/PlayerManagerMissingTrackTests.swift`:

1. Add `private var catalog: StubLibraryCatalog!` next to `player`.
2. In `setUp()`, replace `player = PlayerManager(urlSession: mockSession)` with:

```swift
        catalog = StubLibraryCatalog()
        player = PlayerManager(urlSession: mockSession,
                               sources: PlaybackSources([LibraryPlaybackSource(catalog: catalog)]))
```

   and add `catalog = nil` to `tearDown()`.
3. Every `player.play(localTrack: local, fileURL: url)` becomes:

```swift
        catalog.add(local, at: url)
        player.play(localTrack: local)
```

   This touches `test_playLocalTrack_setsCurrentTrack`, `test_playLocalTrackWithEQ_skipsBackend`,
   `test_enableEQDuringLocalPlayback_doesNotHitBackend` and
   `test_playLocalTrack_missingFile_setsPlayerError`.
4. `test_play_trackWithLocalFileURL_routesToLocalPath`: rename it to
   `test_play_libraryTrack_routesToLocalPath`. Build the track from a `LocalTrack.fixture`,
   register it, and play the saved form:

```swift
        let local = LocalTrack.fixture(title: "From Playlist", fileName: url.lastPathComponent)
        catalog.add(local, at: url)
        let track = local.asTrack
```

   Delete the old `Track(… localFileURL: url)` construction. Keep the assertions.
5. In `PlayerManagerMissingTrackTests`, for every `LocalTrack` the tests build, call
   `catalog.add(<local>, at: <its url>)` before `playSlice`. Use the missing URL for missing
   tracks. Leave the `asPlayerTrack(fileURL:)` calls; Task 4 replaces them.

No assertion changes in this step.

- [ ] **Step 8: Remove the container test that moved**

Delete `test_restoredSession_fromEarlierInstall_findsTheFile` from
`Tests/TrackContainerPathTests.swift`. Its replacement is in `TrackIdentityMigrationTests`.

- [ ] **Step 9: Run the tests**

Run: TEST
Expected: `** TEST SUCCEEDED **`. Count = previous + 3 new − 1 moved.

- [ ] **Step 10: Commit**

```bash
git add -A Managers/PlayerManager.swift App/AriaApp.swift Models/LocalTrack.swift Tests
git commit -m "feat: play library tracks from the library's current file

The player now asks PlaybackSources for library tracks instead of trusting
a saved file path, skips retired (Subsonic) ids without a network call, and
resolves artwork through the library. Tests switch their setup to a stub
catalog; no assertions change.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Callers use `LocalTrack.asTrack`

**Files:**
- Modify: `Models/LocalTrack.swift` (delete `asPlayerTrack`)
- Modify: `Views/Library/LibraryView.swift` (`enqueueLocal`, `playableStartIndex`, `playTrack`,
  `playAll`, `importM3U`)
- Modify: `Managers/LibrarySearchManager.swift:274`
- Modify: `Services/SmartPlaylistEngine.swift` (`candidates`)
- Modify: `Views/Playlists/SmartPlaylistDetailView.swift` (`:158`, `:177`),
  `Views/Playlists/SmartPlaylistEditorView.swift:178`
- Modify: `Services/M3UPlaylist.swift` (`resolve`)
- Modify: `Views/Playlists/PlaylistDetailView.swift` (`exportM3U`)
- Modify: `Services/LibrarySyncService.swift:299-320`
- Modify: `Views/Shared/DownloadButton.swift:13`, `Managers/DownloadManager.swift:102`
- Modify tests: `Tests/PlayerManagerTests.swift`, `Tests/PlayerManagerMissingTrackTests.swift`,
  `Tests/SmartPlaylistEngineTests.swift`, `Tests/M3UPlaylistTests.swift`,
  `Tests/YouTubeThumbnailRewriterTests.swift`, `Tests/DownloadManagerTests.swift`

**Interfaces:**
- Consumes: `LocalTrack.asTrack`, `Track.libraryID`, `Track.isStreamed`, `LibraryCatalog.localTrack(for:)`.
- Produces:
  - `LibraryView.playableStartIndex(in: [LocalTrack], tappedTrack: LocalTrack) -> (playable: [Track], startIndex: Int)?`
  - `SmartPlaylistEngine.candidates(localTracks:downloads:favorites:)`
  - `M3UPlaylist.resolve(entries:libraryTracks:)`

- [ ] **Step 1: Update the tests first (they fail to compile until Step 3)**

- `Tests/PlayerManagerTests.swift`: replace `test_localTrack_asPlayerTrack_setsLocalFileURL` with:

```swift
    func test_localTrack_asTrack_isALibraryReferenceWithNoPath() {
        let local = LocalTrack.fixture(title: "T", fileName: "foo.mp3")
        let track = local.asTrack
        XCTAssertEqual(track.id, "local:\(local.id.uuidString)")
        XCTAssertEqual(track.source, .library(local.id))
        XCTAssertEqual(track.title, "T")
        XCTAssertEqual(track.artist, "Artist")
        XCTAssertNil(track.thumbnailURL)
    }
```

  In `test_localTrack_asPlayerTrack_usesDefaultArtistWhenMissing`, rename it to
  `test_localTrack_asTrack_usesDefaultArtistWhenMissing`, delete the `url` constant, and use
  `local.asTrack`.
- `Tests/PlayerManagerMissingTrackTests.swift`: replace each
  `<local>.asPlayerTrack(fileURL: <url>)` with `<local>.asTrack`. Delete the `urlsClosure`
  constant, and call `LibraryView.playableStartIndex(in: library, tappedTrack: p2)`. In the
  `.map { local in local.asPlayerTrack(fileURL: urls[local.id]!) }` closure, use
  `.map(\.asTrack)`.
- `Tests/YouTubeThumbnailRewriterTests.swift`: rename `test_asPlayerTrackCarriesDurationAndAlbum`
  to `test_asTrackCarriesDurationAndAlbum` and use `local.asTrack`.
- `Tests/SmartPlaylistEngineTests.swift`:
  - In the `track(_:…)` helper, delete the `localFile` parameter and the `localFileURL:` argument.
  - In the candidates test, delete the `fileURL:` argument.
  - Replace `XCTAssertNotNil(local.track.localFileURL)` with
    `XCTAssertEqual(local.track.source, .library(ok.id))`. `ok` is the test's present `LocalTrack`;
    use whatever name the test gives it.
  - Add a test that a favorited library track gets its file name from the library:

```swift
    func test_candidates_favoriteLibraryTrack_getsFileNameFromLibrary() {
        let lib = LocalTrack.fixture(fileName: "hires.flac")
        let cands = SmartPlaylistEngine.candidates(localTracks: [lib], downloads: [],
                                                   favorites: [lib.asTrack])
        let fav = cands.first { $0.source == .favorite }
        XCTAssertEqual(fav?.fileName, "hires.flac")
    }
```

- `Tests/M3UPlaylistTests.swift`:
  - Delete every `fileURL: url` argument to `resolve`.
  - Replace `XCTAssertNotNil(tracks[0].localFileURL)` with
    `XCTAssertEqual(tracks[0].source, .library(track.id))`.
  - In the round-trip test, use `lib.map(\.asTrack)` and match on
    `Track.libraryID($0.id) == t.id`.
  - Delete the `url` helper if nothing else uses it.
- `Tests/DownloadManagerTests.swift:87-88`: replace the
  `Track(id: "local:x", …, localFileURL: …)` argument with `LocalTrack.fixture().asTrack`.

- [ ] **Step 2: Run them and confirm they fail**

Run: TEST
Expected: build failure, with errors at the `candidates(`, `resolve(` and `playableStartIndex(`
call sites.

- [ ] **Step 3: Update production callers**

`Models/LocalTrack.swift`: delete `asPlayerTrack(fileURL:artworkURL:)` and its doc comment.

`Views/Library/LibraryView.swift`:
- In `enqueueLocal`, replace
  `let asTrack = track.asPlayerTrack(fileURL: libraryManager.fileURL(for: track))` with
  `let asTrack = track.asTrack`, and change its doc comment's last sentence to
  "Queues the library reference; the player looks the file up."
- In `playTrack`, call `Self.playableStartIndex(in: library, tappedTrack: track)`.
- Replace `playableStartIndex` with:

```swift
    static func playableStartIndex(
        in library: [LocalTrack],
        tappedTrack: LocalTrack
    ) -> (playable: [Track], startIndex: Int)? {
        let playable = library.filter { !$0.isMissing }.map(\.asTrack)
        guard let idx = playable.firstIndex(where: { $0.id == Track.libraryID(tappedTrack.id) }) else {
            return nil
        }
        return (playable, idx)
    }
```

- In `playAll`, use `let asTracks = vm.tracks.map(\.asTrack)`.
- In `importM3U`, delete the `fileURL: { libraryManager.fileURL(for: $0) }` argument.

`Managers/LibrarySearchManager.swift:274`: use `let track = local.asTrack`.

`Services/SmartPlaylistEngine.swift`, replace `candidates` and its doc comment with:

```swift
    /// Flattens the three library surfaces into candidates. A favorited
    /// library track takes its file name (for the quality badge and rules)
    /// from the library entry it refers to.
    static func candidates(
        localTracks: [LocalTrack],
        downloads: [DownloadRecord],
        favorites: [Track]
    ) -> [SmartCandidate] {
        let localByTrackID = Dictionary(localTracks.map { (Track.libraryID($0.id), $0) },
                                        uniquingKeysWith: { first, _ in first })
        var out: [SmartCandidate] = []
        for lt in localTracks where !lt.isMissing {
            out.append(SmartCandidate(
                track: lt.asTrack,
                source: .localFile,
                addedAt: lt.importedAt,
                fileName: lt.fileName,
                durationSeconds: lt.durationSeconds,
                album: lt.album
            ))
        }
        for rec in downloads {
            out.append(SmartCandidate(
                track: rec.asTrack,
                source: .download,
                addedAt: rec.downloadedAt,
                fileName: rec.fileName,
                durationSeconds: rec.durationSeconds,
                album: nil
            ))
        }
        for fav in favorites {
            out.append(SmartCandidate(
                track: fav,
                source: .favorite,
                addedAt: nil,
                fileName: localByTrackID[fav.id]?.fileName,
                durationSeconds: fav.duration,
                album: fav.album
            ))
        }
        return out
    }
```

`Views/Playlists/SmartPlaylistDetailView.swift`:
- At `:177`, and `Views/Playlists/SmartPlaylistEditorView.swift:178`, delete the
  `fileURL: { localLibraryManager.fileURL(for: $0) },` line.
- At `:158`, replace `if let fileName = track.localFileURL?.lastPathComponent {` with
  `if let fileName = localLibraryManager.localTrack(for: track)?.fileName {`.

`Services/M3UPlaylist.swift`: in `resolve`, delete the `fileURL: (LocalTrack) -> URL` parameter,
and replace `tracks.append(local.asPlayerTrack(fileURL: fileURL(local)))` with
`tracks.append(local.asTrack)`.

`Views/Playlists/PlaylistDetailView.swift` `exportM3U`: replace
`("local:\($0.id.uuidString)", $0.fileName)` with `(Track.libraryID($0.id), $0.fileName)`.

`Services/LibrarySyncService.swift`:
- Replace `id: "local:\(local.id.uuidString)",` with `id: Track.libraryID(local.id),`.
- Replace each of the three `where !track.isMissing` filters on `favorites`,
  `playlist.tracks` and `recentlyPlayed` with `where track.source != .retired`.

`Views/Shared/DownloadButton.swift:13`: `if track.isLocal {` becomes `if !track.isStreamed {`.

`Managers/DownloadManager.swift:102`: `guard !track.isLocal,` becomes `guard track.isStreamed,`.

- [ ] **Step 4: Confirm nothing else builds tracks from paths**

Run: `grep -rn 'asPlayerTrack\|"local:\\\\(' --include='*.swift' . | grep -v Tests/TrackSourceTests.swift`
Expected: nothing in production code. Tests may still contain literal `"local:` ids.

- [ ] **Step 5: Run the tests**

Run: TEST
Expected: `** TEST SUCCEEDED **`. Count = previous + 1 (the new smart-playlist test).

- [ ] **Step 6: Commit**

```bash
git add -A Models Views Managers Services Tests
git commit -m "refactor: save library tracks as references, not file paths

LocalTrack.asTrack replaces asPlayerTrack(fileURL:). Smart playlists take a
favorite's file name from the library entry; M3U import no longer needs a
path resolver. Assertion changes: tests that checked localFileURL now check
Track.source.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: `Track` stops storing paths

**Files:**
- Modify: `Models/Track.swift`
- Delete: `Tests/TrackContainerPathTests.swift`
- Modify: `Tests/TrackIdentityMigrationTests.swift` (add the decode and round-trip tests)
- Modify: `Tests/PlayerManagerTests.swift`, `Tests/TrackShareTextTests.swift` (drop
  `localFileURL:` arguments)

**Interfaces:**
- Produces: `Track.init(id:title:artist:thumbnailURL:duration:album:)`. `localFileURL`,
  `isMissing`, `isLocal` and `inCurrentContainer` no longer exist.

- [ ] **Step 1: Write the failing tests**

Append to `TrackIdentityMigrationTests`:

```swift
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

    private func legacyFavorites() throws -> FavoritesManager {
        let store = InMemoryKeyValueStore()
        try store.save(Data(Self.legacyFavoritesJSON.utf8))
        return FavoritesManager(store: store)
    }

    func test_legacyFavorites_decodeEveryTrack_bySource() throws {
        let tracks = try legacyFavorites().tracks
        XCTAssertEqual(tracks.map(\.source), [
            .library(UUID(uuidString: "3F2504E0-4F89-11D3-9A0C-0305E82C3301")!),
            .stream("dQw4w9WgXcQ"),
            .retired,
        ])
        XCTAssertEqual(tracks[0].duration, 215)
        XCTAssertEqual(tracks[0].album, "Album")
    }

    func test_legacyFavorites_dropFileArtwork_keepRemoteArtwork() throws {
        let tracks = try legacyFavorites().tracks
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
        let legacy = try legacyFavorites().tracks

        let favStore = InMemoryKeyValueStore()
        let favorites = FavoritesManager(store: favStore)
        legacy.forEach(favorites.add)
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
```

Before relying on them, check the exact manager APIs with
`grep -n 'func add\|func create\|func trackPlayed\|func flushPendingWrites' Managers/FavoritesManager.swift Managers/PlaylistsManager.swift Managers/RecentlyPlayedManager.swift`.
If a name differs (for example `create(name:tracks:)` returns a value, or `add` takes a label),
adapt the call and keep the assertion.

- [ ] **Step 2: Run them and confirm the right ones fail**

Run: TEST with `-only-testing:AriaTests/TrackIdentityMigrationTests`
Expected: `test_legacyFavorites_dropFileArtwork_keepRemoteArtwork` and
`test_encodedTrack_writesNoPathFields` FAIL; the others pass. `Track` still keeps `file:`
thumbnails and writes `isMissing`.

- [ ] **Step 3: Rewrite `Track`**

In `Models/Track.swift`, keep `enum TrackSource` and the Identity section from Task 1 as they are.
Replace the rest of `struct Track`: the stored properties, `init`, `CodingKeys`,
`init(from:)`, `encode(to:)`, `inCurrentContainer` and `isLocal`. Keep `shareText`,
`firstLetter`, `hash(into:)` and `==` unchanged. Use:

```swift
struct Track: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let artist: String
    /// Remote artwork (http/https) for streamed tracks. A library track's
    /// artwork is looked up from the library when shown and never saved here.
    let thumbnailURL: URL?
    /// Track length in seconds when known.
    var duration: Double?
    /// Album name when known.
    var album: String?

    init(
        id: String,
        title: String,
        artist: String,
        thumbnailURL: URL? = nil,
        duration: Double? = nil,
        album: String? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.thumbnailURL = thumbnailURL
        self.duration = duration
        self.album = album
    }

    /// Keys written today. Files from earlier builds may also contain
    /// `localFileURL` and `isMissing`; the decoder ignores them.
    private enum CodingKeys: String, CodingKey {
        case id, title, artist, thumbnailURL, duration, album
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.title = try c.decode(String.self, forKey: .title)
        self.artist = try c.decode(String.self, forKey: .artist)
        self.thumbnailURL = Self.remoteOnly(try c.decodeIfPresent(URL.self, forKey: .thumbnailURL))
        self.duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        self.album = try c.decodeIfPresent(String.self, forKey: .album)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(artist, forKey: .artist)
        try c.encodeIfPresent(thumbnailURL, forKey: .thumbnailURL)
        try c.encodeIfPresent(duration, forKey: .duration)
        try c.encodeIfPresent(album, forKey: .album)
    }

    /// Earlier builds saved a library track's artwork as an absolute `file:`
    /// URL, which goes stale whenever iOS moves the app's container. Only
    /// remote artwork survives decoding.
    private static func remoteOnly(_ url: URL?) -> URL? {
        guard let url, let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    // (Identity section from Task 1 stays here.)
    // (shareText, firstLetter, hash(into:), == stay here unchanged.)
}
```

Don't paste the two `// (… stays here.)` comments. They mark where the existing members go.

- [ ] **Step 4: Fix the remaining constructors**

- Delete `Tests/TrackContainerPathTests.swift` (`git rm`). Its remaining tests covered
  `inCurrentContainer`, which no longer exists.
- In `Tests/PlayerManagerTests.swift`, delete every `, localFileURL: nil` argument (lines around
  438 and 546-560).
- In `Tests/TrackShareTextTests.swift`, build `local` as
  `Track(id: "local:9F2C1D34-0000-0000-0000-000000000000", title: "Song", artist: "Artist", thumbnailURL: nil)`.

Run: `grep -rn 'localFileURL\|\.isLocal\|inCurrentContainer' --include='*.swift' .`
Expected: only the `CodingKeys` doc comment in `Models/Track.swift`.

- [ ] **Step 5: Run the tests**

Run: TEST
Expected: `** TEST SUCCEEDED **`. Count = previous + 4 new − 5 deleted `TrackContainerPathTests`
tests.

- [ ] **Step 6: Commit**

```bash
git add -A Models/Track.swift Tests
git commit -m "feat!: Track stores identity only

Drops localFileURL, isMissing and the inCurrentContainer workaround. Files
written by earlier builds still decode: path fields are ignored and file:
artwork is dropped. A build from before this change would read the new files
as streams, so downgrading isn't supported.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: Views find library artwork and show unavailable tracks

**Files:**
- Modify: `Views/Shared/TrackThumbnail.swift` (add `TrackArtwork` and a `track:` initializer)
- Create: `Tests/TrackArtworkTests.swift`
- Modify call sites:
  - `Views/Favorites/FavoritesView.swift:149`
  - `Views/Playlists/PlaylistDetailView.swift:118`, `:244`
  - `Views/Playlists/PlaylistsView.swift:203`, `:325`, `:492`
  - `Views/Playlists/SmartPlaylistDetailView.swift:141`
  - `Views/Search/SearchView.swift:273`, `:528`, `:691`, `:723`
  - `Views/Player/QueueView.swift:139`
- Modify: `Models/Playlist.swift` (delete `previewThumbnailURL`)

**Interfaces:**
- Consumes: `LibraryCatalog`, `PlayerManager.availability(of:)`.
- Produces:
  - `enum TrackArtwork { static func url(for track: Track?, library: LibraryCatalog) -> URL? }`
  - `TrackThumbnail(track: Track, size: CGFloat? = nil, cornerRadius: CGFloat = 6, tokens: DesignTokens = ThemeManager.fallbackTokens)`

- [ ] **Step 1: Write the failing test**

`Tests/TrackArtworkTests.swift`:

```swift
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
```

- [ ] **Step 2: Run it and confirm it fails**

Run: TEST with `-only-testing:AriaTests/TrackArtworkTests`
Expected: build failure, `cannot find 'TrackArtwork' in scope`.

- [ ] **Step 3: Implement**

In `Views/Shared/TrackThumbnail.swift`, add above `struct TrackThumbnail`:

```swift
/// Where a track's artwork is *now*: the library's current file for library
/// tracks, the saved remote URL for streams.
enum TrackArtwork {
    @MainActor
    static func url(for track: Track?, library: LibraryCatalog) -> URL? {
        guard let track else { return nil }
        if case .library = track.source {
            return library.localTrack(for: track).flatMap { library.artworkURL(for: $0) }
        }
        return track.thumbnailURL
    }
}
```

Replace `struct TrackThumbnail` (keep `ThumbnailSizing` below it) with the version below. It needs
explicit initializers. The new private `@EnvironmentObject` makes Swift's generated memberwise
initializer file-private, which would break every existing `TrackThumbnail(url:…)` call in other
files.

```swift
struct TrackThumbnail: View {
    private let url: URL?
    /// When set, the artwork comes from `TrackArtwork` instead of `url`.
    private let track: Track?
    private let size: CGFloat?
    private let cornerRadius: CGFloat
    private let tokens: DesignTokens
    @EnvironmentObject private var library: LocalLibraryManager

    init(url: URL?, size: CGFloat? = nil, cornerRadius: CGFloat = 6,
         tokens: DesignTokens = ThemeManager.fallbackTokens) {
        self.url = url
        self.track = nil
        self.size = size
        self.cornerRadius = cornerRadius
        self.tokens = tokens
    }

    /// Thumbnail for a saved track, with library artwork looked up live.
    init(track: Track, size: CGFloat? = nil, cornerRadius: CGFloat = 6,
         tokens: DesignTokens = ThemeManager.fallbackTokens) {
        self.url = nil
        self.track = track
        self.size = size
        self.cornerRadius = cornerRadius
        self.tokens = tokens
    }

    private var resolvedURL: URL? {
        track.map { TrackArtwork.url(for: $0, library: library) } ?? url
    }

    var body: some View {
        // `size` is nil for grid cells that fill available width with a
        // 1:1 aspect ratio; fall back to the shared default target so
        // those still downsample rather than decoding full resolution.
        //
        // `ArtworkPlaceholder` is shown both while loading and if the
        // load ultimately fails (see `AsyncCachedImage`), so a missing or
        // broken artwork URL renders as a recognizable music glyph
        // instead of reverting to a blank fill.
        AsyncCachedImage(
            url: resolvedURL,
            cornerRadius: cornerRadius,
            targetSize: size ?? AsyncCachedImage<ArtworkPlaceholder>.defaultTargetSize
        ) {
            ArtworkPlaceholder(tokens: tokens, cornerRadius: cornerRadius)
        }
        .modifier(ThumbnailSizing(size: size))
    }
}
```

Before relying on this, check `grep -rn 'TrackThumbnail(' --include='*.swift' Views | grep -v 'url:\|track:'`.
If any call site uses a different argument shape, add the matching initializer and don't change the
call.

The `@EnvironmentObject` means any view showing a `TrackThumbnail` must sit under `AriaApp`'s
environment, which every screen does. Two places don't: previews, and a `TrackThumbnail` built
outside the app root. If a `#Preview` uses `TrackThumbnail`, add
`.environmentObject(LocalLibraryManager(store: InMemoryKeyValueStore(), libraryDirectory: FileManager.default.temporaryDirectory))`
to it. Check with `grep -rn 'TrackThumbnail' Views | grep -i preview`.

- [ ] **Step 4: Switch the call sites**

At each of these, replace `TrackThumbnail(url: track.thumbnailURL, ` with `TrackThumbnail(track: track, `:
- FavoritesView:149
- PlaylistDetailView:244
- PlaylistsView:325
- SmartPlaylistDetailView:141
- SearchView:273, :528, :691, :723
- QueueView:139

`LibraryView.swift:394` (a download record) stays as it is.

For the three playlist covers:
1. Add `@EnvironmentObject private var localLibraryManager: LocalLibraryManager` to
   `PlaylistsView` (`PlaylistDetailView` already has it).
2. Replace `if let url = playlist.previewThumbnailURL {` (PlaylistsView:203 and :492) with
   `if let url = TrackArtwork.url(for: playlist.tracks.last, library: localLibraryManager) {`.
3. Replace `if let url = currentPlaylist.previewThumbnailURL {` (PlaylistDetailView:118) with
   `if let url = TrackArtwork.url(for: currentPlaylist.tracks.last, library: localLibraryManager) {`.
4. In `Models/Playlist.swift`, delete `previewThumbnailURL`.

- [ ] **Step 5: Dim tracks that can't play**

Library rows dim missing files at 0.55 opacity (`LibraryTrackRow.swift:67`). Do the same for saved
tracks:
- In `FavoritesView.trackRow(_:)`, add
  `.opacity(playerManager.availability(of: track) == .available ? 1 : 0.55)` directly before
  `.addToQueueGesture(playerManager: playerManager, track: track)`.
- In `PlaylistDetailView`, add the same line directly before its
  `.addToQueueGesture(playerManager: playerManager, track: track)`.
- In `QueueView`, add it directly after `.buttonStyle(.plain)` on the row button that contains
  the line-139 thumbnail.

- [ ] **Step 6: Run the tests**

Run: TEST
Expected: `** TEST SUCCEEDED **`, at previous + 3.

- [ ] **Step 7: Commit**

```bash
git add -A Views Models/Playlist.swift Tests/TrackArtworkTests.swift
git commit -m "feat: look up library artwork live and dim unplayable saved tracks

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: Verify the upgrade in the simulator and open the PR

**Files:** none committed.

- [ ] **Step 1: Seed data with the old build**

From the main checkout (pre-R2 `main`), build and install the `Aria - Music Browser` scheme on the
`Aria Refactor` simulator. Then:
1. Import two audio files that have embedded artwork.
2. Favorite one of them.
3. Create a playlist containing both.
4. Play one track, then background the app so its state is saved.

- [ ] **Step 2: Upgrade to the R2 build**

From `.worktrees/r2-track-identity`, build and install over it on the same simulator, without
deleting the app. Check each of these, with a screenshot of Favorites and of the playlist:
1. Favorites and the playlist list both tracks with their artwork.
2. Tapping a favorite or a playlist track plays it.
3. The mini player shows the right artwork, and so does the lock screen
   (`xcrun simctl` screenshot after locking).
4. The relaunched queue resumes the saved track.
5. Delete one track from the Library. Its playlist row dims, and tapping Play on the playlist
   skips it.

- [ ] **Step 3: Full suite**

Run: TEST
Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 4: Prepare the owner's device test (local only)**

```bash
sed -i '' 's/192\.0\.2\.1/100.76.103.1/g' Aria---Music-Browser-Info.plist
git update-index --assume-unchanged Aria---Music-Browser-Info.plist
git status --short   # must not list the plist
```

- [ ] **Step 5: Push and open the PR**

```bash
git push -u origin refactor/r2-track-identity
zsh -lc 'unset GITHUB_TOKEN GH_TOKEN; gh pr create --base main --head refactor/r2-track-identity \
  --title "R2: save tracks by identity, find files at play time" --body-file -' <<'EOF'
Second of five foundation PRs (spec: docs/superpowers/specs/2026-12-17-foundations-refactor-design.md).

- `Track.source` reads what a track is from its unchanged id.
- The player asks `PlaybackSources` for a library track's current file and artwork.
- `Track` no longer stores `localFileURL`/`isMissing`; earlier files still decode
  (fixture tests in `TrackIdentityMigrationTests`).
- Unplayable saved tracks (deleted from the library, or old Subsonic ids) are dimmed and skipped.

**Downgrade warning:** a TestFlight build older than this one would read the new files'
library tracks as streams and fail to play them. Don't roll TestFlight back past this PR.

## Device test
1. Install over your current build without deleting it.
2. Favorites, playlists and Recently Played still show artwork and play.
3. The queue you left resumes after relaunch.
4. Streamed tracks and downloads still play.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
```

Bind the PR with the ccd_pr tools and tell the owner what to device-test. Don't merge.

- [ ] **Step 6: Confirm the session was logged**

```bash
python3 /Users/chait/MusicAppIOS/tools/llmops/telemetry.py report | tail -15
```

Expected: the session is listed (the SessionEnd hook ingests it).
