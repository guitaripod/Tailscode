import AppKit

/// A part of a view drawn in one piece, as VoiceOver meets it: its name, its press and where it stands.
///
/// The place is kept in the view's own coordinates and turned into one on the screen when it is asked
/// for. A place handed to AppKit ahead of time is measured from the bottom of the view even where the
/// view counts from its top, and it is wrong again as soon as the view grows.
class DrawnPart: NSAccessibilityElement {
    nonisolated(unsafe) var place: NSRect
    nonisolated(unsafe) private weak var view: NSView?
    private let press: (@MainActor () -> Void)?

    @MainActor
    init(
        _ place: NSRect, of view: NSView, as role: NSAccessibility.Role = .button,
        press: (@MainActor () -> Void)?
    ) {
        self.place = place
        self.view = view
        self.press = press
        super.init()
        setAccessibilityParent(view)
        setAccessibilityRole(role)
    }

    override func accessibilityFrame() -> NSRect {
        let (view, place) = (view, place)
        return MainThread.call {
            guard let view, let window = view.window else { return .zero }
            return window.convertToScreen(view.convert(place, to: nil))
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard let press else { return false }
        MainThread.call { press() }
        return true
    }
}
