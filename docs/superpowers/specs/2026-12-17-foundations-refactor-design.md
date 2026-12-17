# Foundations refactor (before the App Store build)

Owner decision, 2026-12-17: fix the structural problems the App Store build would run into before
building it. This spec covers only that refactor. The store build (storage move, linked folders,
Finder transfer, the iPhone library, offline covers, submission) gets its own spec afterwards.

## Goal

Make three things true, without changing what the app does for its current users:

1. A saved track records **what** it is, not **where its file was**. Playback finds the file when it
   plays.
2. Server features (YouTube search, streaming, radio, downloads, Ask Your Library) sit behind one
   boundary, so a build without them leaves them out at compile time.
3. Each large class does one job, so the store build's new library sources can plug in without
   editing playback.

## Non-goals

- No new features, and no visible UI change except what Subsonic removal takes away (R1).
- No storage move out of `Documents`. R1 only centralizes the paths; the store spec moves them.
- No new library sources. R2 makes room for them; the store spec adds them.
- No dependency-injection container, no MVVM rewrite, no change to the `environmentObject` +
  `KeyValueStore` + `Debouncer` patterns. They're consistent and they work.
- No refactor of `SearchView` (854 lines). It's server-only and R5 leaves it out of the store build.
- The sleep timer and playback-state saving stay in `PlayerManager`. Pulling them out doesn't help
  the store build.

## Constraints

- iOS 16.6, Swift 5, no third-party dependencies, project-wide `MainActor` default isolation.
- Each step is one PR, branched from `main`, with the full `AriaTests` suite green. Each PR is
  driven in the simulator before it's handed over, and the owner device-tests it before merging.
- Behaviour-preserving steps (R1, R3, R4, R5) keep the existing tests passing with only mechanical
  edits, such as new init arguments. Any test whose *assertion* changes is called out in the PR.
- Tests come first for every new type and for the R2 migration.

## Why: findings from the 2026-12-17 audit

| Problem | Where | Why it blocks the store build |
|---|---|---|
| Saved tracks hold absolute file paths | `Track.localFileURL`, `Track.thumbnailURL` for local art, `Track.isMissing`; copied into favorites, playlists, recents and playback state | Linked-folder files have to be found again from a saved bookmark, iPhone-library songs are looked up at runtime, and the storage move changes every path. `Track.inCurrentContainer` already exists to patch the reinstall case. |
| `PlayerManager` (1,077 lines) mixes playback with server work | stream resolving with retry and stall recovery, prefetch, radio, `warmUpBackend`, `reconfigureBackend`, and the statics `backendURL`, `apiKey`, `sharedURLSession` | Leaving out server features would mean `#if` blocks through playback. A server code path left reachable risks App Store guideline 2.3.1 (hidden features). |
| Storage paths worked out in five places | `AriaApp.swift:38`, `AppEnvironment.swift:44`, `DownloadManager.swift:60`, `LocalTrack.swift:124`, `KeyValueStore.swift:39` | The storage move must change one place, not five. |
| No server boundary | `SearchView.swift:55` and `MoreView.swift:344/367` build clients and make network calls; `ContentView` wires 12 managers | No single place where a build includes or leaves out server features. |
| `LocalLibraryManager` (878 lines) does six jobs | import, metadata, artwork and its self-repair, backend cover backfill, missing-file audit, orphan cleanup | All three new sources need the metadata and artwork code without the rest. |
| Import logic lives in a view | `LibraryView.swift:474-570` | Finder transfer and "Open in Aria" add more ways to import. |
| Dead code | `App/AppEnvironment.swift` (no key is read anywhere, and its defaults build real managers); `PlayerManager.init()` (only that dead file calls it) | Noise, and a trap: the defaults write to the real Documents folder. |

## Design

Five PRs, in this order. Each one leaves `main` shippable.

### R1 — Prune: `AppPaths`, dead code, Subsonic

**`AppPaths`** is a new caseless `enum` in `App/AppPaths.swift`, and it's the only code that names
app directories:

```swift
enum AppPaths {
    static var dataDirectory: URL        // Documents today; the store spec changes this one line
    static var libraryDirectory: URL     // dataDirectory/AriaLibrary
    static var artworkDirectory: URL     // libraryDirectory/artwork
    static var downloadsDirectory: URL   // DownloadManager's current location, unchanged
}
```

The five call sites switch to it, and `JSONFileStore` defaults to `AppPaths.dataDirectory`. Every
location stays exactly where it is today. Test: each path matches the hard-coded value it replaces.

**Delete:**
- `App/AppEnvironment.swift`.
- `PlayerManager.init()`. The designated init stays.
- Stale comments: `playLocal`'s note about "the engine path", the `_ = gen // reserved` line, and
  `warmUpBackend`'s mention of Render's free tier.

