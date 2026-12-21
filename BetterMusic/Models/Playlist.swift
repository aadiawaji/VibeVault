import Foundation
import SwiftData
import SwiftUI // for MutableCollection.move(fromOffsets:toOffset:)

/// A user playlist. Track order is kept as an ordered list of track IDs, so one
/// sound can appear in many playlists and reordering is cheap.
@Model
final class Playlist {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var details: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var trackIDs: [UUID] = []
    var coverFileName: String?
    var pinnedAt: Date?

    var isPinned: Bool { pinnedAt != nil }

    // Editing a playlist leaves its position among pinned playlists unchanged.
    static let libraryOrder = [
        SortDescriptor(\Playlist.pinnedAt, order: .reverse),
        SortDescriptor(\Playlist.updatedAt, order: .reverse)
    ]

    init(name: String, details: String = "") {
        self.id = UUID()
        self.name = name
        self.details = details
        self.createdAt = Date()
        self.updatedAt = Date()
        self.trackIDs = []
    }

    /// Resolves IDs to tracks, keeping playlist order and skipping deleted tracks.
    func tracks(from all: [Track]) -> [Track] {
        let lookup = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return trackIDs.compactMap { lookup[$0] }
    }

    func contains(_ track: Track) -> Bool { trackIDs.contains(track.id) }

    func add(_ track: Track) {
        guard !trackIDs.contains(track.id) else { return }
        trackIDs.append(track.id)
        updatedAt = Date()
    }

    func add(_ tracks: [Track]) {
        var changed = false
        for track in tracks where !trackIDs.contains(track.id) {
            trackIDs.append(track.id)
            changed = true
        }
        if changed { updatedAt = Date() }
    }

    func remove(_ trackID: UUID) {
        trackIDs.removeAll { $0 == trackID }
        updatedAt = Date()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        trackIDs.move(fromOffsets: source, toOffset: destination)
        updatedAt = Date()
    }

    var coverURL: URL? { coverFileName.map(FileStore.artworkURL(for:)) }
}
