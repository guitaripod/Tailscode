import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Keeps the screen on while the Colosseum fills it, when its style asks for that, or wherever it
/// stands for as long as somebody said so by hand.
final class ColosseumAwake: @unchecked Sendable {
    /// How long an answer about the mains is good for.
    private static let rereadEvery: TimeInterval = 60

    var style = ColosseumStyle.standard.keepAwake { didSet { settle() } }
    /// Whether it fills the screen. What was said by hand stands only until that changes.
    var isFullscreen = false {
        didSet {
            guard isFullscreen != oldValue else { return }
            byHand = nil
            settle()
        }
    }
    /// Whether anybody can see it.
    var isShown = false { didSet { settle() } }
    /// Whether the desk has been asked to stay awake.
    private(set) var isHeld = false
    private var byHand: Bool?
    private var mains: (isOn: Bool, at: Date)?
    private let hold: (Bool) -> Void
    private let readMains: () -> Bool

    init(hold: @escaping (Bool) -> Void = ColosseumAwake.desk(), readMains: @escaping () -> Bool = MainsPower.isOn) {
        self.hold = hold
        self.readMains = readMains
    }

    var isOn: Bool {
        if let byHand { return byHand }
        guard isFullscreen else { return false }
        switch style {
        case .always: return true
        case .never: return false
        case .whileCharging: return isOnMains
        }
    }

    func toggle() {
        byHand = !isOn
        settle()
    }

    /// Asks the desk, or lets it go; called again every so often because a cable is pulled out.
    func settle() {
        let wants = isShown && isOn
        guard wants != isHeld else { return }
        isHeld = wants
        hold(wants)
    }

    private var isOnMains: Bool {
        let now = Date()
        if let mains, abs(now.timeIntervalSince(mains.at)) < Self.rereadEvery { return mains.isOn }
        let isOn = readMains()
        mains = (isOn, now)
        return isOn
    }

    /// The compositor's idle inhibit, asked for by the application.
    static func desk() -> (Bool) -> Void {
        var cookie: guint = 0
        return { holds in
            guard let application = g_application_get_default() else { return }
            let app: UnsafeMutablePointer<GtkApplication> = ptr(UnsafeMutableRawPointer(application))
            if holds {
                cookie = gtk_application_inhibit(app, nil, GTK_APPLICATION_INHIBIT_IDLE, Localized.text("The Colosseum is on screen"))
            } else if cookie != 0 {
                gtk_application_uninhibit(app, cookie)
                cookie = 0
            }
        }
    }
}

/// Whether the machine runs on the mains, as the kernel's power supplies say.
enum MainsPower {
    /// A machine with a mains supply that is online is plugged in; one whose supplies are its own
    /// battery and a mains that is not online runs on the battery; one with neither is a desktop,
    /// which is always on the mains. A mouse's or a controller's battery (`scope` Device) is not the
    /// machine's.
    static func isOn() -> Bool {
        let root = URL(fileURLWithPath: "/sys/class/power_supply", isDirectory: true)
        let supplies = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        var isBattery = false
        for name in supplies {
            let supply = root.appendingPathComponent(name, isDirectory: true)
            switch text(supply.appendingPathComponent("type")) {
            case "Mains":
                if text(supply.appendingPathComponent("online")) == "1" { return true }
                isBattery = true
            case "Battery":
                if text(supply.appendingPathComponent("scope")) != "Device" { isBattery = true }
            default:
                break
            }
        }
        return !isBattery
    }

    private static func text(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
