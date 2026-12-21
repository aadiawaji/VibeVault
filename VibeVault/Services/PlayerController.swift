import AVFoundation
import Foundation
import Observation
import SwiftData
import SwiftUI

enum RepeatMode: String, Codable {
    case off, all, one

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var symbol: String { self == .one ? "repeat.1" : "repeat" }

    var label: String {
        switch self {
        case .off: return "Repeat off"
        case .all: return "Repeat all"
        case .one: return "Repeat one"
        }
    }
}

/// The audio engine: one AVPlayer, a queue with shuffle and repeat, sleep timer,
/// trimming, lock-screen integration, and restoring the queue after a relaunch.
@MainActor
@Observable
final class PlayerController {

    // MARK: Observable state

    /// The play order (shuffled when shuffle is on).
    private(set) var queue: [Track] = []
    private(set) var currentIndex: Int?
    private(set) var isPlaying = false
    /// Seconds into the (trimmed) track.
    private(set) var currentTime: Double = 0
    private(set) var isShuffled = false
    private(set) var repeatMode: RepeatMode = .off
    private(set) var sleepTimerEnd: Date?
    private(set) var sleepAtEndOfTrack = false
    /// A short message for a toast (missing file etc.).
    var message: String?

    var currentTrack: Track? {
        guard let index = currentIndex, queue.indices.contains(index) else { return nil }
        return queue[index]
    }

    var upNext: [Track] {
        guard let index = currentIndex, index + 1 < queue.count else { return [] }
        return Array(queue[(index + 1)...])
    }

