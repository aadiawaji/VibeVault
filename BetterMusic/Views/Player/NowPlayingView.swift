import AVKit
import SwiftData
import SwiftUI

/// The full-screen player.
struct NowPlayingView: View {
    @Environment(PlayerController.self) private var player
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var tint: Color = Theme.accentDeep
    @State private var dismissOffset: CGFloat = 0
    @State private var artworkDrag: CGFloat = 0
    @State private var showQueue = false

    var body: some View {
        GeometryReader { geo in
            let artSide = max(0, min(geo.size.width - 48, geo.size.height * 0.44, geo.size.height - 402))
            ZStack {
                background

                if let track = player.currentTrack {
                    VStack(spacing: 0) {
                        topBar(track: track)
                            .padding(.top, 8)

                        Spacer(minLength: 12)

                        artwork(track: track, side: artSide)

                        Spacer(minLength: 20)

                        titleRow(track: track)
                            .padding(.bottom, 18)

                        ScrubberView()
                            .padding(.bottom, 14)

                        TransportControls()
                            .padding(.bottom, 22)

                        bottomBar
                            .padding(.bottom, 10)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, geo.safeAreaInsets.top > 0 ? 0 : 12)
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "waveform")
                            .font(.system(size: 44))
                            .foregroundStyle(Theme.accentSoft)
                        Text("Nothing playing")
                            .font(.musicDisplay(20))
                            .foregroundStyle(.white)
                        Button("Close") { dismiss() }
                            .buttonStyle(SecondaryButtonStyle())
                            .frame(width: 160)
                    }
                }
            }
        }
        .offset(y: dismissOffset)
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onChanged { value in
                    guard value.translation.height > 0,
                          abs(value.translation.height) > abs(value.translation.width) else { return }
                    dismissOffset = value.translation.height
                }
                .onEnded { value in
                    if value.translation.height > 140 || value.predictedEndTranslation.height > 380 {
                        dismiss()
                    } else {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { dismissOffset = 0 }
                    }
                }
        )
        .sheet(isPresented: $showQueue) {
            QueueView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
        }
        .task(id: trackTintKey) {
            guard let track = player.currentTrack else { return }
            let color = await ArtworkTint.color(for: track)
            withAnimation(.easeInOut(duration: 0.8)) { tint = color }
        }
        .statusBarHidden(false)
        .preferredColorScheme(.dark)
    }

    private var trackTintKey: String {
        guard let track = player.currentTrack else { return "none" }
        return "\(track.id)-\(track.artworkFileName ?? "")"
    }

    // MARK: Pieces

    private var background: some View {
        ZStack {
            Theme.background
            LinearGradient(colors: [tint, tint.opacity(0.55), Theme.background],
                           startPoint: .top, endPoint: .bottom)
            if let track = player.currentTrack {
                ArtworkView(track: track, cornerRadius: 0, maxPixel: 200)
                    .blur(radius: 70)
                    .opacity(0.45)
                    .scaleEffect(1.4)
                    .allowsHitTesting(false)
                    .id(track.id)
            }
            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.35), .black.opacity(0.85)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: player.currentTrack?.id)
    }

    private func topBar(track: Track) -> some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close player")
            Spacer()
            VStack(spacing: 2) {
                Text("NOW PLAYING")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.5)
                    .foregroundStyle(.white.opacity(0.6))
                Text(track.source.label)
                    .font(.system(.footnote, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white)
            }
            Spacer()
            Menu {
                TrackActions(track: track)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More actions")
        }
    }

    private func artwork(track: Track, side: CGFloat) -> some View {
        ArtworkView(track: track, cornerRadius: 18, maxPixel: 1000)
            .frame(width: side, height: side)
            .shadow(color: .black.opacity(0.55), radius: 30, y: 18)
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.10)))
            .scaleEffect(player.isPlaying ? 1 : 0.92)
            .animation(.spring(response: 0.45, dampingFraction: 0.72), value: player.isPlaying)
            .offset(x: artworkDrag)
            .rotationEffect(.degrees(Double(artworkDrag) / 40))
            .id(track.id)
            .transition(.asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity),
                                    removal: .opacity))
            .gesture(
                DragGesture(minimumDistance: 15)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        artworkDrag = value.translation.width
                    }
                    .onEnded { value in
                        let dx = value.translation.width
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { artworkDrag = 0 }
                        if dx < -80 { player.next() } else if dx > 80 { player.previous() }
                    }
            )
            .onTapGesture(count: 2) {
                if !track.isFavorite { LibraryStore.toggleFavorite(track, context: modelContext) }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: track.id)
    }

    private func titleRow(track: Track) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                MarqueeText(text: track.title, font: .musicDisplay(24))
                    .frame(height: 30)
                Text(track.displayCreator)
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                LibraryStore.toggleFavorite(track, context: modelContext)
            } label: {
                Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(track.isFavorite ? Theme.accentPale : .white.opacity(0.85))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.8))
            .accessibilityLabel(track.isFavorite ? "Unlike" : "Like")
            .sensoryFeedback(.impact(weight: .medium), trigger: track.isFavorite)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            SleepTimerMenu()
                .frame(maxWidth: .infinity)
            AirPlayButton()
                .frame(width: 44, height: 44)
            Button { showQueue = true } label: {
                HStack(spacing: 7) {
                    Image(systemName: "list.bullet")
                    Text("Queue")
                }
                .foregroundStyle(.white.opacity(0.88))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(.white.opacity(0.09), in: Capsule())
            }
        }
        .font(.system(.subheadline, design: .rounded, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

// MARK: - Scrubber

struct ScrubberView: View {
    @Environment(PlayerController.self) private var player
    @State private var dragValue: Double?

    var body: some View {
        let duration = max(player.duration, 0.01)
        let value = min(dragValue ?? player.currentTime, duration)
        let isDragging = dragValue != nil

        VStack(spacing: 8) {
            GeometryReader { geo in
                let width = geo.size.width
                let fraction = value / duration
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.18))
                        .frame(height: isDragging ? 8 : 5)
                    Capsule()
                        .fill(.white)
                        .frame(width: max(0, width * fraction), height: isDragging ? 8 : 5)
                    Circle()
                        .fill(.white)
                        .frame(width: isDragging ? 18 : 11, height: isDragging ? 18 : 11)
                        .shadow(color: .black.opacity(0.3), radius: 3)
                        .offset(x: max(0, min(width, width * fraction)) - (isDragging ? 9 : 5.5))
                }
                .frame(height: 22)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            let f = min(max(0, g.location.x / max(width, 1)), 1)
                            dragValue = f * duration
                        }
                        .onEnded { _ in
                            if let target = dragValue { player.seek(to: target) }
                            dragValue = nil
                        }
                )
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isDragging)
            }
            .frame(height: 22)

            HStack {
                Text(value.mmss)
                Spacer()
                Text("-" + max(0, duration - value).mmss)
            }
            .font(.system(.caption, design: .rounded).weight(.medium))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(isDragging ? 0.95 : 0.6))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(value.mmss) of \(duration.mmss)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: player.seek(to: min(duration, value + 5))
            case .decrement: player.seek(to: max(0, value - 5))
            @unknown default: break
            }
        }
        .sensoryFeedback(.selection, trigger: isDragging)
    }
}

