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
