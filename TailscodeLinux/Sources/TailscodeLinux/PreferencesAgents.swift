import Foundation
import TailscodeCore

extension Preferences {
    private static let windowWidthKey = "tailscode.agents.width"
    private static let windowHeightKey = "tailscode.agents.height"

    /// The size the person left the Colosseum's own window at, nil until they have resized it once.
    static var colosseumWindowSize: (width: Int32, height: Int32)? {
        let width = UserDefaults.standard.integer(forKey: windowWidthKey)
        let height = UserDefaults.standard.integer(forKey: windowHeightKey)
        return width >= 640 && height >= 420 ? (Int32(width), Int32(height)) : nil
    }

    static func setColosseumWindowSize(width: Int32, height: Int32) {
        guard width >= 640, height >= 420 else { return }
        guard colosseumWindowSize.map({ $0 != (width, height) }) ?? true else { return }
        SettingsFile.set(Int(width), forKey: windowWidthKey)
        SettingsFile.set(Int(height), forKey: windowHeightKey)
    }

    private static let plainWordsKey = "tailscode.watch.plainWords"
    private static let plainWordsAddressKey = "tailscode.watch.plainWordsAddress"
    private static let plainWordsModelKey = "tailscode.watch.plainWordsModel"

    /// Whether a model the person runs themselves may say the commands the rules could not read.
    /// Off until they turn it on.
    static var plainWords: Bool { UserDefaults.standard.bool(forKey: plainWordsKey) }

    static var plainWordsAddress: String { UserDefaults.standard.string(forKey: plainWordsAddressKey) ?? "" }

    static var plainWordsModel: String { UserDefaults.standard.string(forKey: plainWordsModelKey) ?? "" }

    static func setPlainWords(_ on: Bool) {
        SettingsFile.set(on ? true : nil, forKey: plainWordsKey)
    }

    static func setPlainWordsAddress(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        SettingsFile.set(trimmed.isEmpty ? nil : trimmed, forKey: plainWordsAddressKey)
    }

    private static let plainWordsLabelKey = "tailscode.watch.plainWordsLabel"

    /// What the finder called the model it chose and proved, empty when the address is one the
    /// person typed.
    static var plainWordsLabel: String { UserDefaults.standard.string(forKey: plainWordsLabelKey) ?? "" }

    static var plainWordsFound: Bool { !plainWordsLabel.isEmpty }

    static func setPlainWordsFound(label: String?) {
        SettingsFile.set(label?.isEmpty == false ? label : nil, forKey: plainWordsLabelKey)
    }

    static func setPlainWordsModel(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        SettingsFile.set(trimmed.isEmpty ? nil : trimmed, forKey: plainWordsModelKey)
    }

    /// The name the wall before it kept its style under, so what a person chose there stands.
    private static let colosseumStyleKey = "agentsWatchStyle"
    private static let colosseumHasWindowKey = "tailscode.colosseum.ownWindow"

    /// How the Colosseum looks and behaves on this machine. Nothing stored, or text that does not
    /// decode, is the standard style.
    static var colosseumStyle: ColosseumStyle {
        ColosseumStyle.decoded(UserDefaults.standard.string(forKey: colosseumStyleKey))
    }

    static func setColosseumStyle(_ style: ColosseumStyle?) {
        SettingsFile.set(style?.encoded(), forKey: colosseumStyleKey)
    }

    /// Whether it opens in a window of its own rather than over the app's.
    static var colosseumHasWindow: Bool { UserDefaults.standard.bool(forKey: colosseumHasWindowKey) }

    static func setColosseumHasWindow(_ has: Bool) {
        SettingsFile.set(has ? true : nil, forKey: colosseumHasWindowKey)
    }

    static func forgetColosseumWindowSize() {
        SettingsFile.set(nil, forKey: windowWidthKey)
        SettingsFile.set(nil, forKey: windowHeightKey)
    }
}
