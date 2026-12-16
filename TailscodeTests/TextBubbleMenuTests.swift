import Testing
import UIKit

@testable import Tailscode

@MainActor
struct TextBubbleMenuTests {
    @Test func aBubbleWithoutAMarkNeverHoldsBackAnotherGesture() throws {
        let cell = TextBubbleCell(frame: CGRect(x: 0, y: 0, width: 320, height: 80))
        cell.configure(text: "hello there", role: .user, reasoning: false)
        let markGestures = (cell.textView.gestureRecognizers ?? []).filter { $0.delegate === cell }
        #expect(markGestures.count == 2)
        let menuPress = UILongPressGestureRecognizer()
        for gesture in markGestures {
            #expect(!cell.gestureRecognizer(gesture, shouldBeRequiredToFailBy: menuPress))
        }
    }
}
