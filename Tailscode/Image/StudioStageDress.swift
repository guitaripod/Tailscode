import MidgarMedia
import MidgarMediaUI
import TailscodeCore
import UIKit

extension MediaStageLook {
    /// MidgarKit's stage in this app's own colours and letters.
    static var studio: MediaStageLook {
        var look = MediaStageLook()
        look.ground = Theme.Color.background
        look.accent = Theme.Color.accent
        look.label = Theme.Color.label
        look.secondaryLabel = Theme.Color.secondaryLabel
        look.warning = Theme.Color.warning
        look.danger = Theme.Color.danger
        look.surface = Theme.Color.secondaryBackground
        look.headline = { Theme.Ramp.font(.rowTitle) }
        look.strong = { Theme.Ramp.font(.rowTitleStrong) }
        look.detail = { Theme.Ramp.font(.panelFootnote) }
        return look
    }
}

/// Plays what a stage is felt as through the one engine every cue of the app goes through, at the person's own strength.
@MainActor
final class StudioStageHaptics: MediaHapticPlaying {
    static let shared = StudioStageHaptics()

    private init() {}

    func play(_ beats: [MediaBeat], as cue: MediaCue, heaviest: Double) {
        let beats = beats.map {
            HapticBeat(
                start: $0.start, duration: $0.duration, intensity: $0.intensity, sharpness: $0.sharpness, floor: $0.floor)
        }
        switch cue {
        case .summons: HapticEngine.shared.play(beats, as: .send, landing: heaviest)
        case .landing: HapticEngine.shared.play(beats, as: .received, landing: heaviest)
        case .step: HapticEngine.shared.play(beats, as: .step)
        case .failure: HapticEngine.shared.play(beats, as: .error)
        case .stir: HapticEngine.shared.play(beats, as: .notch)
        }
    }
}

extension MediaRect {
    init(_ rect: CGRect) {
        self.init(x: Double(rect.minX), y: Double(rect.minY), width: Double(rect.width), height: Double(rect.height))
    }
}
