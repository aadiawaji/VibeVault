import Foundation
import SwiftData
import AVFoundation
import UIKit

/// Library operations shared by every screen: favorites, deleting, artwork,
/// opening the database, and recovering sounds.
@MainActor
enum LibraryStore {

    // MARK: Database

    /// Opens the on-device database. If it can't be opened (for example it got
    /// corrupted), the old file is set aside and a fresh one is created. The audio
    /// files are untouched, so `recoverOrphanedAudio` re-adds every sound.
    static func makeContainer() -> ModelContainer {
        let schema = Schema([Track.self, Playlist.self])
        let config = ModelConfiguration(schema: schema, url: FileStore.databaseURL)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            print("BetterMusic: could not open library (\(error)). Setting it aside and starting fresh.")
            let fm = FileManager.default
            let stamp = Int(Date().timeIntervalSince1970)
            for suffix in ["", "-shm", "-wal"] {
                let url = URL(fileURLWithPath: FileStore.databaseURL.path + suffix)
                let backup = FileStore.root.appendingPathComponent("Library-unreadable-\(stamp).store\(suffix)")
                try? fm.moveItem(at: url, to: backup)
            }
            do {
                return try ModelContainer(for: schema, configurations: [config])
            } catch {
                // Last resort so the app still launches. Nothing is saved, but the files stay on disk.
                let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                // swiftlint:disable:next force_try
                return try! ModelContainer(for: schema, configurations: [memory])
            }
        }
    }

    static func save(_ context: ModelContext) {
        do {
            try context.save()
        } catch {
            print("BetterMusic: save failed: \(error)")
        }
    }

    // MARK: Recovery

    /// Finds audio files in the Audio folder that no track points to (for example after
    /// the database had to be reset) and adds them back to the library.
    static func recoverOrphanedAudio(context: ModelContext) async {
        let tracks = (try? context.fetch(FetchDescriptor<Track>())) ?? []
        let known = Set(tracks.map(\.audioFileName))
        let orphans = FileStore.audioFileNamesOnDisk().filter { !known.contains($0) }
        guard !orphans.isEmpty else { return }

        for fileName in orphans {
            let url = FileStore.audioURL(for: fileName)
            let asset = AVURLAsset(url: url)
            guard let duration = try? await asset.load(.duration).seconds,
                  duration.isFinite, duration > 0 else { continue }
            let track = Track(
                title: "Recovered sound",
                audioFileName: fileName,
                duration: duration,
                source: .recovered
            )
            context.insert(track)
        }
        save(context)
    }

    // MARK: Track actions

    static func toggleFavorite(_ track: Track, context: ModelContext) {
        track.isFavorite.toggle()
        track.favoritedAt = track.isFavorite ? Date() : nil
        save(context)
    }

    /// Deletes tracks: removes them from the play queue and every playlist, then deletes their files.
    static func delete(_ tracks: [Track], context: ModelContext, player: PlayerController?) {
        guard !tracks.isEmpty else { return }
        let ids = Set(tracks.map(\.id))
        player?.removeFromQueue(trackIDs: ids)

        let playlists = (try? context.fetch(FetchDescriptor<Playlist>())) ?? []
        for playlist in playlists where playlist.trackIDs.contains(where: ids.contains) {
            playlist.trackIDs.removeAll(where: ids.contains)
            playlist.updatedAt = Date()
        }
        for track in tracks {
            FileStore.deleteAudio(track.audioFileName)
            FileStore.deleteArtwork(track.artworkFileName)
            context.delete(track)
        }
        save(context)
    }

    static func setArtwork(_ image: UIImage, for track: Track, context: ModelContext) {
        let old = track.artworkFileName
        guard let name = FileStore.saveArtwork(image.musicSquareCropped(), name: "\(track.id.uuidString)-\(Int(Date().timeIntervalSince1970))") else { return }
        track.artworkFileName = name
        if old != name { FileStore.deleteArtwork(old) }
        save(context)
    }

    static func removeArtwork(for track: Track, context: ModelContext) {
        FileStore.deleteArtwork(track.artworkFileName)
        track.artworkFileName = nil
        save(context)
    }

    // MARK: Playlist actions

    @discardableResult
    static func createPlaylist(named name: String, with tracks: [Track] = [], context: ModelContext) -> Playlist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let playlist = Playlist(name: trimmed.isEmpty ? "New Playlist" : trimmed)
        playlist.add(tracks)
        context.insert(playlist)
        save(context)
        return playlist
    }

    static func deletePlaylist(_ playlist: Playlist, context: ModelContext) {
        FileStore.deleteArtwork(playlist.coverFileName)
        context.delete(playlist)
        save(context)
    }

    static func setCover(_ image: UIImage, for playlist: Playlist, context: ModelContext) {
        let old = playlist.coverFileName
        guard let name = FileStore.saveArtwork(image.musicSquareCropped(), name: "playlist-\(playlist.id.uuidString)-\(Int(Date().timeIntervalSince1970))") else { return }
        playlist.coverFileName = name
        playlist.updatedAt = Date()
        if old != name { FileStore.deleteArtwork(old) }
        save(context)
    }

    static func removeCover(for playlist: Playlist, context: ModelContext) {
        FileStore.deleteArtwork(playlist.coverFileName)
        playlist.coverFileName = nil
        save(context)
    }
}
