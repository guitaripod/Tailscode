import Foundation

/// Whether a swipe in from the trailing edge of a chat slides its terminal over it, an alpha a person
/// turns on in Settings.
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
