import Testing
import UIKit

@testable import Tailscode

/// Whoever is writing keeps the keyboard while the window is rearranged around them.
@MainActor
@Suite(.serialized)
struct KeyboardKeeperTests {
    @MainActor private struct Stage {
        let window: UIWindow
        let box = UITextView(frame: CGRect(x: 0, y: 100, width: 200, height: 40))
        let accessory = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 48))

        init() throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            window = UIWindow(windowScene: scene)
            window.rootViewController = UIViewController()
            window.makeKeyAndVisible()
            window.addSubview(box)
            box.text = "half a sentence"
            box.inputAccessoryView = accessory
        }

        var writer: UITextView? { UIResponder.currentFirstResponder as? UITextView }
    }

    @Test func theKeysStayWithTheWordsWhileTheBoxIsCarried() throws {
        let stage = try Stage()
        #expect(stage.box.becomeFirstResponder())
        stage.box.selectedRange = NSRange(location: 4, length: 1)
        let keeper = try #require(KeyboardKeeper(in: stage.window))
        stage.box.removeFromSuperview()
        #expect(stage.writer !== stage.box)
        #expect(stage.writer?.text == stage.box.text)
        #expect(stage.writer?.selectedRange == NSRange(location: 4, length: 1))
        #expect(stage.writer?.inputAccessoryView === stage.accessory)
        stage.window.addSubview(stage.box)
        keeper.giveBack()
        #expect(stage.box.isFirstResponder)
        #expect(stage.box.selectedRange == NSRange(location: 4, length: 1))
        #expect(stage.window.subviews.compactMap { $0 as? UITextView } == [stage.box])
    }

    @Test func aBoxThatNeverComesBackLetsTheKeysGo() throws {
        let stage = try Stage()
        #expect(stage.box.becomeFirstResponder())
        let keeper = try #require(KeyboardKeeper(in: stage.window))
        stage.box.removeFromSuperview()
        keeper.giveBack()
        #expect(stage.writer == nil)
    }

    @Test func nothingIsKeptWhereNobodyWrites() throws {
        let stage = try Stage()
        stage.window.endEditing(true)
        #expect(KeyboardKeeper(in: stage.window) == nil)
        #expect(KeyboardKeeper(in: nil) == nil)
    }
}
