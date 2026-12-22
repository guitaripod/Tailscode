import AVFoundation
import MidgarCore
import TailscodeCore
import UIKit

/// Plays the sound of power rising (`PowerSoundCue`), made on the device the first time it is wanted
/// and kept in memory. A moment carries a cue only when the person has turned the sounds on, and in a
/// chat it plays under their music and is silenced by the ring switch; one asked for in Settings is
/// heard whatever the switch says, because the person just asked to hear it. Nothing plays while the
/// microphone is open, none in a chat while a song or a video of this app is on, and a climb that
/// arrives while a sound still rings cuts it short for its own.
@MainActor
final class AuraSpeaker {
    static let shared = AuraSpeaker()

    private var player: AVAudioPlayer?
    private var asked = 0
    private var memoryWatch: NSObjectProtocol?

    private init() {
        memoryWatch = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in PowerSoundBank.shared.empty() }
    }

    /// A moment's own sound in a chat; one that makes none leaves whatever is playing alone.
    func play(_ cue: PowerSoundCue?) {
        guard let cue, cue.gain > 0 else { return }
        sound(cue, asked: false)
    }

    /// A sound asked for in Settings.
    func audition(_ cue: PowerSoundCue) { sound(cue, asked: true) }

    func stop() {
        asked += 1
        player?.setVolume(0, fadeDuration: 0.06)
        let fading = player
        player = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { fading?.stop() }
    }

    /// Makes every clip ahead of the first climb, off the interface's thread, when the sounds are
    /// on.
    func warmIfOn() {
        guard Power.current.isOn(.sound) else { return }
        Self.warm(priority: .utility)
    }

    /// Makes every clip off the interface's thread and logs what it took.
    nonisolated static func warm(priority: TaskPriority) {
        Task.detached(priority: priority) {
            let (made, seconds) = PowerSoundBank.shared.warm()
            guard made > 0 else { return }
            MidgarLog.info(
                "aura sounds: \(made) made in \(Int(seconds * 1000)) ms",
                category: .performance)
        }
    }

    /// Starts `cue`'s clip so it keeps time with the moment it belongs to: a clip still being made
    /// when it is wanted starts as far in as the moment has gone, so the blow is still heard on the
    /// frame it is seen. The session and the player are made off the interface's thread, since the
    /// first touch of the audio session costs more than a frame and lands on the climb's first.
    private func sound(_ cue: PowerSoundCue, asked isAsked: Bool) {
        stop()
        asked += 1
        let ticket = asked
        let wanted = CACurrentMediaTime()
        Task.detached(priority: .userInitiated) {
            guard let wav = PowerSoundBank.shared.clip(cue)?.wav(), ClipAudio.makeWay(asked: isAsked),
                let ready = Self.prepare(wav, gain: cue.gain)
            else { return }
            await MainActor.run {
                guard ticket == self.asked else { return }
                self.start(ready.player, of: cue, from: cue.start + CACurrentMediaTime() - wanted)
            }
        }
    }

    /// A player made on one thread and started on another, which AVAudioPlayer allows.
    private final class Prepared: @unchecked Sendable {
        let player: AVAudioPlayer
        init(_ player: AVAudioPlayer) { self.player = player }
    }

    private nonisolated static func prepare(_ wav: Data, gain: Double) -> Prepared? {
        do {
            let made = try AVAudioPlayer(data: wav)
            made.volume = Float(gain)
            made.prepareToPlay()
            return Prepared(made)
        } catch {
            MidgarLog.error("aura sound refused: \(error)", category: .ui)
            return nil
        }
    }

    private func start(_ made: AVAudioPlayer, of cue: PowerSoundCue, from start: Double) {
        guard start < made.duration - 0.05 else { return }
        made.currentTime = max(0, start)
        if start > 0 { made.volume = 0 }
        made.play()
        if start > 0 { made.setVolume(Float(cue.gain), fadeDuration: 0.01) }
        player = made
        MidgarLog.info(
            "aura sound \(cue.tier) from \(String(format: "%.2f", start))s at gain \(String(format: "%.2f", cue.gain))",
            category: .ui)
    }
}
