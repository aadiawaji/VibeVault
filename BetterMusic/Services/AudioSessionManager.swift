import AVFoundation

/// Configures the audio session for music playback that keeps going when the
/// screen locks, and passes on interruptions (calls, Siri, alarms) and route
/// changes (AirPods removed, Bluetooth disconnected).
@MainActor
final class AudioSessionManager {
    static let shared = AudioSessionManager()

    var onInterruptionBegan: (() -> Void)?
    /// `true` when iOS says it's appropriate to resume (e.g. after a phone call).
    var onInterruptionEnded: ((_ shouldResume: Bool) -> Void)?
    /// Headphones / AirPods were removed or a Bluetooth device disconnected.
    var onOutputDeviceLost: (() -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var configured = false

    private init() {}

    func configure() {
        guard !configured else { return }
        configured = true
        applyCategory()

        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated { self?.handleInterruption(note) }
        })

        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated { self?.handleRouteChange(note) }
        })

        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyCategory() }
        })
    }

    /// `.playback` is what allows audio to continue with the screen locked or
    /// another app in front (together with UIBackgroundModes = audio in Info.plist).
    private func applyCategory() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        } catch {
            print("BetterMusic: failed to set audio session category: \(error)")
        }
    }

    func activate() {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("BetterMusic: failed to activate audio session: \(error)")
        }
    }

    private func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }

        switch type {
        case .began:
            onInterruptionBegan?()
        case .ended:
            var shouldResume = false
            if let rawOptions = info[AVAudioSessionInterruptionOptionKey] as? UInt {
                shouldResume = AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume)
            }
            onInterruptionEnded?(shouldResume)
        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ note: Notification) {
        guard let info = note.userInfo,
              let rawReason = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else { return }
        // Same as Apple Music: pause when the headphones go away, so the
        // speaker doesn't suddenly start playing in the gym.
        if reason == .oldDeviceUnavailable {
            onOutputDeviceLost?()
        }
    }
}
