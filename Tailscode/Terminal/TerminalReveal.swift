import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// The way between a chat and its terminal: a finger in from the trailing screen edge (the right
/// edge in a left-to-right language) slides the terminal over the chat, which falls back out of
/// focus behind it, and a swipe the other way on the terminal, or its back button, slides it back
/// off. The motion and the feel are `DepthSlide`'s; this puts the two screens on the chat's
/// navigation stack.
///
/// The push and the pop are the stack's own and unanimated, made while a picture of the whole stack
/// stands over it, so each screen travels with its own bar. The stack's delegate is left alone: one
/// that offers custom transitions turns off the system's back swipes for every screen of the stack.
@MainActor
final class TerminalReveal: NSObject {
    private weak var chat: ChatViewController?
    private var terminal: TerminalViewController?
    /// Whether the terminal was being typed into when it began to leave, and is again if it stays.
    private var hadKeyboard = false
    private var kept: Kept?
    private lazy var slide = DepthSlide(route: self)

    /// The chat as it was when the terminal came over it, for the first moments of the way back.
    private struct Kept {
        let picture: UIView
        let size: CGSize
        let style: UIUserInterfaceStyle
    }

    init(chat: ChatViewController) {
        self.chat = chat
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(dropKept), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(dropKept), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    /// A picture the system may have emptied is not one to show.
    @objc private func dropKept() {
        if !slide.isBusy { kept = nil }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Whether the terminal is between two places, when it takes no focus and brings up no keyboard.
    var isMoving: Bool { slide.isBusy }

    /// The chat is on screen, or about to be: its stack listens at the trailing edge.
    func install() {
        guard let stack = chat?.navigationController?.view else { return }
        slide.listenForEntry(on: stack)
        warm()
    }

    /// Gets what the first terminal of a launch has to build built, once the chat has settled.
    private func warm() {
        guard !Self.isWarm, chat?.offersTerminal == true else { return }
        Self.isWarm = true
        Task(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(600))
            await TerminalPipeline.warm()
        }
    }

    private static var isWarm = false

    func uninstall() {
        guard !slide.isBusy, terminal == nil else { return }
        slide.stopListening()
    }

    /// Opens the terminal the way the menu asks: the same slide, played by its spring alone.
    func open() {
        guard let chat, !slide.isBusy else { return }
        guard mayCover, slide.play(.cover) else {
            chat.navigationController?.pushViewController(chat.terminalScreen(), animated: true)
            return
        }
    }

    /// Goes back to the chat, from the terminal's own back button.
    func close() {
        guard !slide.isBusy else { return }
        guard mayUncover, slide.play(.uncover) else {
            terminal?.navigationController?.popViewController(animated: true)
            return
        }
    }

    /// The terminal went some other way than a slide, such as with its whole stack.
    func terminalLeft(_ screen: TerminalViewController) {
        guard screen === terminal, !slide.isBusy, screen.navigationController == nil else { return }
        terminal = nil
        kept = nil
        if chat?.viewIfLoaded?.window == nil { slide.stopListening() }
    }

    private var mayCover: Bool {
        guard let chat, let stack = chat.navigationController else { return false }
        return chat.offersTerminal && stack.topViewController === chat && stack.transitionCoordinator == nil
            && stack.view.window != nil && chat.presentedViewController == nil && !slide.isBusy
    }

    private var mayUncover: Bool {
        guard let chat, let terminal, let stack = terminal.navigationController else { return false }
        return stack.viewControllers.last === terminal && stack.viewControllers.dropLast().last === chat
            && stack.transitionCoordinator == nil && terminal.presentedViewController == nil
            && stack.view.window != nil && !slide.isBusy
    }

    private static func swap(_ stack: UINavigationController, _ change: () -> Void) {
        UIView.performWithoutAnimation {
            change()
            stack.view.setNeedsLayout()
            stack.view.layoutIfNeeded()
        }
    }

    #if DEBUG
        /// Drives the slide without a finger so a staged launch can photograph and check it.
        /// `progress` holds it at that share; `open` or `cancel` carries it to an end.
        func stageReveal(at progress: CGFloat, ending: String? = nil) {
            slide.stage(.cover, at: progress, ending: ending)
        }

        /// The same for the way back from the terminal to the chat.
        func stageConceal(at progress: CGFloat, ending: String? = nil) {
            slide.stage(.uncover, at: progress, ending: ending)
        }
    #endif
}

extension TerminalReveal: DepthSlideRoute {
    var slideName: String { "terminal" }

