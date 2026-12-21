import MediaPlayer
import UIKit

/// Shows the current sound on the Lock Screen, in Control Center and the Dynamic
/// Island, and handles remote controls: lock-screen buttons, AirPods taps and
/// squeezes, Bluetooth headphones, CarPlay, and the Apple Watch Now Playing app.
@MainActor
final class NowPlayingService {
    private weak var player: PlayerController?
    private var artworkKey: String?
    private var artwork: MPMediaItemArtwork?
    private var registered = false

    func attach(to player: PlayerController) {
        self.player = player
        guard !registered else { return }
        registered = true

        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            guard let player = self?.player, player.currentTrack != nil else { return .noActionableNowPlayingItem }
            player.play()
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            self?.player?.pause()
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let player = self?.player, player.currentTrack != nil else { return .noActionableNowPlayingItem }
            player.togglePlayPause()
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            guard let player = self?.player, player.currentTrack != nil else { return .noActionableNowPlayingItem }
            player.next()
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            guard let player = self?.player, player.currentTrack != nil else { return .noActionableNowPlayingItem }
            player.previous()
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let player = self?.player,
                  let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            player.seek(to: event.positionTime)
            return .success
        }

        // Turn off the 15-second skip buttons so the Lock Screen shows next/previous.
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false
        center.seekBackwardCommand.isEnabled = false
    }

    func update(track: Track?, elapsed: Double, duration: Double, isPlaying: Bool) {
        guard let track else {
            clear()
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.displayCreator,
            MPMediaItemPropertyAlbumTitle: "BetterMusic",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]

        let key = "\(track.id.uuidString)|\(track.artworkFileName ?? "generated")"
        if key != artworkKey {
            artworkKey = key
            let image: UIImage
            if let name = track.artworkFileName, let stored = ArtworkCache.shared.image(named: name, maxPixel: 1000) {
                image = stored
            } else {
                image = GeneratedArtwork.renderImage(seed: track.id, size: 600)
            }
            artwork = Self.makeArtwork(image)
        }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    func clear() {
        artworkKey = nil
        artwork = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    /// MediaPlayer may call this on a background queue, so it must not be main-actor isolated.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
