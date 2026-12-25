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
