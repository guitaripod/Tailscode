import MidgarMediaUI
import TailscodeCore
import UIKit

extension StudioKey {
    /// The ones pressed with nothing held, which belong to the words whenever those are being written.
    var isBare: Bool { !chord.command && !chord.shift }

    /// The same key in UIKit's spelling: it names the arrows and Escape itself.
    var input: String {
        switch self {
        case .previousTile: return UIKeyCommand.inputLeftArrow
        case .nextTile: return UIKeyCommand.inputRightArrow
        case .close: return UIKeyCommand.inputEscape
        default: return chord.key
        }
    }

    var modifiers: UIKeyModifierFlags {
        var flags: UIKeyModifierFlags = []
        if chord.command { flags.insert(.command) }
        if chord.shift { flags.insert(.shift) }
        return flags
    }

    @MainActor
    func command(titled title: String) -> UIKeyCommand {
        UIKeyCommand(
            title: title, action: #selector(StudioScreen.studioKey(_:)), input: input,
            modifierFlags: modifiers, propertyList: rawValue)
    }

    @MainActor
    init?(_ command: UICommand) {
        guard let name = command.propertyList as? String else { return nil }
        self.init(rawValue: name)
    }
}

/// One of the Studio's two lanes: the parts both are made of, and what both are to a keyboard. The keys
/// are the table the desktops answer to, an iPad lists them in its menu bar, and none of them would
/// reach a screen that did not hold the focus while nobody types.
@MainActor
class StudioScreen: UIViewController {
    /// The one in front of somebody, for the menu bar, which is made for the app and not for a screen,
    /// and for whatever would otherwise tell them what they are looking at.
    private(set) static weak var standing: StudioScreen?

