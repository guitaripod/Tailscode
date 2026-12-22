import AVFoundation
import AppKit
import MidgarCore
import TailscodeCore

/// Plays the sound of power rising (`PowerSoundCue`) on the Mac, made the first time it is wanted and
/// kept in memory. A moment carries a cue only when the person has turned the sounds on, and one asked
/// for in Settings is heard whether or not they are. A climb that arrives while a sound still rings
/// cuts it short for its own.
@MainActor
final class MacAuraSpeaker {
    static let shared = MacAuraSpeaker()

    private var player: AVAudioPlayer?
    private var asked = 0

    /// A moment's own sound in a chat; one that makes none leaves whatever is playing alone.
    func play(_ cue: PowerSoundCue?) {
        guard let cue, cue.gain > 0 else { return }
        sound(cue)
    }

    /// A sound asked for in Settings.
    func audition(_ cue: PowerSoundCue) { sound(cue) }

    func stop() {
        asked += 1
        let fading = player
        player = nil
        fading?.setVolume(0, fadeDuration: 0.06)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { fading?.stop() }
    }

    /// Makes every clip ahead of the first climb, off the main thread, when the sounds are on.
    func warmIfOn() {
        guard Power.current.isOn(.sound) else { return }
        Self.warm(priority: .utility)
    }

    /// Makes every clip off the main thread and logs what it took.
    nonisolated static func warm(priority: TaskPriority) {
        Task.detached(priority: priority) {
            let (made, seconds) = PowerSoundBank.shared.warm()
            guard made > 0 else { return }
            MidgarLog.info("aura sounds: \(made) made in \(Int(seconds * 1000)) ms", category: .ui)
        }
    }

    /// Starts `cue`'s clip in time with its moment: a clip still being made when it is wanted starts
    /// as far in as the moment has gone.
    private func sound(_ cue: PowerSoundCue) {
        stop()
        asked += 1
        let ticket = asked
        let wanted = CACurrentMediaTime()
        Task.detached(priority: .userInitiated) {
            guard let wav = PowerSoundBank.shared.clip(cue)?.wav() else { return }
            await MainActor.run {
                guard ticket == self.asked else { return }
                self.start(wav, from: cue.start + CACurrentMediaTime() - wanted, gain: cue.gain)
            }
        }
    }

    private func start(_ wav: Data, from start: Double, gain: Double) {
        do {
            let made = try AVAudioPlayer(data: wav)
            made.volume = Float(gain)
            made.prepareToPlay()
            guard start < made.duration - 0.05 else { return }
            made.currentTime = max(0, start)
            if start > 0 { made.volume = 0 }
            made.play()
            if start > 0 { made.setVolume(Float(gain), fadeDuration: 0.01) }
            player = made
        } catch {
            MidgarLog.error("aura sound refused: \(error)", category: .ui)
        }
    }
}
