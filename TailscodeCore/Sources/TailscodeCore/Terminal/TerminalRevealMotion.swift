import Foundation

/// How a leftward (or, in a right-to-left language, rightward) drag in a chat reveals its terminal.
///
/// The finger pulls a share of the window's width; a release past the commit share, or thrown
/// faster than `flick`, opens the terminal, and a flick the other way takes it back. The numbers
/// live here so every client can agree on what a drag means without a view to measure.
public enum TerminalRevealSetting {
    public static let defaultsKey = "tailscode.terminalRevealAlpha"
    public static let didChange = Notification.Name("tailscode.terminalRevealAlpha.didChange")

    public static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }

    public static func setEnabled(_ value: Bool) {
        UserDefaults.standard.set(value, forKey: defaultsKey)
        StoreNotice.post(didChange)
    }

    public static var title: String { BetaFeature.terminalReveal.card.name }

    public static var explanation: String { BetaFeature.terminalReveal.card.lead }
}

public struct TerminalRevealMotion: Sendable, Equatable {
    public let travel: Double

    public static let commitShare = 0.30
    public static let flick = 520.0
    public static let carry = 0.16

    public init(width: Double) {
        travel = min(max(width * 0.72, 200), 360)
    }

    /// Progress from a drag `translation` points toward opening: 0 at rest, 1 once the finger has
    /// come its whole travel, never past either end.
    public func progress(translation: Double) -> Double {
        let raw = translation / max(travel, 1)
        return min(max(raw, 0), 1)
    }

    /// Whether a release at `progress`, moving `velocity` points a second toward opening, opens
    /// the terminal. A flick wins over where the finger stood; otherwise the carry counts for the
    /// distance the finger was still going.
    public func opens(progress: Double, velocity: Double) -> Bool {
        if velocity >= Self.flick { return true }
        if velocity <= -Self.flick { return false }
        let projected = progress + velocity * Self.carry / max(travel, 1)
        return projected >= Self.commitShare
    }
}
