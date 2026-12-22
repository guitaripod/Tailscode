import AVFoundation
import MidgarCore
import TailscodeCore
import UIKit

/// Plays a transformation's sound (`AuraSound`), made on the device the first time a form is
/// wanted and kept in memory. In a chat it plays only when the person has turned the sounds on,
/// under their music and silenced by the ring switch; an audition in Settings is heard whatever the
/// switch says, because the person just asked to hear it. Nothing plays while the microphone is
/// open, and a climb that arrives while a sound still rings cuts it short for its own.
@MainActor
final class AuraSpeaker {
    static let shared = AuraSpeaker()

    private var player: AVAudioPlayer?
    private var asked = 0
    private var memoryWatch: NSObjectProtocol?

    private init() {
        memoryWatch = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in AuraSoundBank.shared.empty() }
    }

    /// The sound of `move` in a chat, when the person has turned the sounds on.
    func play(_ move: AuraTransformation) {
        let setting = AppPreferences.auraSound
        guard setting.enabled, setting.gain > 0 else { return }
        sound(move.form, from: 0, gain: setting.gain, category: .ambient)
    }

    /// The same for a picked level, joined far enough into its form's sound for the blow to be
    /// heard as the box and the window take it.
    func play(_ shift: AuraShift) {
        let setting = AppPreferences.auraSound
        guard setting.enabled, setting.gain > 0, let start = shift.soundStart else { return }
        sound(shift.form, from: start, gain: setting.gain, category: .ambient)
    }

    /// `form`'s sound from `start` seconds at `volume`, asked for in Settings.
    func audition(_ form: AuraForm, from start: Double = 0, volume: Double) {
        sound(form, from: start, gain: AuraSound.gain(volume: volume), category: .playback)
    }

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
        guard AppPreferences.auraSound.enabled else { return }
        Self.warm(priority: .utility)
    }

    /// Makes every clip off the interface's thread and logs what it took.
    nonisolated static func warm(priority: TaskPriority) {
        Task.detached(priority: priority) {
            let (made, seconds) = AuraSoundBank.shared.warm()
            guard made > 0 else { return }
            MidgarLog.info(
                "aura sounds: \(made) made in \(Int(seconds * 1000)) ms",
                category: .performance)
        }
    }

    /// Starts `form`'s clip so it keeps time with the moment it belongs to: a clip still being made
    /// when it is wanted starts as far in as the moment has gone, so the blow is still heard on the
    /// frame it is seen. The session and the player are made off the interface's thread, since the
    /// first touch of the audio session costs more than a frame and lands on the climb's first.
    private func sound(_ form: AuraForm, from start: Double, gain: Double, category: AVAudioSession.Category) {
        stop()
        asked += 1
        let ticket = asked
        let wanted = CACurrentMediaTime()
        Task.detached(priority: .userInitiated) {
            guard Self.microphoneIsFree, let wav = AuraSoundBank.shared.clip(form)?.wav(),
                let ready = Self.prepare(wav, gain: gain, category: category)
            else { return }
            await MainActor.run {
                guard ticket == self.asked else { return }
                self.start(ready.player, of: form, from: start + CACurrentMediaTime() - wanted, gain: gain)
            }
        }
    }

    /// A player made on one thread and started on another, which AVAudioPlayer allows.
    private final class Prepared: @unchecked Sendable {
        let player: AVAudioPlayer
        init(_ player: AVAudioPlayer) { self.player = player }
    }

    private nonisolated static func prepare(
        _ wav: Data, gain: Double, category: AVAudioSession.Category
    ) -> Prepared? {
        do {
            let session = AVAudioSession.sharedInstance()
            if session.category != category || !session.categoryOptions.contains(.mixWithOthers) {
                try session.setCategory(category, mode: .default, options: [.mixWithOthers])
            }
            let made = try AVAudioPlayer(data: wav)
            made.volume = Float(gain)
            made.prepareToPlay()
            return Prepared(made)
        } catch {
            MidgarLog.error("aura sound refused: \(error)", category: .ui)
            return nil
        }
    }

    private func start(_ made: AVAudioPlayer, of form: AuraForm, from start: Double, gain: Double) {
        guard start < made.duration - 0.05 else { return }
        made.currentTime = max(0, start)
        if start > 0 { made.volume = 0 }
        made.play()
        if start > 0 { made.setVolume(Float(gain), fadeDuration: 0.01) }
        player = made
        MidgarLog.info(
            "aura sound \(form) from \(String(format: "%.2f", start))s at gain \(String(format: "%.2f", gain))",
            category: .ui)
    }

    /// Whether nothing is listening: a dictation or a call holds a recording category, and a sound
    /// played then would be heard by the microphone.
    private nonisolated static var microphoneIsFree: Bool {
        let category = AVAudioSession.sharedInstance().category
        return category != .playAndRecord && category != .record
    }
}
