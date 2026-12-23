#if canImport(AVFoundation)
    import AVFoundation
    import CRaidArt
    import Synchronization
    import TailscodeCore

    #if os(iOS)
        import UIKit
    #endif

    /// Where the raid's sound comes out on Apple's systems. It is open for as long as the raid is on
    /// screen and holds an audio engine only while there is something to hear: none when the sound
    /// is off, behind another app, during a call, or while anything here is listening. The mixer keeps
    /// the fight's beat through all of that.
    ///
    /// On the iPhone and the iPad the ring switch silences it, the person's own music is never
    /// stopped, and the score holds its tongue while that plays.
    public final class RaidSpeaker: @unchecked Sendable {
        public let mixer: RaidMixer

        private let queue = DispatchQueue(label: "tailscode.raid.speaker", qos: .userInitiated)
        private let gate = NSLock()
        private var isOpen = false
        private let log: @Sendable (String) -> Void

        private var engine: AVAudioEngine?
        private var isAway = false
        private var isInterrupted = false
        private var watches: [NSObjectProtocol] = []
        private let delay = Delay()

        /// How long after it is due a frame is heard, written when the way out changes and read on
        /// the audio thread.
        private final class Delay: Sendable {
            private let bits = Atomic<UInt64>(0)
            var seconds: Double {
                get { Double(bitPattern: bits.load(ordering: .relaxed)) }
                set { bits.store(newValue.bitPattern, ordering: .relaxed) }
            }
        }

        public init(mixer: RaidMixer = RaidMixer(), log: @escaping @Sendable (String) -> Void = { _ in }) {
            self.mixer = mixer
            self.log = log
            RaidArt.register { name in
                var length = 0
                return tailscode_raid_art(name, &length).map { UnsafeRawBufferPointer(start: $0, count: length) }
            }
        }

        deinit { watches.forEach { NotificationCenter.default.removeObserver($0) } }

        /// Whether it holds a running engine.
        public var isRunning: Bool { queue.sync { engine?.isRunning == true } }

        /// The raid is on screen. The score can be asked for at once; it is heard a moment later.
        public func open(_ setting: RaidSoundSetting) {
            gate.withLock {
                isOpen = true
                mixer.wake()
                mixer.set(setting)
            }
            queue.async { [self] in
                watch()
                isAway = false
                settle()
            }
        }

        /// What the person set changed while the raid is open.
        public func apply(_ setting: RaidSoundSetting) {
            mixer.set(setting)
            queue.async { [self] in settle() }
        }

        /// The raid is closed, and nothing of it is left running.
        public func close() {
            gate.withLock { isOpen = false }
            queue.async { [self] in
                settle()
                gate.withLock { if !isOpen { mixer.rest() } }
            }
        }

        private func settle() {
            #if os(iOS)
                mixer.giveWay(AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint)
            #endif
            let wanted = gate.withLock { isOpen } && !isAway && !isInterrupted && !OpenMicrophone.isOpen && !isOutspoken && mixer.isAudible
            if wanted, engine?.isRunning != true {
                stop()
                start()
            } else if !wanted {
                stop()
            }
        }

        /// Whether a clip or a song of this app's own has the phone's sound for itself. The raid takes
        /// it from none of them, and hears of its end by the session changing back.
        private var isOutspoken: Bool {
            #if os(iOS)
                let session = AVAudioSession.sharedInstance()
                return session.category == .playback && !session.categoryOptions.contains(.mixWithOthers)
            #else
                return false
            #endif
        }

        private func start() {
            do {
                #if os(iOS)
                    let session = AVAudioSession.sharedInstance()
                    if session.category != .ambient { try AppleVoiceAudioSession.join(.ambient, options: []) }
                    try session.setPreferredIOBufferDuration(0.01)
                    try session.setActive(true)
                #endif
                guard let format = AVAudioFormat(standardFormatWithSampleRate: RaidMixer.rate, channels: 2) else { return }
                let made = AVAudioEngine()
                let source = Self.source(mixer, format: format, delay: delay)
                made.attach(source)
                made.connect(source, to: made.mainMixerNode, format: format)
                made.prepare()
                measure(made)
                try made.start()
                measure(made)
                engine = made
                log("raid sound on, heard \(Int(delay.seconds * 1000)) ms after it is due")
            } catch {
                log("raid sound refused: \(error)")
            }
        }

        private func stop() {
            guard let engine else { return }
            engine.stop()
            self.engine = nil
            log("raid sound off")
        }

        private func measure(_ engine: AVAudioEngine) {
            #if os(iOS)
                delay.seconds = max(AVAudioSession.sharedInstance().outputLatency, engine.outputNode.presentationLatency)
            #else
                delay.seconds = engine.outputNode.presentationLatency
            #endif
        }

        /// The node the audio thread draws from. Its block holds only what it needs there and makes one
        /// call into the mixer.
        private static func source(_ mixer: RaidMixer, format: AVAudioFormat, delay: Delay) -> AVAudioSourceNode {
            var base = mach_timebase_info_data_t()
            mach_timebase_info(&base)
            let tick = Double(base.numer) / Double(max(1, base.denom)) / 1e9
            return AVAudioSourceNode(format: format) { _, stamp, count, list in
                let buffers = UnsafeMutableAudioBufferListPointer(list)
                guard buffers.count == 2,
                    let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                    let right = buffers[1].mData?.assumingMemoryBound(to: Float.self)
                else { return kAudioUnitErr_FormatNotSupported }
                let due = stamp.pointee.mFlags.contains(.hostTimeValid)
                    ? Double(stamp.pointee.mHostTime) * tick + delay.seconds : .nan
                mixer.render(left: left, right: right, frames: Int(count), at: due)
                return noErr
            }
        }

        private func on(_ name: Notification.Name, _ act: @escaping @Sendable (RaidSpeaker, Notification) -> Void) {
            watches.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                    nonisolated(unsafe) let note = note
                    self?.queue.async { [weak self] in if let self { act(self, note) } }
                })
        }

        private func watch() {
            guard watches.isEmpty else { return }
            on(RaidSoundSetting.changed) { speaker, note in
                if let setting = RaidSoundSetting(announced: note) { speaker.apply(setting) }
            }
            on(OpenMicrophone.changed) { speaker, _ in speaker.settle() }
            on(.AVAudioEngineConfigurationChange) { speaker, note in
                guard let engine = speaker.engine, note.object as? AVAudioEngine === engine else { return }
                speaker.stop()
                speaker.settle()
            }
            #if os(iOS)
                on(UIApplication.didEnterBackgroundNotification) { speaker, _ in
                    speaker.isAway = true
                    speaker.settle()
                }
                on(UIApplication.willEnterForegroundNotification) { speaker, _ in
                    speaker.isAway = false
                    speaker.isInterrupted = false
                    speaker.settle()
                }
                on(AVAudioSession.interruptionNotification) { speaker, note in
                    let kind = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap { AVAudioSession.InterruptionType(rawValue: $0) }
                    speaker.isInterrupted = kind == .began
                    speaker.settle()
                }
                on(AVAudioSession.silenceSecondaryAudioHintNotification) { speaker, _ in speaker.settle() }
                on(AVAudioSession.routeChangeNotification) { speaker, _ in
                    if let engine = speaker.engine { speaker.measure(engine) }
                    speaker.settle()
                }
                on(AVAudioSession.mediaServicesWereResetNotification) { speaker, _ in
                    speaker.engine = nil
                    speaker.settle()
                }
            #endif
        }
    }
#endif
