import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// A screen with nothing to type into holds the focus only while there are keys to press, or every menu it opens
/// brings the keyboard up over itself.
@MainActor
@Suite(.serialized)
struct HardwareKeysTests {
    private final class Screen: UIViewController, KeyActionHost {
        var keyContext: KeyContext { .normal }
        func performKeyAction(_ action: KeyAction) -> Bool { false }
        override var canBecomeFirstResponder: Bool { mayTakeKeys }
        override var inputView: UIView? { HardwareKeys.shared.blank(for: self) }
    }

    private func shown(_ screen: UIViewController) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = screen
        window.makeKeyAndVisible()
        return window
    }

    @Test func aScreenHasTheKeysOnlyWhileThereAreSome() throws {
        let keys = HardwareKeys.shared, were = keys.areAttached
        defer { keys.note(attached: were) }
        keys.note(attached: false)
        let screen = Screen()
        let window = try shown(screen)
        defer { window.isHidden = true }
        screen.takeKeys()
        #expect(!screen.isFirstResponder)
        keys.note(attached: true)
        #expect(screen.isFirstResponder)
        #expect(screen.inputView?.bounds.height == 0)
        keys.note(attached: false)
        #expect(!screen.isFirstResponder)
        #expect(screen.inputView == nil)
    }

    @Test func aKeyboardThatArrivesLeavesWhoeverIsWritingAlone() throws {
        let keys = HardwareKeys.shared, were = keys.areAttached
        defer { keys.note(attached: were) }
        keys.note(attached: false)
        let screen = Screen(), field = UITextField(frame: CGRect(x: 20, y: 200, width: 200, height: 40))
        let window = try shown(screen)
        defer { window.isHidden = true }
        screen.view.addSubview(field)
        screen.takeKeys()
        #expect(field.becomeFirstResponder())
        keys.note(attached: true)
        #expect(field.isFirstResponder)
        keys.note(attached: false)
        #expect(field.isFirstResponder)
    }
}