    /// What the stage says and offers while there is nothing on it.
    let column = StudioStageColumn()
    private(set) lazy var stage = MediaStageView(
        look: .studio, furniture: column, haptics: StudioStageHaptics.shared)
    let verbs = StudioVerbsBar()
    let pill = StudioMachinePill()
    let dock = StudioDock()
    let lanes = StudioLaneSwitch()
    let menuItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: UIMenu())
    private lazy var pillItem = UIBarButtonItem(customView: pill)
    var room: StudioRoom!
    private let noKeyboard = UIView()
    /// Whether a helper has the words and somebody was writing in them when it took over.
    private var isPenLent = false

    var box: StudioPromptBox { dock.box }
    var promptView: StudioPromptView { dock.box.words }
    var startFrom: StudioStartSlot { dock.startFrom }
    var renderButton: StudioGoButton { dock.go }

    /// The lane this screen is.
    var lane: StudioLaneKind { .image }

    /// The Studio around this screen, which holds the other lane as well.
    var house: StudioNavigationController? { navigationController as? StudioNavigationController }

    /// Whether the bar is only the Studio's own, because there is no machine for the rest of it to be about.
    var isBarBare = false {
        didSet { if isBarBare != oldValue { arrangeBar() } }
    }

    /// The keys that mean something here, whether or not they do right now.
    var keys: [StudioKey] { [] }

    func offers(_ key: StudioKey) -> Bool { false }

    /// Saving here means the photo library, which asks nothing, so its name promises no more than that.
    func title(of key: StudioKey) -> String {
        key == .save ? ImageGenAction.save.phoneTitle : key.title
    }

    func perform(_ key: StudioKey) {}

    /// Whether this is what somebody is looking at. It is not under a screen that covers all of it.
    var isInView: Bool { view.window?.windowScene?.activationState == .foregroundActive }

    /// What stands over this screen and is there to stay.
    var cover: UIViewController? {
        presentedViewController.flatMap { $0.isBeingDismissed ? nil : $0 }
    }

    /// Whether this screen is still there, with another over it or not.
    var isUp: Bool { viewIfLoaded?.window != nil || presentedViewController != nil }

    /// Shows a screen over whatever stands over this one by now. What it shows took a while to fetch,
    /// and a sheet on its way out would swallow it.
    func raise(_ screen: UIViewController) {
        let top = frontmostPresented
        guard let leaving = top.presentedViewController?.transitionCoordinator else {
            return top.present(screen, animated: true)
        }
        leaving.animate(alongsideTransition: nil) { [weak self] _ in self?.raise(screen) }
    }

    /// Says it over the shelf, or wherever somebody is by now: an answer that took a while comes to a
    /// screen that may have been closed or covered since.
    func notice(_ words: String, offer: StudioOffer? = nil) {
        guard !words.isEmpty else { return }
        if let viewer = cover as? ImageViewerViewController { return viewer.toast(words) }
        guard viewIfLoaded?.window != nil, cover == nil else {
            return StudioNotices.shared.tell(words, offer: offer)
        }
        ToastView(message: words, offer: offer, on: .material)
            .flash(in: view, above: room.clearing.bottomAnchor, duration: 3)
        UIAccessibility.post(
            notification: .announcement,
            argument: NSAttributedString(
                string: words, attributes: [.accessibilitySpeechQueueAnnouncement: true]))
    }

    /// The same for an errand that may have outlived the screen it was sent from.
    static func say(_ words: String, on screen: StudioScreen?) {
        guard let screen else { return StudioNotices.shared.tell(words) }
        screen.notice(words)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        stage.onAside = { [weak self] in self?.putKeyboardAway() }
        stage.onPress = { [weak self] in self?.stagePressed() }
        dressBar()
    }

    /// The lanes in the middle, the way out at the end, and at the head the menu, with the machine named
    /// beside it where there is room for a name. Without that room the menu says it.
    private func dressBar() {
        title = StudioEntryPoint.title
        clearBar()
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: ImageGenSurface.dismissTitle,
            primaryAction: UIAction { [weak self] _ in self?.leave() })
        lanes.stand(on: lane)
        lanes.onPick = { [weak self] lane in self?.house?.show(lane) }
        navigationItem.titleView = lanes
        menuItem.accessibilityLabel = ImageGenWords.moreTitle
        if #available(iOS 26.0, *) { pillItem.hidesSharedBackground = true }
        arrangeBar()
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (screen: Self, _) in screen.arrangeBar() }
    }

    func leave() {
        if let house { house.leave() } else { dismiss(animated: true) }
    }

    private func arrangeBar() {
        guard !isBarBare else {
            navigationItem.leftBarButtonItems = nil
            return
        }
        let isWide = traitCollection.horizontalSizeClass == .regular
        navigationItem.leftBarButtonItems = isWide ? [menuItem, pillItem] : [menuItem]
    }

    /// The machine as the menu's own row, which is where a narrow bar says what it is and how it stands.
    func machineRow(_ reading: StudioMachineReading?, open: @escaping @MainActor () -> Void) -> UIAction {
        UIAction(
            title: ImageGenMachineWords.title,
            subtitle: reading.map { "\($0.name) · \($0.fact)" }, image: UIImage(systemName: "desktopcomputer")
        ) { _ in open() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        room.measure()
    }

    /// The bar's own ground would end a picture that goes on to the top of the screen. From iOS 26 on it has
    /// none of its own, and one painted there would take the glass of its buttons with it.
    private func clearBar() {
        guard #unavailable(iOS 26.0) else { return }
        let bare = UINavigationBarAppearance()
        bare.configureWithTransparentBackground()
        navigationItem.standardAppearance = bare
        navigationItem.compactAppearance = bare
        navigationItem.scrollEdgeAppearance = bare
    }

    /// A press on the stage with nothing there to open: it puts the keyboard away, or an empty stage asks what
    /// it is to make.
    private func stagePressed() {
        guard !promptView.isFirstResponder else { return putKeyboardAway() }
        guard stage.state.face == .empty, cover == nil else { return }
        Theme.Haptics.tap()
        promptView.becomeFirstResponder()
    }

    /// Whether the stage in front of somebody plays this moment of a render itself, timed to what is seen of it.
    static func plays(_ cue: HapticCue) -> Bool {
        guard let standing, standing.isInView, standing.cover == nil, !standing.stage.isCovered else { return false }
        switch cue {
        case .send: return true
        case .received: return standing.awaitsArrival
        case .error: return standing.stage.state.isWorking
        default: return false
        }
    }

    /// Whether what just landed is about to come through on the stage.
    var awaitsArrival: Bool { false }

    /// Ends the writing and leaves the words where they are.
    func putKeyboardAway() {
        guard promptView.isFirstResponder else { return }
        promptView.resignFirstResponder()
        holdFocus()
    }

    /// Takes the keyboard off the words before a helper writes in them, and remembers that it was there.
    ///
    /// Words set in a box that has the keyboard are first agreed with it: UIKit waits for the
    /// autocorrection it had begun, clears it and lays the suggestion bar out again, on the main thread
    /// and for every word that arrives, which held the screen for a third of a second at a time.
    func lendPen() {
        isPenLent = promptView.isFirstResponder
        putKeyboardAway()
    }

    /// Gives the pen back once the helper is done with the words. Somebody who is about to go on with
    /// their own gets their keyboard back; words that were written for them are read first, over the room
    /// the keyboard would take, unless the keys are not on the glass and take none.
    func takePenBack(toWrite: Bool) {
        defer { isPenLent = false }
        guard isPenLent, viewIfLoaded?.window != nil, cover == nil else { return }
        guard toWrite || HardwareKeys.shared.areAttached else { return }
        promptView.becomeFirstResponder()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        holdFocus()
        StudioScreen.standing = self
        StudioNotices.shared.lookAgain()
        UIMenuSystem.main.setNeedsRebuild()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isPenLent = false
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard presentedViewController == nil else { return }
        if StudioScreen.standing === self { StudioScreen.standing = nil }
        UIMenuSystem.main.setNeedsRebuild()
    }

    /// Takes the focus for the keys, unless the words have it.
    func holdFocus() {
        guard !promptView.isFirstResponder, cover == nil else { return }
        becomeFirstResponder()
    }

    override var canBecomeFirstResponder: Bool { true }

    /// The screen holds the focus for its keys and has nothing to type into. A menu that opens asks for a
    /// keyboard on behalf of whoever holds the focus, to pick a row by typing, and an empty one is all it
    /// gets: the real one would lie over the menu.
    override var inputView: UIView? { isFirstResponder ? noKeyboard : nil }

    /// The keys pressed with nothing held: the arrows go along the shelf, Delete takes away and Escape
    /// closes. While the words are being written only Escape is not theirs. The others are the menu
    /// bar's, which finds them wherever the focus is.
    override var keyCommands: [UIKeyCommand]? {
        let writing = promptView.isFirstResponder
        return keys.filter { $0.isBare && (!writing || $0 == .close) && offers($0) }.map { key in
            let command = key.command(titled: title(of: key))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }

    @objc func studioKey(_ command: UICommand) {
        guard let key = StudioKey(command), offers(key) else { return }
        perform(key)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        guard action == #selector(studioKey(_:)) else {
            return super.canPerformAction(action, withSender: sender)
        }
        return (sender as? UICommand).flatMap { StudioKey($0) }.map(offers) ?? true
    }

    override func validate(_ command: UICommand) {
        super.validate(command)
        guard let key = StudioKey(command) else { return }
        command.title = title(of: key)
        command.attributes = offers(key) ? [] : .disabled
    }

    /// The screen's own menu in an iPad's menu bar and in the list a held ⌘ brings up. A key pressed
    /// with nothing held is named here without its key, which would otherwise be taken out of the
    /// words somebody is writing.
    static func menuBar() -> UIMenu? {
        guard let standing else { return nil }
        let sections: [[StudioKey]] = [
            [.generate, .several, .again, .stop], [.enhance, .editThis],
            [.previousTile, .nextTile, .open], [.save, .remove], [.imageLane, .videoLane],
        ]
        return UIMenu(
            title: standing.title ?? ImageGenSurface.title,
            children: sections.map { section in
                UIMenu(
                    options: .displayInline,
                    children: section.filter(standing.keys.contains).map { key in
                        let title = standing.title(of: key)
                        guard key.isBare else { return key.command(titled: title) }
                        return UICommand(
                            title: title, action: #selector(studioKey(_:)), propertyList: key.rawValue)
                    })
            })
    }
}