    var duration: Double { currentTrack?.playableDuration ?? 0 }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, currentTime / duration))
    }

    var isSleepTimerActive: Bool { sleepTimerEnd != nil || sleepAtEndOfTrack }

    // MARK: Internals

    private let player = AVPlayer()
    private let context: ModelContext
    private let nowPlaying = NowPlayingService()
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var pendingStartSeek: Double?
    /// The order before shuffling, restored when shuffle is turned off.
    @ObservationIgnored private var originalOrder: [Track] = []
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var sleepTimer: Timer?
    @ObservationIgnored private var endHandledForCurrentItem = false
    @ObservationIgnored private var pendingPlayRecord = false
    @ObservationIgnored private var wasPlayingBeforeInterruption = false
    @ObservationIgnored private var lastStateSave = Date.distantPast
    @ObservationIgnored private var isSeeking = false

    private static let stateKey = "vv.playerState.v1"

    init(context: ModelContext) {
        self.context = context
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = false

        let session = AudioSessionManager.shared
        session.configure()
        session.onInterruptionBegan = { [weak self] in
            guard let self else { return }
            self.wasPlayingBeforeInterruption = self.isPlaying
            self.isPlaying = false
            self.refreshNowPlaying()
        }
        session.onInterruptionEnded = { [weak self] shouldResume in
            guard let self else { return }
            if shouldResume && self.wasPlayingBeforeInterruption { self.play() }
            self.wasPlayingBeforeInterruption = false
        }
        session.onOutputDeviceLost = { [weak self] in
            self?.pause()
        }

        nowPlaying.attach(to: self)
        addTimeObserver()
        restoreState()
    }

    // MARK: Starting playback

    /// Plays `tracks` starting at `index`. `shuffle` overrides the current shuffle setting.
    func play(_ tracks: [Track], startingAt index: Int = 0, shuffle: Bool? = nil) {
        guard !tracks.isEmpty else { return }
        let start = min(max(0, index), tracks.count - 1)
        let shouldShuffle = shuffle ?? isShuffled
        originalOrder = tracks
        isShuffled = shouldShuffle

        if shouldShuffle {
            var rest = tracks
            let first = rest.remove(at: start)
            rest.shuffle()
            queue = [first] + rest
            currentIndex = 0
        } else {
            queue = tracks
            currentIndex = start
        }
        loadCurrent(autoplay: true)
    }

    /// Plays the tracks in a random order.
    func shufflePlay(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        play(tracks, startingAt: Int.random(in: tracks.indices), shuffle: true)
    }

    /// Taps a track inside a list: plays that list from that track.
    func play(_ track: Track, in list: [Track]) {
        let index = list.firstIndex(where: { $0.id == track.id }) ?? 0
        play(list.isEmpty ? [track] : list, startingAt: index)
    }

    // MARK: Transport

    func play() {
        guard currentTrack != nil else { return }
        AudioSessionManager.shared.activate()
        if player.currentItem == nil {
            loadCurrent(autoplay: true)
            return
        }
        if endHandledForCurrentItem {
            // Finished earlier: start this track again.
            endHandledForCurrentItem = false
            seekInternal(to: 0)
        }
        player.play()
        isPlaying = true
        if pendingPlayRecord, let track = currentTrack {
            pendingPlayRecord = false
            recordPlay(track)
        }
        refreshNowPlaying()
    }

    func pause() {
        player.pause()
        isPlaying = false
        refreshNowPlaying()
        saveState()
    }

    func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    func next() {
        guard let index = currentIndex, !queue.isEmpty else { return }
        let keepPlaying = isPlaying
        if index + 1 < queue.count {
            currentIndex = index + 1
        } else {
            // Wrap to the start. Only keep playing if repeat is on.
            currentIndex = 0
            loadCurrent(autoplay: keepPlaying && repeatMode != .off)
            return
        }
        loadCurrent(autoplay: keepPlaying)
    }

    func previous() {
        guard let index = currentIndex, !queue.isEmpty else { return }
        // Same as most players: more than 3 seconds in goes back to the start of this track.
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        let keepPlaying = isPlaying
        if index > 0 {
            currentIndex = index - 1
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
        } else {
            seek(to: 0)
            return
        }
        loadCurrent(autoplay: keepPlaying)
    }

    /// Seeks to `seconds` into the trimmed track.
    func seek(to seconds: Double) {
        guard let track = currentTrack else { return }
        let clamped = min(max(0, seconds), max(0, track.playableDuration - 0.25))
        currentTime = clamped
        endHandledForCurrentItem = false
        seekInternal(to: clamped)
        refreshNowPlaying()
    }

    func skip(by delta: Double) {
        seek(to: currentTime + delta)
    }

    func toggleShuffle() {
        guard let current = currentTrack else {
            isShuffled.toggle()
            saveState()
            return
        }
        if isShuffled {
            queue = originalOrder
            currentIndex = originalOrder.firstIndex(where: { $0 === current }) ?? originalOrder.firstIndex(where: { $0.id == current.id }) ?? 0
        } else {
            var rest = originalOrder
            if let i = rest.firstIndex(where: { $0 === current }) { rest.remove(at: i) }
            rest.shuffle()
            queue = [current] + rest
            currentIndex = 0
        }
        isShuffled.toggle()
        saveState()
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next
        saveState()
    }

    // MARK: Queue editing

    func playNext(_ track: Track) {
        guard let index = currentIndex, currentTrack != nil else {
            play([track])
            return
        }
        queue.insert(track, at: index + 1)
        if let current = currentTrack, let originalIndex = originalOrder.firstIndex(where: { $0 === current }) {
            originalOrder.insert(track, at: originalIndex + 1)
        } else {
            originalOrder.append(track)
        }
        message = "Playing “\(track.title)” next"
        saveState()
    }

    func addToQueue(_ track: Track) {
        guard currentTrack != nil else {
            play([track])
            return
        }
        queue.append(track)
        originalOrder.append(track)
        message = "Added “\(track.title)” to the queue"
        saveState()
    }

    /// Reorders the Up Next list (offsets are relative to `upNext`).
    func moveUpNext(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard let index = currentIndex else { return }
        var upcoming = upNext
        upcoming.move(fromOffsets: source, toOffset: destination)
        queue = Array(queue[...index]) + upcoming
        if !isShuffled { originalOrder = queue }
        saveState()
    }

    /// Removes items from Up Next (offsets are relative to `upNext`).
    func removeUpNext(atOffsets offsets: IndexSet) {
        guard let index = currentIndex else { return }
        let base = index + 1
        let removed = offsets.map { queue[base + $0] }
        for position in offsets.sorted(by: >) { queue.remove(at: base + position) }
        for track in removed {
            if let i = originalOrder.firstIndex(where: { $0 === track }) { originalOrder.remove(at: i) }
        }
        saveState()
    }

    /// Jumps to an item in Up Next (offset is relative to `upNext`).
    func playFromUpNext(offset: Int) {
        guard let index = currentIndex else { return }
        let target = index + 1 + offset
        guard queue.indices.contains(target) else { return }
        currentIndex = target
        loadCurrent(autoplay: true)
    }

    func clearUpNext() {
        guard let index = currentIndex else { return }
        let kept = queue[...index]
        let keptSet = Set(kept.map { ObjectIdentifier($0) })
        queue = Array(kept)
        originalOrder = originalOrder.filter { keptSet.contains(ObjectIdentifier($0)) }
        saveState()
    }

    /// Removes deleted tracks from the queue. If the current track is deleted, the next one is loaded instead.
    func removeFromQueue(trackIDs ids: Set<UUID>) {
        guard queue.contains(where: { ids.contains($0.id) }) else {
            originalOrder.removeAll { ids.contains($0.id) }
            return
        }
        let wasPlaying = isPlaying
        let oldIndex = currentIndex ?? 0
        let currentRemoved = currentTrack.map { ids.contains($0.id) } ?? false
        let removedBefore = queue.prefix(oldIndex).filter { ids.contains($0.id) }.count

        queue.removeAll { ids.contains($0.id) }
        originalOrder.removeAll { ids.contains($0.id) }

        if queue.isEmpty {
            stop()
            return
        }
        let newIndex = min(max(0, oldIndex - removedBefore), queue.count - 1)
        currentIndex = newIndex
        if currentRemoved {
            loadCurrent(autoplay: wasPlaying)
        } else {
            saveState()
        }
    }

    /// Stops playback and clears everything.
    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        removeEndObserver()
        queue = []
        originalOrder = []
        currentIndex = nil
        isPlaying = false
        currentTime = 0
        nowPlaying.clear()
        saveState()
    }

    /// Call after editing a track (title, artwork, trim) so the lock screen and the player pick up the change.
    func trackDidChange(_ track: Track) {
        guard track.id == currentTrack?.id else { return }
        if let item = player.currentItem {
            item.forwardPlaybackEndTime = track.trimEnd != nil
                ? CMTime(seconds: track.effectiveEnd, preferredTimescale: 600)
                : .invalid
        }
        if currentTime > track.playableDuration { seek(to: 0) }
        refreshNowPlaying()
    }

    // MARK: Sleep timer

    func setSleepTimer(minutes: Int) {
        cancelSleepTimer()
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepTimerEnd = end
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pause()
                self.sleepTimerEnd = nil
                self.message = "Sleep timer ended"
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        sleepTimer = timer
    }

    func setSleepAtEndOfTrack() {
        cancelSleepTimer()
        sleepAtEndOfTrack = true
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepTimerEnd = nil
        sleepAtEndOfTrack = false
    }

    // MARK: Loading

    /// Plays a sound from `offset` seconds into its trimmed range (used by the trim
    /// editor). The queue is kept, and the preview doesn't count as a play.
    func preview(_ track: Track, from offset: Double) {
        if currentTrack?.id != track.id {
            if let index = currentIndex, currentTrack != nil {
                queue.insert(track, at: index + 1)
                originalOrder.append(track)
                currentIndex = index + 1
            } else {
                queue = [track]
                originalOrder = [track]
                currentIndex = 0
            }
        }
        loadCurrent(autoplay: true, startAt: offset, recordsPlay: false)
    }

    private func loadCurrent(autoplay: Bool, startAt offset: Double = 0, recordsPlay: Bool = true) {
        guard let track = currentTrack else {
            stop()
            return
        }

        guard track.fileExists else {
            message = "“\(track.title)” is missing its audio file and was skipped."
            let id = track.id
            // Skip the broken track without losing the rest of the queue.
            queue.removeAll { $0.id == id }
            originalOrder.removeAll { $0.id == id }
            if queue.isEmpty {
                stop()
            } else {
                currentIndex = min(currentIndex ?? 0, queue.count - 1)
                loadCurrent(autoplay: autoplay)
            }
            return
        }

        let item = AVPlayerItem(url: track.audioURL)
        if track.trimEnd != nil {
            item.forwardPlaybackEndTime = CMTime(seconds: track.effectiveEnd, preferredTimescale: 600)
        }
        observeEnd(of: item)
        endHandledForCurrentItem = false
        player.replaceCurrentItem(with: item)

        let startOffset = min(max(0, offset), max(0, track.playableDuration - 0.5))
        currentTime = startOffset
        let absoluteStart = track.trimStart + startOffset
        statusObservation = nil
        pendingStartSeek = nil
        if absoluteStart > 0.01 {
            // Seeking only works reliably once the item is ready, so wait for that.
            pendingStartSeek = absoluteStart
            statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observed, _ in
                guard observed.status == .readyToPlay else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, let target = self.pendingStartSeek, self.player.currentItem === observed else { return }
                        self.pendingStartSeek = nil
                        self.statusObservation = nil
                        self.isSeeking = true
                        self.player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                                         toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                            DispatchQueue.main.async {
                                MainActor.assumeIsolated { self.isSeeking = false }
                            }
                        }
                    }
                }
            }
        }

        if autoplay {
            AudioSessionManager.shared.activate()
            player.play()
            isPlaying = true
            pendingPlayRecord = false
            if recordsPlay { recordPlay(track) }
        } else {
            player.pause()
            isPlaying = false
            pendingPlayRecord = true
        }
        refreshNowPlaying()
        saveState()
    }

    private func observeEnd(of item: AVPlayerItem) {
        removeEndObserver()
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleTrackEnded() }
        }
    }

    private func removeEndObserver() {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
    }

    private func handleTrackEnded() {
        guard !endHandledForCurrentItem, currentTrack != nil else { return }
        endHandledForCurrentItem = true

        if sleepAtEndOfTrack {
            sleepAtEndOfTrack = false
            isPlaying = false
            player.pause()
            seekInternal(to: 0)
            endHandledForCurrentItem = false
            currentTime = 0
            message = "Sleep timer ended"
            refreshNowPlaying()
            saveState()
            return
        }

        if repeatMode == .one, let track = currentTrack {
            endHandledForCurrentItem = false
            seekInternal(to: 0)
            currentTime = 0
            player.play()
            isPlaying = true
            recordPlay(track)
            refreshNowPlaying()
            return
        }

        guard let index = currentIndex else { return }
        if index + 1 < queue.count {
            currentIndex = index + 1
            loadCurrent(autoplay: true)
        } else if repeatMode == .all {
            currentIndex = 0
            loadCurrent(autoplay: true)
        } else {
            // Reached the end of the queue: stop and rewind this track.
            isPlaying = false
            player.pause()
            currentTime = 0
            seekInternal(to: 0)
            endHandledForCurrentItem = false
            refreshNowPlaying()
            saveState()
        }
    }

    private func seekInternal(to relative: Double) {
        let start = currentTrack?.trimStart ?? 0
        isSeeking = true
        player.seek(to: CMTime(seconds: start + relative, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.isSeeking = false }
            }
        }
    }

    private func addTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
    }

    private func tick(_ time: CMTime) {
        guard let track = currentTrack, !isSeeking else { return }
        let absolute = time.seconds
        guard absolute.isFinite else { return }
        currentTime = min(max(0, absolute - track.trimStart), track.playableDuration)

        // Backup for the trim end, in case the end notification doesn't arrive.
        if isPlaying, track.trimEnd != nil, absolute >= track.effectiveEnd - 0.05 {
            handleTrackEnded()
        }

        if isPlaying, Date().timeIntervalSince(lastStateSave) > 10 {
            saveState()
        }
    }

    private func refreshNowPlaying() {
        nowPlaying.update(track: currentTrack, elapsed: currentTime, duration: duration, isPlaying: isPlaying)
    }

    private func recordPlay(_ track: Track) {
        track.lastPlayedAt = Date()
        track.playCount += 1
        LibraryStore.save(context)
    }

    // MARK: Persistence of playback state

    private struct SavedState: Codable {
        var queue: [UUID]
        var original: [UUID]
        var index: Int?
        var position: Double
        var shuffled: Bool
        var repeatMode: RepeatMode
    }

    func saveState() {
        lastStateSave = Date()
        let state = SavedState(
            queue: queue.map(\.id),
            original: originalOrder.map(\.id),
            index: currentIndex,
            position: currentTime,
            shuffled: isShuffled,
            repeatMode: repeatMode
        )
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: Self.stateKey)
        }
    }

    /// Restores the last queue (paused) after a relaunch.
    private func restoreState() {
        guard let data = UserDefaults.standard.data(forKey: Self.stateKey),
              let state = try? JSONDecoder().decode(SavedState.self, from: data) else { return }
        repeatMode = state.repeatMode
        isShuffled = state.shuffled

        let all = (try? context.fetch(FetchDescriptor<Track>())) ?? []
        let lookup = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let restoredQueue = state.queue.compactMap { lookup[$0] }
        guard !restoredQueue.isEmpty else { return }

        let savedCurrentID = state.index.flatMap { state.queue.indices.contains($0) ? state.queue[$0] : nil }
        queue = restoredQueue
        let original = state.original.compactMap { lookup[$0] }
        originalOrder = original.isEmpty ? restoredQueue : original

        if let savedCurrentID, let index = restoredQueue.firstIndex(where: { $0.id == savedCurrentID }) {
            currentIndex = index
            loadCurrent(autoplay: false, startAt: state.position)
        } else {
            currentIndex = 0
            loadCurrent(autoplay: false)
        }
    }
}
