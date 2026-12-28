import Foundation
import TailscodeCore

/// The person's setup of Ironwit worked out for this window: every panel's size with the window's
/// zoom on it, which panels are there and the side the column stands on. Every row asks on every
/// layout, so the answer is held until something it is made of changes.
enum BrainPanels {
    private nonisolated(unsafe) static var held: NeuralPanels?
    /// A check sets this so what it measures is the design, whatever the machine holds.
    nonisolated(unsafe) static var override: NeuralPanels? { didSet { forget() } }

    static var current: NeuralPanels {
        if let held { return held }
        let made = override ?? NeuralPanelStore.current().resolved(zoom: UIScale.factor, chat: chatScale)
        held = made
        return made
    }

    static func forget() { held = nil }

    /// Posted when the window's zoom moved: the type of every open Ironwit is made again.
    static let typeDidMove = Notification.Name("tailscode.ironwit.typeDidMove")

    /// The size the chat's own type is set at, for a panel that follows it.
    static func chatScale(_ area: TypeArea) -> Double {
        switch area {
        case .chrome: return Preferences.scale(.chrome)
        case .prompt, .answer: return Preferences.scale(.prose)
        case .mono, .terminal: return Preferences.scale(.mono)
        }
    }

    /// The window's zoom moved, which a panel carries in its magnification and its type must not
    /// carry as well: the sheet is written again at the new resolution.
    static func typeMoved() {
        forget()
        MatrixTheme.install()
        StoreNotice.post(typeDidMove)
    }
}
