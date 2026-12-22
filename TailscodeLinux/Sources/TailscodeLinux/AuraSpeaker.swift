import Dispatch
import Foundation
import TailscodeCore

/// Plays the sound of power rising (`PowerSoundCue`) through PulseAudio, which PipeWire answers too:
/// made the first time it is wanted and kept in memory, written to a stream of its own at the
/// clip's rate in short pieces so a climb that arrives while one still rings cuts it short for its
/// own. A moment carries a cue only when the person has turned the sounds on; in Settings one is
/// asked for whatever they have. A build without libpulse stays silent.
final class AuraSpeaker: @unchecked Sendable {
    static let shared = AuraSpeaker()

    private let queue = DispatchQueue(label: "tailscode.aura.sound", qos: .userInteractive)
    private let lock = NSLock()
    private var generation = 0

    private static var now: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000 }

    func stop() {
        lock.withLock { generation += 1 }
    }

    /// Makes every clip ahead of the first climb, off the GTK thread, when the sounds are on.
    func warmIfOn() {
        guard Power.current.isOn(.sound) else { return }
        DispatchQueue.global(qos: .utility).async { Self.warm() }
    }

    /// Makes every clip on the calling thread, never the GTK one, and logs what it took.
    static func warm() {
        let (made, seconds) = PowerSoundBank.shared.warm()
        guard made > 0 else { return }
        AppLog.write(.ui, "aura sounds: \(made) made in \(Int(seconds * 1000)) ms")
    }

    /// Opens a stream and writes `cue`'s clip to it in pieces of a fiftieth of a second, from as far
    /// in as the moment has gone by the time the clip is made, until it ends or another is asked for;
    /// a moment that makes no sound leaves whatever is playing alone.
    func play(_ cue: PowerSoundCue?) {
        guard let cue, cue.gain > 0, PulseVoiceIO.isAvailable else { return }
        let mine: Int = lock.withLock {
            generation += 1
            return generation
        }
        let wanted = Self.now
        queue.async { [self] in
            guard let clip = PowerSoundBank.shared.clip(cue), current(mine) else { return }
            let offset = cue.start + Self.now - wanted
            guard offset < clip.duration - 0.05 else { return }
            let pcm = clip.pcm(gain: cue.gain, from: offset)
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
