import GameController
import Testing
import UIKit

@testable import Tailscode

/// A row of levels has a place only under a window as wide as its keyboard, whatever width the keyboard
/// announces once a row is on it.
@MainActor
@Suite(.serialized, .powerAsShipped)
struct KeyboardPlaceTests {
    @MainActor private struct Stage {
        let window: UIWindow
        let box = UITextView()
        var screen: CGRect { window.screen.bounds }

        init(sharing: CGFloat = 0) throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: window.screen.bounds.width - sharing, height: window.screen.bounds.height)
            window.rootViewController = UIViewController()
            window.addSubview(box)
            window.isHidden = false
            KeyboardPlace.noteHardware(connected: false)
        }

        /// Reads a keyboard at the foot of the screen that is announced this `wide`.
        func read(wide: CGFloat) {
            let frame = CGRect(x: 0, y: screen.maxY - 300, width: wide, height: 300)
            let note = Notification(
                name: UIResponder.keyboardWillChangeFrameNotification,
                userInfo: [UIResponder.keyboardFrameEndUserInfoKey: frame])
            _ = KeyboardPlace.read(note, for: box, height: 48, reach: 0)
        }
    }

    private func putBack() { KeyboardPlace.noteHardware(connected: GCKeyboard.coalesced != nil) }

    @Test func aWindowThatSharesTheScreenHasNoRowWhateverIsAnnounced() throws {
        defer { putBack() }
        let stage = try Stage(sharing: 120)
        #expect(!KeyboardPlace.isOffered(to: stage.box))
        for wide in [stage.screen.width, stage.window.bounds.width, stage.screen.width] {
            stage.read(wide: wide)
            #expect(!KeyboardPlace.isOffered(to: stage.box))
        }
    }

    @Test func noRowIsPutOnTheKeyboardOfSuchAWindow() throws {
        defer { putBack() }
        let stage = try Stage(sharing: 120), keys = PowerKeyboard(of: stage.box)
        keys.show(options: ["low", "medium", "high"], effort: "high")
        keys.ready()
        #expect(stage.box.inputAccessoryView == nil)
        stage.window.frame = stage.screen
        keys.ready()
        #expect(stage.box.inputAccessoryView is PowerDeckRow)
    }

    @Test func aWindowAsWideAsTheScreenHasOneAndAFloatingKeyboardNone() throws {
        defer { putBack() }
        let stage = try Stage()
        stage.read(wide: stage.screen.width)
        let hasRoom = stage.screen.height - 348 >= 210 && stage.box.traitCollection.verticalSizeClass != .compact
        #expect(KeyboardPlace.isOffered(to: stage.box) == hasRoom)
        stage.read(wide: stage.screen.width * 0.5)
        #expect(!KeyboardPlace.isOffered(to: stage.box))
    }
}