Also update the docs that name `AppEnvironment`: `docs/DEVELOPMENT.md`, and the workspace
`CLAUDE.md` and `AGENTS.md`.

**Remove Subsonic from both builds.** The owner asked for this during the store brainstorm: "We should ditch
subsonic".
- Delete `SubsonicClient`, `SubsonicModels` and `SubsonicClientTests`.
- Remove Subsonic from `ServerKind`. With one case left, delete the enum and simplify
  `BackendConfig.makeClient`.
- Delete the Subsonic fields in `SettingsManager`, the Subsonic branches in `MoreView`,
  `SearchView` and `ContentView`, and the Subsonic resolver choice in `PlayerManager`.
- Delete the leftover Keychain item once, at launch.
- Saved tracks with a `subsonic:` id stay in the user's data. R2 shows them as unavailable. Until
  R2 lands, playing one shows the normal "couldn't play" banner.

### R2 — Track identity

**Identity.** `Track.id` stays the key, and it stays the same on disk, so favorites, download
records and play stats keep matching. A new computed property reads what the id means, and this is
the only code that parses the id format:

```swift
enum TrackSource: Hashable {
    case library(UUID)       // "local:<UUID>" — anything in LocalLibraryManager
    case stream(String)      // a bare YouTube video id
    case retired             // a namespace no build can play any more ("subsonic:…")
}
extension Track { var source: TrackSource { get } }
```

The store spec adds new library *kinds* (linked, iPhone library) to `LocalTrack`, not to
`TrackSource`. To playlists they're all `.library(UUID)`.

**What a saved track stores.**
- `localFileURL` is removed from `Track`. Old files that contain it still decode; the field is
  ignored.
- `isMissing` is removed from `Track`. It was a snapshot that went stale. Availability is now asked
  when it's needed (below).
- `thumbnailURL` is kept only for `http(s)` URLs. A `file:` URL in an old file is dropped on decode.
  Local artwork is looked up from the library.
- Delete `Track.inCurrentContainer`.

The new build reads old files, so no schema-version bump is needed. An old build reading the new
files would treat library tracks as streams and fail to play them. Downgrading isn't supported, and
the PR notes say so for TestFlight.

**Finding the file at play time.** Add a `PlaybackSource` protocol (main actor):

```swift
struct PlayableItem {
    let url: URL
    let knownDuration: TimeInterval?
    let refreshable: Bool          // true when re-resolving can fix a failure (streams)
}

enum TrackAvailability { case available, missing, unsupported }

@MainActor protocol PlaybackSource: AnyObject {
    func availability(of track: Track) -> TrackAvailability   // no I/O: reads the catalog
    func artworkURL(for track: Track) -> URL?
    func immediateItem(for track: Track) -> PlayableItem?      // files on disk: no waiting
}
```

`.unsupported` means "not my kind of track"; `.missing` means "mine, but not playable now".

Files on disk resolve synchronously, which keeps today's synchronous local-play behaviour (and
its tests) intact. R3 adds `func resolve(_:fresh:) async throws -> PlayableItem` for streams, with
a default that returns `immediateItem`.

- `LibraryPlaybackSource` handles `.library` through a small `LibraryCatalog` protocol, which
  `LocalLibraryManager` conforms to:
  - It looks the UUID up and returns the current-container file URL.
  - An unknown UUID, or a track flagged `isMissing` by the library's launch audit, reports
    `.missing`.
  - The player still checks that the file exists right before playing, as it does today.
- `PlaybackSources` holds an ordered list and asks each one in turn. The first source whose
  availability isn't `.unsupported` answers.
- In R2, `.stream` tracks keep today's code path inside `PlayerManager`. R3 moves them behind the
  protocol.

**Changes in `PlayerManager`.**
- `startPlayback` asks `sources` for `.library` tracks.
- `playSlice` filters with `availability == .available`, replacing `isLocal && isMissing`.
- `currentArtworkURL` comes from `sources.artworkURL(for:)`.
- `play(localTrack:fileURL:)` becomes `play(localTrack:)`.

**Other callers.**
- `LocalTrack.asPlayerTrack(fileURL:artworkURL:)` becomes `LocalTrack.asTrack`. Its five callers
  update: `LibraryView`, `LibrarySearchManager`, `SmartPlaylistEngine`, `M3UPlaylist` and
  `PlayerManager`.
- `SmartPlaylistEngine` and `SmartPlaylistDetailView` read the quality file name from the library
  entry instead of `localFileURL.lastPathComponent`.
- **Views:** add `TrackThumbnail(track:size:cornerRadius:tokens:)`. It reads
  `@EnvironmentObject LocalLibraryManager`, so it redraws when artwork is repaired, and uses library
  artwork for `.library` tracks and `thumbnailURL` for the rest. The nine call sites that pass
  `track.thumbnailURL` switch to it. Rows for `.missing` and `.retired` tracks show as unavailable,
  reusing the library row's missing-track styling.

