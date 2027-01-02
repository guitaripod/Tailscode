import GameController
import Testing
import UIKit

@testable import Tailscode

/// A row of levels has a place under any window the keyboard leaves room in, whatever width the keyboard
/// announces once a row is on it, and ends where the keyboard does or flows out onto it.
@MainActor
@Suite(.serialized, .powerAsShipped)
struct KeyboardPlaceTests {
    @MainActor private struct Stage {
        let window: UIWindow
        let box = UITextView()
        var screen: CGRect { window.screen.bounds }

        /// Whether the row leaves enough of a window that begins at the top of the screen.
        var hasRoom: Bool { screen.height - 348 >= 210 && box.traitCollection.verticalSizeClass != .compact }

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
        func read(wide: CGFloat) { read(CGRect(x: 0, y: screen.maxY - 300, width: wide, height: 300)) }

        func read(_ frame: CGRect) {
            let note = Notification(
                name: UIResponder.keyboardWillChangeFrameNotification,
                userInfo: [UIResponder.keyboardFrameEndUserInfoKey: frame])
            _ = KeyboardPlace.read(note, for: box, height: 48, reach: 0)
        }
    }

    private func putBack() { KeyboardPlace.noteHardware(connected: GCKeyboard.coalesced != nil) }

    @Test func aWindowThatSharesTheScreenHasARowWhateverIsAnnounced() throws {
        defer { putBack() }
        let stage = try Stage(sharing: 120)
        for wide in [stage.screen.width, stage.window.bounds.width, stage.screen.width] {
            stage.read(wide: wide)
            #expect(KeyboardPlace.isOffered(to: stage.box) == stage.hasRoom)
        }
    }

    @Test func theRowIsOnTheKeyboardOfSuchAWindowFromTheStart() throws {
        defer { putBack() }
        let stage = try Stage(sharing: 120), keys = PowerKeyboard(of: stage.box)
        stage.read(wide: stage.screen.width)
        keys.show(options: ["low", "medium", "high"], effort: "high")
        keys.ready()
        #expect(stage.box.inputAccessoryView is PowerDeckRow == stage.hasRoom)
    }

    @Test func aKeyboardAnnouncedOnlyAsFarAsItsWindowGoesIsReadWhole() throws {
        defer { putBack() }
        let stage = try Stage(sharing: 120), row = PowerDeckRow()
        stage.window.frame = CGRect(x: 100, y: 20, width: stage.screen.width - 120, height: stage.screen.height - 40)
        let plain = CGRect(x: 0, y: stage.screen.maxY - 300, width: stage.screen.width, height: 300)
        #expect(KeyboardPlace.whole(plain, in: stage.window) == plain)
        stage.window.addSubview(row)
        let top = stage.screen.maxY - 300 - row.reach, foot = stage.window.frame.maxY
        let cut = CGRect(x: 100, y: top, width: stage.window.bounds.width, height: foot - top)
        let all = CGRect(x: 0, y: top, width: stage.screen.width, height: stage.screen.maxY - top)
        #expect(KeyboardPlace.whole(cut, in: stage.window) == all)
        let late = CGRect(x: 100, y: top, width: cut.width - 12, height: cut.height)
        #expect(KeyboardPlace.whole(late, in: stage.window) == (late.width > 330 ? all : late))
        let floating = CGRect(x: 120, y: top, width: 200, height: 220)
        #expect(KeyboardPlace.whole(floating, in: stage.window) == floating)
        for frame in [plain, cut, plain, cut] {
            stage.read(frame)
            #expect(KeyboardPlace.isOffered(to: stage.box) == (stage.screen.height - 368 >= 210 && stage.hasRoom))
        }
        row.removeFromSuperview()
    }

    @Test func aRowEndsWithTheKeyboardOnlyAtTheEdgesOfTheScreen() throws {
        defer { putBack() }
        let stage = try Stage(sharing: 120)
        #expect(KeyboardPlace.ends(under: stage.window) == .init(left: true, right: false))
        stage.window.frame.origin.x = 120
        #expect(KeyboardPlace.ends(under: stage.window) == .init(left: false, right: true))
        stage.window.frame.origin.x = 60
        #expect(KeyboardPlace.ends(under: stage.window) == .init(left: false, right: false))
        stage.window.frame = stage.screen
        #expect(KeyboardPlace.ends(under: stage.window) == .init())
        #expect(KeyboardPlace.ends(under: nil) == .init())
    }

    @Test func aWindowTheKeyboardCoversHasNoRowUntilItIsMovedUp() throws {
        defer { putBack() }
        let stage = try Stage()
        stage.window.frame = CGRect(x: 0, y: stage.screen.midY, width: stage.screen.width, height: stage.screen.midY)
        stage.read(wide: stage.screen.width)
        #expect(KeyboardPlace.isOffered(to: stage.box) == (stage.screen.midY - 348 >= 210))
        stage.window.frame = stage.screen
        stage.read(wide: stage.screen.width)
        #expect(KeyboardPlace.isOffered(to: stage.box) == stage.hasRoom)
    }

    @Test func aWindowAsWideAsTheScreenHasOneAndAFloatingKeyboardNone() throws {
        defer { putBack() }
        let stage = try Stage()
        stage.read(wide: stage.screen.width)
        #expect(KeyboardPlace.isOffered(to: stage.box) == stage.hasRoom)
        stage.read(wide: stage.screen.width * 0.5)
        #expect(!KeyboardPlace.isOffered(to: stage.box))
    }
}
