import XCTest
@testable import Aria___Music_Browser

/// `cleanupOrphans()` runs on every foreground. An import copies its file
/// into the library *before* the track is added (metadata and cover lookups
/// happen in between), so a cleanup in that window must not treat the
/// in-flight file as an orphan.
@MainActor
final class LibraryImportOrphanRaceTests: XCTestCase {

    private var tmpDir: URL!
    private var libraryDir: URL!

    override func setUp() async throws {
        try await super.setUp()
        tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("import_race_\(UUID().uuidString)")
        libraryDir = tmpDir.appendingPathComponent("AriaLibrary")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tmpDir)
        try await super.tearDown()
    }

    func test_cleanupDuringImport_keepsTheImportedFile() async throws {
        let gate = GatedCoverFetcher(cover: Data([0xFF, 0xD8, 0xFF, 0xE0]))
        let manager = LocalLibraryManager(
            store: InMemoryKeyValueStore(),
            libraryDirectory: libraryDir,
            loadArtworkData: { _ in nil },
            coverFetcher: gate
        )
        let source = tmpDir.appendingPathComponent("song.mp3")
        try Data(repeating: 0x42, count: 1024).write(to: source)

        let importTask = Task { try await manager.importFile(at: source) }
        await gate.waitUntilEntered()      // file copied, track not yet added
        manager.cleanupOrphans()           // what a foreground does
        gate.open()
        let track = try await importTask.value

        XCTAssertTrue(FileManager.default.fileExists(atPath: manager.fileURL(for: track).path),
                      "the imported audio file must survive a cleanup that ran mid-import")
        let artwork = try XCTUnwrap(manager.artworkURL(for: track))
        XCTAssertTrue(FileManager.default.fileExists(atPath: artwork.path))
    }

    func test_cleanupAfterFailedImport_removesThePartialFile() async throws {
        let gate = GatedCoverFetcher(cover: nil)
        let manager = LocalLibraryManager(
            store: InMemoryKeyValueStore(),
            libraryDirectory: libraryDir,
            loadArtworkData: { _ in nil },
            coverFetcher: gate
        )
        // A leftover from an import killed mid-write: no track owns it.
        let stray = libraryDir.appendingPathComponent("\(UUID().uuidString).mp3")
        try Data([1, 2, 3]).write(to: stray)

        manager.cleanupOrphans()

        XCTAssertFalse(FileManager.default.fileExists(atPath: stray.path))
    }
}

/// Holds `fetchCoverImageData` open until the test calls `open()`, so the
/// test can act while an import is suspended after copying its file.
@MainActor
private final class GatedCoverFetcher: CoverFetching {
    private let cover: Data?
    private var entered = false
    private var enteredWaiter: CheckedContinuation<Void, Never>?
    private var release: CheckedContinuation<Void, Never>?

    init(cover: Data?) { self.cover = cover }

    func fetchCoverImageData(title: String, artist: String?, durationSeconds: Double?) async -> Data? {
        entered = true
        enteredWaiter?.resume()
        enteredWaiter = nil
        await withCheckedContinuation { release = $0 }
        return cover
    }

    func waitUntilEntered() async {
        if entered { return }
        await withCheckedContinuation { enteredWaiter = $0 }
    }

    func open() {
        release?.resume()
        release = nil
    }
}
