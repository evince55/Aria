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
    /// Test factory: a library entry with the given file name.
    static func fixture(title: String = "Song", fileName: String = "song.flac",
                        isMissing: Bool = false, album: String? = nil) -> LocalTrack {
        LocalTrack(id: UUID(), title: title, artist: "Artist", artworkFileName: nil,
                   fileName: fileName, importedAt: Date(timeIntervalSince1970: 0),
                   fileSizeBytes: 100, durationSeconds: 30, album: album, isMissing: isMissing)
    }
}

/// Never fetches; keeps `LocalLibraryManager` off the network in tests.
final class NoCoverFetcher: CoverFetching {
    func fetchCoverImageData(title: String, artist: String?, durationSeconds: Double?) async -> Data? { nil }
}