    func slideMayCover(_ slide: DepthSlide) -> Bool { mayCover }

    /// A finger's slide passes the steering gate first; the menu has passed it already.
    func slideCover(_ slide: DepthSlide, byFinger: Bool, stands: @escaping (DepthSlideScene?) -> Void) {
        guard let chat, let stack = chat.navigationController else { return stands(nil) }
        if byFinger, !SteerGate.steer(from: chat, { [weak chat] in chat?.presentTerminal() }) { return stands(nil) }
        let ground = DepthSlideStage.picture(of: stack.view, drawnAlready: true)
        chat.view.endEditing(true)
        let screen = chat.terminalScreen()
        terminal = screen
        kept = ground.map { Kept(picture: $0, size: stack.view.bounds.size, style: stack.traitCollection.userInterfaceStyle) }
        Self.swap(stack) { stack.pushViewController(screen, animated: false) }
        screen.showFirstFrame()
        slide.listenForExit(on: stack.view)
        stands(.live(stack.view, over: ground, color: screen.view.backgroundColor ?? .black))
    }

    func slideMayUncover(_ slide: DepthSlide) -> Bool { mayUncover }

    /// What slides off is a picture of the terminal, over the picture of the chat that was kept as the
    /// terminal came: nothing is waited for, and the chat is put back once the finger has let go. The
    /// keyboard drops away on its own as the page leaves, since no app can carry its keys sideways.
    func slideUncover(_ slide: DepthSlide, stands: @escaping (DepthSlideScene?) -> Void) {
        guard let terminal, let stack = terminal.navigationController,
            let page = DepthSlideStage.picture(of: stack.view, drawnAlready: true)
        else { return stands(nil) }
        hadKeyboard = terminal.hasFocus
        let color = terminal.view.backgroundColor ?? .black
        if let kept, kept.size == stack.view.bounds.size, kept.style == stack.traitCollection.userInterfaceStyle {
            stands(.pictured(page, over: kept.picture, on: stack.view, color: color))
            CATransaction.flush()
            terminal.view.endEditing(true)
        } else {
            terminal.view.endEditing(true)
            stands(.pictured(page, over: chatPutBack(on: stack), on: stack.view, color: color))
        }
    }

    /// Puts the chat back on the stack and gives a picture of it as it is now.
    private func chatPutBack(on stack: UINavigationController) -> UIView? {
        Self.swap(stack) {
            stack.popViewController(animated: false)
            chat?.view.keyboardTopGuide.standAtFoot()
        }
        return DepthSlideStage.picture(of: stack.view, drawnAlready: false)
    }

    /// The chat comes back while the page is on its way off it, which the render server draws by itself,
    /// and the picture kept of it makes way for one with everything said since.
    func slide(_ slide: DepthSlide, headsForPage toPage: Bool) {
        guard slide.way == .uncover, !toPage, let terminal, let stack = terminal.navigationController,
            stack.topViewController === terminal
        else { return }
        if let picture = chatPutBack(on: stack) { slide.refreshGround(picture) }
    }

    func slide(_ slide: DepthSlide, _ way: DepthSlide.Way, restedOnPage onPage: Bool) {
        guard let chat, let terminal, let stack = chat.navigationController else { return }
        let isUp = stack.topViewController === terminal
        if onPage, !isUp { Self.swap(stack) { stack.pushViewController(terminal, animated: false) } }
        if !onPage, isUp { Self.swap(stack) { stack.popViewController(animated: false) } }
        if onPage {
            if way == .cover || hadKeyboard { terminal.takeFocus() }
        } else {
            self.terminal = nil
            kept = nil
            chat.applyBarItems()
        }
    }

    func slide(_ slide: DepthSlide, outranks other: UIGestureRecognizer) -> Bool {
        chat?.navigationController?.backSwipes.contains { $0 === other } ?? false
    }
}