// MARK: - Transport

struct TransportControls: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        HStack {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(player.isShuffled ? Theme.accentPale : .white.opacity(0.6))
                    .frame(width: 44, height: 44)
                    .overlay(alignment: .bottom) { activeDot(player.isShuffled) }
            }
            .accessibilityLabel("Shuffle")
            .accessibilityValue(player.isShuffled ? "On" : "Off")
            .sensoryFeedback(.selection, trigger: player.isShuffled)

            Spacer()

            Button { player.previous() } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
            }
            .accessibilityLabel("Previous sound")

            Spacer()

            Button { player.togglePlayPause() } label: {
                ZStack {
                    Circle()
                        .fill(.white)
                        .frame(width: 78, height: 78)
                        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(Color.black)
                        .offset(x: player.isPlaying ? 0 : 2)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            .sensoryFeedback(.impact(weight: .medium), trigger: player.isPlaying)

            Spacer()

            Button { player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
            }
            .accessibilityLabel("Next sound")

            Spacer()

            Button { player.cycleRepeatMode() } label: {
                Image(systemName: player.repeatMode.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.6) : Theme.accentPale)
                    .frame(width: 44, height: 44)
                    .overlay(alignment: .bottom) { activeDot(player.repeatMode != .off) }
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(player.repeatMode.label)
            .sensoryFeedback(.selection, trigger: player.repeatMode)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.88))
    }

    @ViewBuilder
    private func activeDot(_ active: Bool) -> some View {
        Circle()
            .fill(Theme.accentPale)
            .frame(width: 4, height: 4)
            .opacity(active ? 1 : 0)
            .offset(y: 2)
    }
}

