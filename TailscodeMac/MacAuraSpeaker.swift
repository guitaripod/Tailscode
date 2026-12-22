import AVFoundation
import AppKit
import MidgarCore
import TailscodeCore

/// Plays a transformation's sound (`AuraSound`) on the Mac, made the first time a form is wanted
/// and kept in memory: in a chat only when the person has turned the sounds on, in Settings
/// whenever a form is auditioned. A climb that arrives while a sound still rings cuts it short for
/// its own.
@MainActor
final class MacAuraSpeaker {
    static let shared = MacAuraSpeaker()

    private var player: AVAudioPlayer?
    private var asked = 0

    static var setting: AuraSoundSetting {
        get {
            let defaults = UserDefaults.standard
            return AuraSoundSetting(
                enabled: defaults.object(forKey: AuraSoundSetting.enabledKey) as? Bool
                    ?? AuraSoundSetting.standard.enabled,
                volume: defaults.object(forKey: AuraSoundSetting.volumeKey) as? Double
                    ?? AuraSoundSetting.standard.volume)
        }
        set {
            UserDefaults.standard.set(newValue.enabled, forKey: AuraSoundSetting.enabledKey)
            UserDefaults.standard.set(newValue.volume, forKey: AuraSoundSetting.volumeKey)
        }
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
        asked += 1
        let fading = player
        player = nil
        fading?.setVolume(0, fadeDuration: 0.06)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { fading?.stop() }
    }

    /// Makes every clip ahead of the first climb, off the main thread, when the sounds are on.
    func warmIfOn() {
        guard Self.setting.enabled else { return }
        Self.warm(priority: .utility)
    }

    /// Makes every clip off the main thread and logs what it took.
    nonisolated static func warm(priority: TaskPriority) {
        Task.detached(priority: priority) {
            let (made, seconds) = AuraSoundBank.shared.warm()
            guard made > 0 else { return }
            MidgarLog.info("aura sounds: \(made) made in \(Int(seconds * 1000)) ms", category: .ui)
        }
    }

    /// Starts `form`'s clip in time with its moment: a clip still being made when it is wanted
    /// starts as far in as the moment has gone.
    private func sound(_ form: AuraForm, from start: Double, gain: Double) {
        stop()
        asked += 1
        let ticket = asked
        let wanted = CACurrentMediaTime()
        Task.detached(priority: .userInitiated) {
            guard let wav = AuraSoundBank.shared.clip(form)?.wav() else { return }
            await MainActor.run {
                guard ticket == self.asked else { return }
                self.start(wav, from: start + CACurrentMediaTime() - wanted, gain: gain)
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