**Migration tests, written first, using fixtures copied from real v1 files:**
- An old favorite whose `localFileURL` points into a *different* container UUID decodes to
  `.library(uuid)` and plays the file in the current container.
- A `file:` thumbnail is dropped; an `https:` thumbnail is kept.
- A playlist containing a `subsonic:` track loads, the track reports `.retired`, and `playSlice`
  skips it.
- Each store survives decode → encode → decode unchanged: favorites, playlists, recents and playback
  state.
- An entry that was saved with `isMissing: true` but whose file is now present plays.

### R3 — Split `PlayerManager`

**`PlaybackQueue`** is a value type in `Managers/PlaybackQueue.swift` with no side effects. It
holds:
- the upcoming tracks
- the play history (capped at 200)
- the unshuffled snapshot
- the repeat mode

Its operations: `install`, `next`, `previous(currentTime:)`, `add`, `playNext`, `remove(at:)`,
`move`, `clear`, and `toggleShuffle(using:)` with an injected random-number generator so tests are
deterministic. `PlayerManager` keeps one `@Published private(set) var playbackQueue` and exposes
today's `queue`, `hasNext`, `hasPrevious` and queue methods as forwarders. Views don't change. The
existing queue tests move to `PlaybackQueueTests`, where they need no player.

**Streaming behind the protocol.**
- `StreamPlaybackSource` handles `.stream`. It wraps today's `StreamPrefetcher`/`StreamResolver`,
  returns `refreshable: true`, and owns prefetch.
- `DownloadPlaybackSource` handles `.stream` tracks that have a download, returns
  `refreshable: false`, and goes *before* the stream source in the list.
- The retry-on-failure and stall-recovery logic stays in `PlayerManager`. It's keyed on
  `currentItem.refreshable` instead of `currentVideoID`, so it works with any source that can
  refresh. Today's limits are unchanged: one fresh retry per item failure, three stall retries.

**Radio becomes a queue feeder.**

```swift
@MainActor protocol QueueFeeding {
    func moreTracks(seed: Track, excluding: Set<String>) async throws -> [Track]
}
```

`RadioQueueFeeder` wraps `RadioService`. `PlayerManager` takes an optional feeder. `playRadio(seed:)`
keeps its name and behaviour, and becomes a plain `play` when no feeder is set. The refill threshold
(4) is unchanged.

**Server statics leave `PlayerManager`.**
- `backendURL` and `apiKey` callers use `BackendConfig` directly.
- `sharedURLSession`, `defaultURLSession` and `AriaApp.makeProductionSession` merge into one
  `ServerSession.make()`.
- `warmUpBackend` and `reconfigureBackend` move to a `ServerServices` object. It builds the stream
  source, the download source and the radio feeder, and hands them to the player through
  `player.configure(sources:feeder:)`, which it calls again after a settings change.

**New init:** `PlayerManager(sources:feeder:eq:playbackStore:)`. Tests build players through one
`makeTestPlayer()` helper. That makes the init change a one-file edit across the existing player
test files.

Expected result: `PlayerManager` holds the playback controls, its published state, retry and stall
handling, the sleep timer and saving, at roughly 600 lines. The size is a symptom to watch, not a
target to hit.

### R4 — Split `LocalLibraryManager`, move import out of the view

- **`TrackMetadataReader`** (`Services/TrackMetadataReader.swift`) takes over today's static
  title, artist, album, duration and artwork readers, plus the artwork-type checks. It's built on
  the existing `MetadataLoading` seam, and existing metadata tests move to it.
- **`ArtworkStore`** writes artwork for a track id, maps a stored file name to a URL, and lists
  orphans. `LocalLibraryManager` keeps the decisions: when to repair, what to remove.
- **`BackendCoverFetcher`** moves to its own file, which becomes server-only in R5.
  `LocalLibraryManager` takes `coverFetcher: CoverFetching?`, and the remote backfill runs only when
  a fetcher is set.
- **`LibraryImporter`** (`Services/LibraryImporter.swift`) takes over the file, folder and M3U
  import flows and the user-facing error messages from `LibraryView`. It returns an `ImportSummary`
  (imported count plus messages) and reports progress through a callback. `LibraryView` keeps only
  the screen state: the picker, the progress banner and alerts. `FolderImporter` stays as the folder
  walker it is today. The message strings get unit tests.

After this, `LocalLibraryManager` keeps the catalog, saving, copying files in, repair, the
missing-file audit, and deciding when to clean up.

### R5 — Server boundary and a store build configuration