// MARK: - Sleep timer

struct SleepTimerMenu: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        Menu {
            if player.isSleepTimerActive {
                Button(role: .destructive) { player.cancelSleepTimer() } label: {
                    Label("Turn Off Timer", systemImage: "xmark.circle")
                }
                Divider()
            }
            ForEach([5, 15, 30, 45, 60, 90], id: \.self) { minutes in
                Button("\(minutes) minutes") { player.setSleepTimer(minutes: minutes) }
            }
            Button("End of current sound") { player.setSleepAtEndOfTrack() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: player.isSleepTimerActive ? "moon.zzz.fill" : "moon.zzz")
                    .font(.system(size: 16, weight: .semibold))
                if let end = player.sleepTimerEnd {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(max(0, end.timeIntervalSince(context.date)).mmss)
                            .font(.system(.caption, design: .rounded).weight(.bold))
                            .monospacedDigit()
                    }
                } else if player.sleepAtEndOfTrack {
                    Text("End of sound")
                        .font(.system(.caption, design: .rounded).weight(.bold))
                } else {
                    Text("Sleep timer")
                }
            }
            .foregroundStyle(player.isSleepTimerActive ? Theme.accentPale : .white.opacity(0.85))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(player.isSleepTimerActive ? Theme.accent.opacity(0.24) : .white.opacity(0.09),
                        in: Capsule())
        }
    }
}

// MARK: - AirPlay

/// The system route picker: AirPods, Bluetooth speakers, AirPlay, CarPlay.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor.white.withAlphaComponent(0.85)
        view.activeTintColor = UIColor(Theme.accentPale)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: - Marquee title

/// Scrolls the title slowly when it's too long to fit.
struct MarqueeText: View {
    let text: String
    let font: Font

    private static let fadeStops: [Gradient.Stop] = [
        Gradient.Stop(color: .clear, location: 0),
        Gradient.Stop(color: .black, location: 0.03),
        Gradient.Stop(color: .black, location: 0.92),
        Gradient.Stop(color: .clear, location: 1)
    ]
    private static let solidStops: [Gradient.Stop] = [
        Gradient.Stop(color: .black, location: 0),
        Gradient.Stop(color: .black, location: 1)
    ]

    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var animate = false

    var body: some View {
        GeometryReader { geo in
            let overflow = textWidth - geo.size.width
            ZStack(alignment: .leading) {
                Text(text)
                    .font(font)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .background(
                        GeometryReader { textGeo in
                            Color.clear
                                .onAppear { textWidth = textGeo.size.width }
                                .onChange(of: text) { _, _ in textWidth = textGeo.size.width }
                        }
                    )
                    .offset(x: overflow > 0 && animate ? -overflow - 16 : 0)
                    .animation(
                        overflow > 0
                            ? .linear(duration: Double(overflow) / 28).delay(2).repeatForever(autoreverses: true)
                            : .default,
                        value: animate
                    )
            }
            .frame(width: geo.size.width, alignment: .leading)
            .clipped()
            .mask(
                LinearGradient(stops: overflow > 0 ? Self.fadeStops : Self.solidStops,
                               startPoint: .leading, endPoint: .trailing)
            )
            .onAppear { containerWidth = geo.size.width }
        }
        .id(text)
        .onAppear {
            animate = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { animate = true }
        }
    }
}
