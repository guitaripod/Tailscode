import Dispatch
import Foundation
import TailscodeCore

/// Plays a transformation's sound (`AuraSound`) through PulseAudio, which PipeWire answers too:
/// made the first time a form is wanted and kept in memory, written to a stream of its own at the
/// clip's rate in short pieces so a climb that arrives while one still rings cuts it short for its
/// own. In a chat it plays only when the person has turned the sounds on; in Settings whenever a
/// form is auditioned. A build without libpulse stays silent.
final class AuraSpeaker: @unchecked Sendable {
    static let shared = AuraSpeaker()

    private let queue = DispatchQueue(label: "tailscode.aura.sound", qos: .userInteractive)
    private let lock = NSLock()
    private var generation = 0

    private static var now: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000 }

    static var setting: AuraSoundSetting {
        let defaults = UserDefaults.standard
        return AuraSoundSetting(
            enabled: defaults.object(forKey: AuraSoundSetting.enabledKey) as? Bool ?? AuraSoundSetting.standard.enabled,
            volume: defaults.object(forKey: AuraSoundSetting.volumeKey) as? Double ?? AuraSoundSetting.standard.volume)
    }

    static func save(_ setting: AuraSoundSetting) {
        SettingsFile.set(setting.enabled, forKey: AuraSoundSetting.enabledKey)
        SettingsFile.set(setting.volume, forKey: AuraSoundSetting.volumeKey)
    }

    /// The sound of `move` in a chat, when the person has turned the sounds on.
    func play(_ move: AuraTransformation) {
        let setting = Self.setting
        guard setting.gain > 0 else { return }
        sound(move.form, from: 0, gain: setting.gain)
    }

    /// The same for a picked level, joined far enough into its form's sound for the blow to be
    /// heard as the box and the window take it.
    func play(_ shift: AuraShift) {
        let setting = Self.setting
        guard setting.gain > 0, let start = shift.soundStart else { return }
        sound(shift.form, from: start, gain: setting.gain)
    }

    /// `form`'s sound from `start` seconds at `volume`, asked for in Settings.
    func audition(_ form: AuraForm, from start: Double = 0, volume: Double) {
        sound(form, from: start, gain: AuraSound.gain(volume: volume))
    }

    func stop() {
        lock.withLock { generation += 1 }
    }

    /// Makes every clip ahead of the first climb, off the GTK thread, when the sounds are on.
    func warmIfOn() {
        guard Self.setting.enabled else { return }
        DispatchQueue.global(qos: .utility).async { Self.warm() }
    }

    /// Makes every clip on the calling thread, never the GTK one, and logs what it took.
    static func warm() {
        let (made, seconds) = AuraSoundBank.shared.warm()
        guard made > 0 else { return }
        AppLog.write(.ui, "aura sounds: \(made) made in \(Int(seconds * 1000)) ms")
    }

    /// Opens a stream and writes `form`'s clip to it in pieces of a fiftieth of a second, from as far
    /// in as the moment has gone by the time the clip is made, until it ends or another is asked for.
    private func sound(_ form: AuraForm, from start: Double, gain: Double) {
        guard PulseVoiceIO.isAvailable else { return }
        let mine: Int = lock.withLock {
            generation += 1
            return generation
        }
        let wanted = Self.now
        queue.async { [self] in
            guard let clip = AuraSoundBank.shared.clip(form), current(mine) else { return }
            let offset = start + Self.now - wanted
            guard offset < clip.duration - 0.05 else { return }
            let pcm = clip.pcm(gain: gain, from: offset)
            let stream: PulseStream
            do {
                stream = try PulseStream(
                    direction: .playback, device: nil, name: "Transformation", rate: clip.sampleRate, channels: 2,
                    latencyBytes: clip.sampleRate * 4 / 12)
            } catch {
                AppLog.write(.ui, "aura sound refused: \(error)")
                return
            }
            let piece = clip.sampleRate * 4 / 50
            var at = 0
            while at < pcm.count, current(mine) {
                let end = min(pcm.count, at + piece)
                if let failure = stream.write(pcm.subdata(in: at..<end)) {
                    AppLog.write(.ui, "aura sound write failed: \(failure)")
                    break
                }
                at = end
            }
            if current(mine) { stream.drain() } else { stream.flush() }
            stream.free()
        }
    }

    private func current(_ mine: Int) -> Bool {
        lock.withLock { generation == mine }
    }
}
