import Foundation

/// How far a stick has to be pushed before it does what it is pushed for.
public enum PadReach: String, CaseIterable, Sendable, Codable {
    case short, usual, long

    /// From here on it counts as pushed all the way.
    var reach: Double {
        switch self {
        case .short: return 0.68
        case .usual: return 0.9
        case .long: return 0.98
        }
    }

    /// And from here on as pushed at all, where it stands in for the cross.
    var catches: Double {
        switch self {
        case .short: return 0.36
        case .usual: return 0.52
        case .long: return 0.72
        }
    }

    public var title: String {
        switch self {
        case .short: return Localized.text("Short")
        case .usual: return Localized.text("Normal")
        case .long: return Localized.text("Long")
        }
    }
}

/// How a person wants controllers read, which every client keeps under the same keys.
public struct PadSetting: Equatable, Sendable {
    public var isOn: Bool
    /// Whether `a` and `b` have changed places.
    public var swaps: Bool
    public var reach: PadReach
    public var rumbles: Bool

    public init(isOn: Bool = true, swaps: Bool = false, reach: PadReach = .usual, rumbles: Bool = true) {
        self.isOn = isOn
        self.swaps = swaps
        self.reach = reach
        self.rumbles = rumbles
    }

    public static let standard = PadSetting()
    public static let isOnKey = "padInUse"
    public static let swapsKey = "padSwapsAB"
    public static let reachKey = "padStickReach"
    public static let rumblesKey = "padRumbles"
}

/// What every client's controller settings say, in the same words.
public enum PadWords {
    public static var title: String { Localized.text("Controller") }
    public static var switchTitle: String { Localized.text("Use a controller in the app") }
    public static var switchDetail: String {
        Localized.text("Go everywhere and press everything with a game controller. The ring and the hints show while you hold it.")
    }
    public static var swapsTitle: String { Localized.text("Swap A and B") }
    public static var swapsDetail: String { Localized.text("Press with B and go back with A.") }
    public static var reachTitle: String { Localized.text("Stick reach") }
    public static var reachDetail: String { Localized.text("How far you push a stick before it moves the ring.") }
    public static var rumblesTitle: String { Localized.text("Rumble") }
    public static var rumblesDetail: String { Localized.text("Feel the ring move and buttons press.") }
    public static var noRumble: String { Localized.text("This controller cannot rumble here.") }
    public static var connected: String { Localized.text("Connected") }
    public static var none: String { Localized.text("No controller connected") }
    public static var noneDetail: String {
        Localized.text("Pair one over Bluetooth or plug it in. Xbox, PlayStation, Nintendo, Razer Kishi and Steam Deck controls all work.")
    }
    /// A machine that has nothing to read a controller with, and what would give it that.
    public static var noLibrary: String { Localized.text("Controllers need SDL3") }
    public static func noLibraryDetail(_ package: String) -> String {
        Localized.text("It is not on this computer. Your system's own software has it as “%@”.", package)
    }
    public static var lookAgain: String { Localized.text("Look again") }
    public static var pressSomething: String { Localized.text("Press anything to see it light up.") }
    public static var buttons: String { Localized.text("What the buttons do") }
    public static var buttonsDetail: String { Localized.text("Choose one, then press the button you want for it.") }
    public static var restoreAll: String { Localized.text("Restore every button") }
    public static var restore: String { Localized.text("Restore") }
    public static var clear: String { Localized.text("Leave it without a button") }
    public static var takeIt: String { Localized.text("Take it") }
    public static var change: String { Localized.text("Choose its button") }
    public static var add: String { Localized.text("Give it another button") }
    public static var unbound: String { Localized.text("No button") }
    public static var notSaved: String { Localized.text("That could not be saved") }
    public static var file: String { Localized.text("The same as text: controller.json") }
    public static var help: String { Localized.text("What every button does here") }
    /// Said before a button that has to be held.
    public static var held: String { Localized.text("hold") }
    public static var moves: String { Localized.text("Move the ring") }
    public static var scrolls: String { Localized.text("Scroll") }

    public static func recording(_ title: String) -> String { Localized.text("Press a button for “%@”", title) }
    public static var recordingDetail: String {
        Localized.text("Tap it, hold it, or press it while you hold a shoulder button.")
    }

    /// Who has the button that was just pressed.
    public static func has(_ titles: [String]) -> String {
        Localized.text("“%@” has that button now.", titles.joined(separator: "”, “"))
    }

    public static func battery(_ battery: PadBattery) -> String {
        let share = Int((battery.level * 100).rounded())
        return battery.isCharging ? Localized.text("%d%% charging", share) : Localized.text("%d%% battery", share)
    }
}
