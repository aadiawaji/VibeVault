import SwiftUI

/// Shows a sound's cover image, or its generated artwork when there's none.
/// Images are decoded off the main thread and cached.
struct ArtworkView: View {
    let fileName: String?
    let seed: UUID
    var cornerRadius: CGFloat = Theme.cornerSmall
    var maxPixel: CGFloat = 400

    @State private var loaded: UIImage?
    @State private var loadedName: String?

    init(fileName: String?, seed: UUID, cornerRadius: CGFloat = Theme.cornerSmall, maxPixel: CGFloat = 400) {
        self.fileName = fileName
        self.seed = seed
        self.cornerRadius = cornerRadius
        self.maxPixel = maxPixel
    }

    init(track: Track, cornerRadius: CGFloat = Theme.cornerSmall, maxPixel: CGFloat = 400) {
        self.init(fileName: track.artworkFileName, seed: track.id, cornerRadius: cornerRadius, maxPixel: maxPixel)
    }

    private var image: UIImage? {
        if let loaded, loadedName == fileName { return loaded }
        return nil
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                GeneratedArtworkView(seed: seed)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: fileName) {
            guard let name = fileName else {
                loaded = nil
                loadedName = nil
                return
            }
            let pixel = maxPixel
            let result = await Task.detached(priority: .userInitiated) {
                ArtworkCache.shared.image(named: name, maxPixel: pixel)
            }.value
            withAnimation(.easeOut(duration: 0.2)) {
                loaded = result
                loadedName = name
            }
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
