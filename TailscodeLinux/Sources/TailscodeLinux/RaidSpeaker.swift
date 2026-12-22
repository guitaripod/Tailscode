import CRaidArt
import Foundation
import TailscodeCore

/// Where the raid's sound comes out on Linux: a PulseAudio stream, which PipeWire answers too, kept
/// full by a thread of its own for as long as the raid is open and there is something to hear. The
/// server says how long what is written waits before it is heard, and the mixer's clock keeps time
/// by that. While anything here is listening, a dictation or a call, it is quiet. A build without libpulse stays silent and the fight keeps its beat.
final class RaidSpeaker: @unchecked Sendable {
    let mixer: RaidMixer

    private let gate = NSLock()
    private var isOpen = false
    private var turn = 0
    private var isPlaying = false
    private var watches: [NSObjectProtocol] = []

    /// Frames in one piece of the stream, 10 ms, and how many of those are kept ahead.
    private static let piece = 480
    private static let ahead = 3

    init(mixer: RaidMixer = RaidMixer()) {
        self.mixer = mixer
        RaidArt.register { name in
            var length = 0
            return tailscode_raid_art(name, &length).map { UnsafeRawBufferPointer(start: $0, count: length) }
        }
        watches = [
            NotificationCenter.default.addObserver(forName: RaidSoundSetting.changed, object: nil, queue: nil) { [weak self] note in
                if let setting = RaidSoundSetting(announced: note) { self?.apply(setting) }
            },
            NotificationCenter.default.addObserver(forName: OpenMicrophone.changed, object: nil, queue: nil) { [weak self] _ in
                guard let self else { return }
                gate.withLock { self.settle() }
            },
        ]
    }

    deinit { watches.forEach { NotificationCenter.default.removeObserver($0) } }

    static var setting: RaidSoundSetting {
        let defaults = UserDefaults.standard
        return RaidSoundSetting(reading: defaults.object(forKey:))
    }

    static func save(_ setting: RaidSoundSetting) {
        SettingsFile.set(setting.enabled, forKey: RaidSoundSetting.enabledKey)
        SettingsFile.set(setting.score, forKey: RaidSoundSetting.scoreKey)
        SettingsFile.set(setting.effects, forKey: RaidSoundSetting.effectsKey)
        setting.announce()
    }

    /// Whether a stream is open, or being asked for.
    var isRunning: Bool { gate.withLock { isPlaying } }

    /// The raid is on screen. The score can be asked for at once; it is heard a moment later.
    func open(_ setting: RaidSoundSetting = RaidSpeaker.setting) {
        gate.withLock {
            isOpen = true
            mixer.wake()
            mixer.set(setting)
            settle()
        }
    }

    /// What the person set changed while the raid is open.
    func apply(_ setting: RaidSoundSetting) {
        mixer.set(setting)
        gate.withLock { settle() }
    }

    /// The raid is closed, and nothing of it is left running.
    func close() {
        gate.withLock {
            isOpen = false
            settle()
        }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            gate.withLock { if !isOpen { mixer.rest() } }
        }
    }

    /// A copy that runs on a display of its own for a test is heard only through a sink that was named for it,
    /// so nothing of it comes out of the desk's speakers.
    private static let mayBeHeard = !DesktopGuard.isHarnessed || ProcessInfo.processInfo.environment["PULSE_SINK"] != nil

    /// Starts the thread or lets it end. Called with the gate held.
    private func settle() {
        let wanted = isOpen && Self.mayBeHeard && !OpenMicrophone.isOpen && mixer.isAudible && PulseVoiceIO.isAvailable
        guard wanted != isPlaying else { return }
        isPlaying = wanted
        turn += 1
        guard wanted else { return }
        let mine = turn
        let thread = Thread { [weak self] in self?.play(mine) }
        thread.name = "tailscode.raid.speaker"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private func isCurrent(_ mine: Int) -> Bool { gate.withLock { turn == mine } }

    /// Mixes and writes until it is told to stop. A server that goes away is asked for again every
    /// second, and the beat goes on meanwhile.
    private func play(_ mine: Int) {
        let bytes = Self.piece * 2 * MemoryLayout<Float>.size
        let room = UnsafeMutablePointer<Float>.allocate(capacity: Self.piece * 2)
        room.initialize(repeating: 0, count: Self.piece * 2)
        defer { room.deallocate() }
        var refused: String?
        while isCurrent(mine) {
            let stream: PulseStream
            do {
                stream = try PulseStream(
                    direction: .playback, device: nil, name: "Raid", rate: Int(RaidMixer.rate), channels: 2,
                    latencyBytes: bytes * Self.ahead, pieceBytes: bytes, isFloat: true)
            } catch {
                if refused == nil { AppLog.write(.ui, "raid sound refused: \(error)") }
                refused = "\(error)"
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            refused = nil
            var failure: String?
            var pieces = 0
            while failure == nil, isCurrent(mine) {
                let due = stream.latency.map { RaidClock.hostNow() + $0 } ?? .nan
                mixer.render(into: room, frames: Self.piece, at: due)
                failure = stream.write(UnsafeRawBufferPointer(start: room, count: bytes))
                pieces += 1
                if pieces == 200 { AppLog.write(.ui, "raid sound on, heard \(Int((stream.latency ?? 0) * 1000)) ms after it is mixed") }
            }
            if let failure { AppLog.write(.ui, "raid sound write failed: \(failure)") } else { stream.flush() }
            stream.free()
        }
    }
}
