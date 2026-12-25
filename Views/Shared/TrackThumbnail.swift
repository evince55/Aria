import SwiftUI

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

/// Shared thumbnail view for a track. Uses `AsyncCachedImage` so the
/// same artwork URL is only downloaded once across the whole app.
///
/// When `size` is provided, the thumbnail is fixed at that size.
/// When `size` is nil, the thumbnail fills the available width with a
/// 1:1 aspect ratio (useful for grid cells).
///
/// Built from a saved `Track`, it looks library artwork up live (saved
/// tracks don't store a file path). Needs `LocalLibraryManager` in the
/// environment, which `AriaApp` injects at the root.
struct TrackThumbnail: View {
    private let url: URL?
    /// When set, the artwork comes from `TrackArtwork` instead of `url`.
    private let track: Track?
    private let size: CGFloat?
    private let cornerRadius: CGFloat
    private let tokens: DesignTokens
    @EnvironmentObject private var library: LocalLibraryManager

    init(url: URL?, size: CGFloat? = nil, cornerRadius: CGFloat = 6,
         tokens: DesignTokens? = nil) {
        self.url = url
        self.track = nil
        self.size = size
        self.cornerRadius = cornerRadius
        // Optional: a default argument is evaluated off the main actor,
        // where `ThemeManager.fallbackTokens` can't be read.
        self.tokens = tokens ?? ThemeManager.fallbackTokens
    }

    /// Thumbnail for a saved track, with library artwork looked up live.
    init(track: Track, size: CGFloat? = nil, cornerRadius: CGFloat = 6,
         tokens: DesignTokens? = nil) {
        self.url = nil
        self.track = track
        self.size = size
        self.cornerRadius = cornerRadius
        // Optional: a default argument is evaluated off the main actor,
        // where `ThemeManager.fallbackTokens` can't be read.
        self.tokens = tokens ?? ThemeManager.fallbackTokens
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

private struct ThumbnailSizing: ViewModifier {
    let size: CGFloat?

    func body(content: Content) -> some View {
        if let size {
            content.frame(width: size, height: size)
        } else {
            content
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
        }
    }
}
