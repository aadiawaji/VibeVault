import SwiftUI

/// Shows a sound's cover image, or its generated artwork when there's none.
/// Images are decoded off the main thread and cached.
struct ArtworkView: View {
    let fileName: String?
    let seed: UUID
    var cornerRadius: CGFloat = Theme.cornerSmall
    var maxPixel: CGFloat = 400

    @State private var loaded: UIImage?
    @State private var loadedKey: String?

    init(fileName: String?, seed: UUID, cornerRadius: CGFloat = Theme.cornerSmall, maxPixel: CGFloat = 400) {
        self.fileName = fileName
        self.seed = seed
        self.cornerRadius = cornerRadius
        self.maxPixel = maxPixel
    }

    init(track: Track, cornerRadius: CGFloat = Theme.cornerSmall, maxPixel: CGFloat = 400) {
        self.init(fileName: track.artworkFileName, seed: track.id, cornerRadius: cornerRadius, maxPixel: maxPixel)
    }

    private var key: String { "\(seed)-\(fileName ?? "")-\(maxPixel)" }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Theme.surfaceElevated
            .overlay {
                if let loaded, loadedKey == key {
                    Image(uiImage: loaded)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipShape(shape)
            .contentShape(shape)
            .task(id: key) {
                let result = await Task.detached(priority: .userInitiated) { [fileName, seed, maxPixel] in
                    if let fileName, let cover = ArtworkCache.shared.image(named: fileName, maxPixel: maxPixel) {
                        return cover
                    }
                    return GeneratedArtwork.renderImage(seed: seed, size: maxPixel)
                }.value
                guard !Task.isCancelled else { return }
                loaded = result
                loadedKey = key
            }
    }
}

/// A playlist cover: custom image, else a 2×2 collage of its first sounds, else a gradient.
struct PlaylistCoverView: View {
    let playlist: Playlist
    let tracks: [Track]
    var cornerRadius: CGFloat = Theme.cornerMedium

    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width
            Group {
                if let cover = playlist.coverFileName {
                    ArtworkView(fileName: cover, seed: playlist.id, cornerRadius: 0, maxPixel: 600)
                } else if tracks.count >= 4 {
                    let half = side / 2
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            ArtworkView(track: tracks[0], cornerRadius: 0).frame(width: half, height: half)
                            ArtworkView(track: tracks[1], cornerRadius: 0).frame(width: half, height: half)
                        }
                        HStack(spacing: 0) {
                            ArtworkView(track: tracks[2], cornerRadius: 0).frame(width: half, height: half)
                            ArtworkView(track: tracks[3], cornerRadius: 0).frame(width: half, height: half)
                        }
                    }
                } else if let first = tracks.first {
                    ArtworkView(track: first, cornerRadius: 0, maxPixel: 600)
                } else {
                    ZStack {
                        LinearGradient(colors: [Theme.accentDeep, Theme.surfaceElevated],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "music.note.list")
                            .font(.system(size: side * 0.32, weight: .semibold))
                            .foregroundStyle(Theme.accentPale.opacity(0.9))
                    }
                }
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
