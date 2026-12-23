import AppKit
import TailscodeCore
import WebKit

/// A web page in one of the app's own windows. It is given the keyboard and never takes it: WebKit moves the
/// keyboard into a page whenever the page focuses a field of its own, at load or on a timer, wherever the person is
/// typing just then, and half a sentence for an agent would go on in a search box beside it.
final class PageView: WKWebView {
    /// Whether the keyboard is the page's until a hand or the app puts it somewhere else.
    fileprivate(set) var isGivenTheKeyboard = false

    /// Filling the screen takes a page out of its window and back, and what was typed into it goes on being so.
    override func removeFromSuperview() {
        let wasGiven = isGivenTheKeyboard
        super.removeFromSuperview()
        isGivenTheKeyboard = wasGiven
    }

    /// Moves the page for one of the app's scrolling keys, out of the way of the page's own scripts.
    func move(_ move: PageMove) {
        evaluateJavaScript(move.script, in: nil, in: .defaultClient, completionHandler: nil)
    }

    /// The page in sight inside a view.
    static func shown(in view: NSView?) -> PageView? {
        guard let view, !view.isHidden else { return nil }
        return view as? PageView ?? view.subviews.lazy.compactMap(shown).first
    }
}

/// A window with pages in it. A press on a page gives that page the keyboard, and so does `handKeyboard(to:)`.
/// Somebody who listens to a page instead of looking at it goes into its fields through WebKit, which asks for the
/// keyboard the very way a page does, so then it is let in.
final class PageWindow: NSWindow {
    private weak var given: PageView?
    private var press: NSEvent?

    override func sendEvent(_ event: NSEvent) {
        let isPress = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
        press = isPress ? event : nil
        defer { press = nil }
        super.sendEvent(event)
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if let page = responder as? PageView {
            guard page.isGivenTheKeyboard || isPressed(page) || NSWorkspace.shared.isVoiceOverEnabled else { return false }
            if given !== page { given?.isGivenTheKeyboard = false }
            given = page
            page.isGivenTheKeyboard = super.makeFirstResponder(page)
            return page.isGivenTheKeyboard
        }
        let isMoved = super.makeFirstResponder(responder)
        if isMoved, isInHere(responder) { given?.isGivenTheKeyboard = false }
        return isMoved
    }

    /// WebKit gives the keyboard back once Tab has been past the last thing in a page, and asks for whatever the
    /// window has next.
    override func selectKeyView(following view: NSView) {
        if isLeaving(from: view), KeyLayer.shared.goesOn(from: self, back: false) { return }
        super.selectKeyView(following: view)
    }

    override func selectKeyView(preceding view: NSView) {
        if isLeaving(from: view), KeyLayer.shared.goesOn(from: self, back: true) { return }
        super.selectKeyView(preceding: view)
    }

    private func isLeaving(from view: NSView) -> Bool {
        (firstResponder as? PageView).map(view.isDescendant(of:)) == true
    }

    private func isPressed(_ page: PageView) -> Bool {
        guard let press, let ground = contentView?.superview else { return false }
        return ground.hitTest(press.locationInWindow)?.isDescendant(of: page) == true
    }

    /// A popover borrows the keyboard of the window it stands over and gives it back, to a page as to a field.
    private func isInHere(_ responder: NSResponder?) -> Bool {
        guard let view = responder as? NSView else { return true }
        return view.window === self
    }
}

extension NSWindow {
    /// Puts the keyboard where the person or the app wants it, which may be a page.
    @discardableResult
    func handKeyboard(to responder: NSResponder?) -> Bool {
        (responder as? PageView)?.isGivenTheKeyboard = true
        return makeFirstResponder(responder)
    }
}