**Build setup.**
- Add a `Store` build configuration to the project, copied from Release.
- Set the compile conditions: Debug `DEBUG ARIA_SERVER`, Release `ARIA_SERVER`, Store none.
  TestFlight archives keep using Release, so the friend's build is unchanged.
- Add an `Aria Store` scheme that runs and archives with `Store`.

**The server-only set.**
- Move these into a `Server/` group:
  - search: `SearchView`, `YouTubeSearchService`, `MusicSearching`
  - streaming and radio: `StreamResolver`, `StreamPrefetcher`, `StreamPlaybackSource`,
    `RadioService`, `RadioQueueFeeder`
  - downloads: `DownloadManager`, `DownloadRecord`, `DownloadPlaybackSource`, `DownloadButton`
  - Ask Your Library: `LibrarySearchManager`, `LibrarySearchService`, `LibrarySyncService`
  - backend plumbing: `BackendConfig`, `KeychainStore`, `TLSPinningDelegate`, `BackendCoverFetcher`,
    `YouTubeThumbnailRewriter`, `ServerSession`, `ServerServices`
  - a new `ServerSettingsSection`: the server rows and connection test taken out of `MoreView`
  - a new `ServerSettings` object: the backend URL and API-key overrides, `backendSnapshot` and
    `isServerConfigured` taken out of `SettingsManager`, which keeps theme, start tab, sleep timer
    and search history
- The Store configuration leaves the group out with `EXCLUDED_SOURCE_FILE_NAMES`. The plan's first
  task checks that this works with this project's file references. If it doesn't, each of those
  files is wrapped whole in `#if ARIA_SERVER`.

**`ServerFeatures`** (`Server/ServerFeatures.swift`) is created only under `ARIA_SERVER`.
- It owns `ServerSettings`, `ServerServices`, `DownloadManager` and `LibrarySearchManager`.
- It injects them into the environment, hooks them into the player, and flushes them when the app
  goes to the background.

That leaves `#if ARIA_SERVER` in four places only:
- `AriaApp`, which creates `ServerFeatures`
- `ContentView`'s tab list (the Search tab)
- `MoreView`, which embeds `ServerSettingsSection`
- `FullScreenPlayerView`, which shows `DownloadButton`

Everything else in the shared code compiles without knowing servers exist. If the Store build
compiles, nothing in it still refers to server code.

**CI.** The iOS job keeps running `AriaTests` in Debug, and adds a compile-only step:
`xcodebuild build -scheme "Aria Store" -configuration Store CODE_SIGNING_ALLOWED=NO`.

R5 doesn't change the store build's bundle ID, Info.plist or privacy manifest. Those belong to the
store spec.

## Verification

Each PR:
- passes the full `AriaTests` suite (CI on Xcode ≥ 26.5)
- is driven in a private simulator over the flows it touches
- is handed to the owner for device testing, using the local Tailscale IP from `CLAUDE.md`, which is
  never committed

Simulator checks by PR:

| PR | Drive in the simulator |
|---|---|
| R1 | Launch, import a file, play it, set a backend URL, search |
| R2 | Start with favorites and a playlist saved by the old build, upgrade to the new build, play a library track from each, check their artwork, and check that a missing file is skipped |
| R3 | Play a library track and a streamed track; next, previous, shuffle, repeat; radio from Search; a download plays offline; relaunch restores the queue |
| R4 | Import files, a folder and an M3U; artwork shows; missing-file repair works |
| R5 | The `Aria Store` scheme in the simulator has no Search tab, no Backend settings, no download button and no Ask Your Library, while import, playback, EQ, playlists and smart playlists work. The Debug build is unchanged. |

Work on each PR is logged through aria-llmops, per the owner's standing rule.

## Risks

- **R2 touches saved user data.** That's why the fixture tests above come first, and the decoder
  never throws away a track. A source it doesn't recognise becomes `.retired`, never a decode
  failure. `SchemaStore` still quarantines anything unreadable.
- **R3 is close to timing-sensitive playback code** (generation counters, stall recovery, the
  prefetch race). The existing `PlayerManagerTests` and `PlayerManagerMissingTrackTests` are the
  safety net. The plan moves code first and changes behaviour in separate commits.
- **R5 edits `project.pbxproj` by hand.** A broken project file blocks everyone, so this PR changes
  nothing else, and a clean checkout must build every scheme.
- **Concurrent agents.** opencode works in its own worktree. These PRs touch `PlayerManager`,
  `LocalLibraryManager` and the project file, so the plan checks for open opencode branches on those
  files before each PR.

## Decisions

- Subsonic is removed from both builds, not just the store build (R1).
- `Track.id` keeps its current string format. No id migration.
- The server boundary uses `ARIA_SERVER`. The store build is the one *without* the flag.
- Bundle IDs, plists, the storage move and the new library sources are deferred to the store spec.
