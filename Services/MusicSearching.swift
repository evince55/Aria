import Foundation

/// The search seam `SearchView` talks to. Offset-based paging drives its infinite scroll.
protocol MusicSearching: Sendable {
    func search(query: String, limit: Int, offset: Int) async throws -> [Track]
}
