import Foundation
import TailscodeCore

/// How a controller is read, and whether one is, as the person left it.
enum PadPreferences {
    static var current: PadSetting {
        get {
            let usual = PadSetting.standard, saved = UserDefaults.standard
            func flag(_ key: String, _ other: Bool) -> Bool { saved.object(forKey: key) == nil ? other : saved.bool(forKey: key) }
            return PadSetting(
                isOn: flag(PadSetting.isOnKey, usual.isOn), swaps: flag(PadSetting.swapsKey, usual.swaps),
                reach: saved.string(forKey: PadSetting.reachKey).flatMap(PadReach.init) ?? usual.reach,
                rumbles: flag(PadSetting.rumblesKey, usual.rumbles))
        }
        set {
            let saved = UserDefaults.standard
            saved.set(newValue.isOn, forKey: PadSetting.isOnKey)
            saved.set(newValue.swaps, forKey: PadSetting.swapsKey)
            saved.set(newValue.reach.rawValue, forKey: PadSetting.reachKey)
            saved.set(newValue.rumbles, forKey: PadSetting.rumblesKey)
        }
    }
}
