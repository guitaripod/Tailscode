import MidgarCore
import UIKit

/// Has the system's keyboard loaded before the first tap on a message box asks for it.
///
/// The first box written in after a launch pays for the whole of Apple's keyboard, on the main thread and in the
/// middle of the tap: 50 ms more than any later one on an iPhone XS, and 300 to 1000 ms more where the phone has put
/// the keyboard's code out of memory. A field nobody sees takes the focus and gives it back in one turn of the run
/// loop, while nobody touches the screen and nobody writes. Its keyboard is an empty view, which loads all the same
/// and is never announced: a field with Apple's own has iOS 27 blur the foot of the list behind it for a moment.
@MainActor
enum KeyboardWarmth {
    /// Whether it has been up since the app started, by this hand or by a tap.
    static var isLoaded = false
    /// How long a screen has been in front before the keyboard is loaded behind it.
    private static let settling = Duration.milliseconds(450)

    /// Has `box` ready to be written in once `screen` has come to rest: the keyboard loaded, and then `row`, what
    /// the box puts on it, made.
    static func ready(_ box: UIView, on screen: UIViewController, then row: @escaping @MainActor () -> Void) {
        guard isWanted else { return }
        Task { [weak screen, weak box] in
            try? await Task.sleep(for: settling)
            await untilActive()
            guard let screen else { return }
            RunLoopTurn.whenStill(over: screen) {
                load(in: box?.window)
                RunLoopTurn.whenStill(over: screen, row)
            }
        }
    }

    /// Waits for the app to be in front, which it is not yet when the first screen of a launch has appeared.
    private static func untilActive() async {
        guard !isActive else { return }
        for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification).map({ _ in () }) { return }
    }

    /// Loads the keyboard once for the life of the app, unless a tap has brought it up by then. With keys attached
    /// none comes up, and a reader of the screen would be told of the field.
    private static func load(in window: UIWindow?) {
        guard !isLoaded, let window, window.isKeyWindow, isActive,
            !HardwareKeys.shared.areAttached || isForced, !UIAccessibility.isVoiceOverRunning, !UIAccessibility.isSwitchControlRunning,
            !UIResponder.isAnyoneWriting
        else { return }
        isLoaded = true
        let began = CACurrentMediaTime()
        let stand = UITextField(frame: CGRect(x: 0, y: -100, width: 10, height: 10))
        stand.isAccessibilityElement = false
        stand.inputView = UIView()
        stand.inputAssistantItem.leadingBarButtonGroups = []
        stand.inputAssistantItem.trailingBarButtonGroups = []
        UIView.performWithoutAnimation {
            window.addSubview(stand)
            stand.becomeFirstResponder()
            stand.resignFirstResponder()
            stand.removeFromSuperview()
        }
        let took = (CACurrentMediaTime() - began) * 1000
        MidgarLog.info("Keyboard loaded ahead in \(took.formatted(.number.precision(.fractionLength(1)))) ms", category: .performance)
    }

    private static var isActive: Bool { isForced || UIApplication.shared.applicationState == .active }

    /// Loads it with keys attached too, which a simulator says it always has, and under an alert, which a bench
    /// copy that was never asked its permissions has over it.
    private static var isForced: Bool {
        #if DEBUG
            return ProcessInfo.processInfo.environment["TAILSCODE_KEYBOARD_LOAD"] == "ahead"
        #else
            return false
        #endif
    }

    private static var isWanted: Bool {
        #if DEBUG
            return ProcessInfo.processInfo.environment["TAILSCODE_KEYBOARD_LOAD"] != "cold"
        #else
            return true
        #endif
    }
}
