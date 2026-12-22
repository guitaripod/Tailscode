#if canImport(AVFoundation) && os(iOS)
    import AVFoundation
    import Foundation

    /// The phone's shared audio session for the length of a call: play and record in voice chat mode,
    /// with Bluetooth hands-free allowed and the loudspeaker as the default when nothing else is
    /// attached. It tells the call when something else takes the audio away and when the route moves.
    public final class AppleVoiceAudioSession: @unchecked Sendable {
        private var observers: [NSObjectProtocol] = []

        var isActive: Bool { !observers.isEmpty }

        func activate(
            onInterruptionBegan: @escaping @Sendable () -> Void, onRouteChange: @escaping @Sendable () -> Void
        ) throws {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP, .defaultToSpeaker])
            try session.setActive(true)
            let center = NotificationCenter.default
            observers = [
                center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: nil) {
                    note in
                    let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    if raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .began { onInterruptionBegan() }
                },
                center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: nil) { _ in
                    onRouteChange()
                },
            ]
        }

        func deactivate() {
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers = []
            Self.rest()
        }

        /// Sets the session up to be heard beside what other apps play. One that is still active, if
        /// only from a silent clip, goes through its new category before it is told to mix and stops
        /// them for that moment (measured on an iPhone XS), so it is let go of first. One that has the
        /// sound for itself has nobody left to stop, and letting go of it would end what this app plays.
        public static func join(
            _ category: AVAudioSession.Category, mode: AVAudioSession.Mode = .default,
            options: AVAudioSession.CategoryOptions = .mixWithOthers
        ) throws {
            let session = AVAudioSession.sharedInstance()
            if session.category == .ambient || !session.categoryOptions.isDisjoint(with: besideOthers) {
                try? session.setActive(false)
            }
            try session.setCategory(category, mode: mode, options: options)
        }

        private static let besideOthers: AVAudioSession.CategoryOptions = [
            .mixWithOthers, .duckOthers, .interruptSpokenAudioAndMixWithOthers,
        ]

        /// Gives the sound back once whoever took it is done, and what they took it for with it. A
        /// session left on play and record keeps turning other apps down, or a headset to its poorer
        /// hands-free sound, for every silent clip the app plays after that, and one left on
        /// playback stops them.
        public static func rest() {
            let session = AVAudioSession.sharedInstance()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            try? session.setCategory(.ambient)
        }
    }
#endif
