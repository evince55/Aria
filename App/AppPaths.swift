import Foundation

/// The one place that names Aria's on-disk directories.
///
/// Every other type asks here instead of calling `FileManager.urls(for:in:)`,
/// so moving the app's data (the App Store build moves it out of `Documents`,
/// which Finder file sharing exposes) is a one-line change.
///
/// `nonisolated` because callers include default arguments and `Codable`
/// helpers, which don't run on the main actor.
enum AppPaths {
    /// Root of the app's own data: the JSON stores and the folders below.
    nonisolated static var dataDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Imported audio files, stored under UUID file names.
    nonisolated static var libraryDirectory: URL {
        dataDirectory.appendingPathComponent("AriaLibrary", isDirectory: true)
    }

    /// Artwork extracted from imported files.
    nonisolated static var artworkDirectory: URL {
        libraryDirectory.appendingPathComponent("artwork", isDirectory: true)
    }

    /// Offline copies of streamed tracks.
    nonisolated static var downloadsDirectory: URL {
        dataDirectory.appendingPathComponent("Downloads", isDirectory: true)
    }
}
