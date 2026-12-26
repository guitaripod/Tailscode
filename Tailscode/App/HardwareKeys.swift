import GameController
import TailscodeCore
import UIKit

/// A hardware keyboard resolves through the same `ShortcutSet` as the desktops: `UIPress` is
/// translated into the registry's GDK-numbered `KeyChord` space, the rebinding file is honored,
/// two-key sequences work, and conflicts are reported on the cheatsheet. ⌘ chords are left to
/// the system on purpose, exactly as the Mac leaves them to its menu bar.
enum UIKeyChords {
    static func chord(for press: UIPress) -> KeyChord? {
        guard let key = press.key else { return nil }
        guard !key.modifierFlags.contains(.command) else { return nil }
        var state: UInt32 = 0
        if key.modifierFlags.contains(.control) { state |= KeyChord.controlMask }
        if key.modifierFlags.contains(.shift) { state |= KeyChord.shiftMask }
        if key.modifierFlags.contains(.alternate) { state |= KeyChord.altMask }
        let keyval: UInt32
        switch key.keyCode {
        case .keyboardEscape: keyval = Keymap.escape
        case .keyboardReturnOrEnter, .keypadEnter: keyval = Keymap.enter
        case .keyboardTab: keyval = Keymap.tab
        case .keyboardUpArrow: keyval = Keymap.up
        case .keyboardDownArrow: keyval = Keymap.down
        case .keyboardLeftArrow: keyval = 0xFF51
        case .keyboardRightArrow: keyval = 0xFF53
        case .keyboardDeleteOrBackspace: keyval = Keymap.backspace
        case .keyboardSpacebar: keyval = 0x20
        case .keyboardPageUp: keyval = Keymap.pageUp
        case .keyboardPageDown: keyval = Keymap.pageDown
        case .keyboardHome: keyval = Keymap.home
        case .keyboardEnd: keyval = Keymap.end
        default:
            guard let scalar = key.charactersIgnoringModifiers.unicodeScalars.first,
                scalar.value >= 0x20
            else { return nil }
            keyval = scalar.value
        }
        return KeyChord.canonical(keyval: keyval, state: state)
    }
}

/// What a screen must answer to take part: which context its keys land in, and what it does
/// about an action. Returning false lets the press fall through to the system untouched.
@MainActor
protocol KeyActionHost: UIViewController {
    var keyContext: KeyContext { get }
    var keyAwaitingApproval: Bool { get }
    func performKeyAction(_ action: KeyAction) -> Bool
}

extension KeyActionHost {
    var keyAwaitingApproval: Bool { false }

    /// Whether a screen others are pushed over may take the keys, which it leaves alone while a finger slides the
    /// one over it away: iOS 26 asks the screen underneath first when that is broken off, and the keyboard on its
    /// way back to the one on top is gone from the glass for a moment.
    var mayTakeKeys: Bool {
        guard HardwareKeys.shared.areAttached else { return false }
        guard let slide = transitionCoordinator else { return true }
        return !slide.isInteractive && !slide.isCancelled
    }

    /// The shared entry point every host's `pressesBegan` calls: true when the press was spent
    /// here — as an action or as the first half of a sequence — false when it should continue
    /// up the responder chain.
    func handleKeyPresses(_ presses: Set<UIPress>) -> Bool {
        guard let press = presses.first(where: { $0.key != nil }),
            let chord = UIKeyChords.chord(for: press)
        else { return false }
        return KeyBridge.shared.handle(
            chord, context: keyContext, awaitingApproval: keyAwaitingApproval
        ) { [weak self] action in
            self?.performKeyAction(action) ?? false
        }
    }
}

/// Whether there are keys to press besides the ones on the glass, which is the only time a screen with nothing
/// to type into holds the focus.
///
/// A menu that opens asks for a keyboard on behalf of whoever holds the focus, to pick a row by typing. With no
/// keyboard attached iOS brings up the one on the glass, over the menu, the message box and the pills on it,
/// so a press on any of them looked like a press on nothing.
@MainActor
final class HardwareKeys: NSObject {
    static let shared = HardwareKeys()

    private(set) var areAttached = GCKeyboard.coalesced != nil
    /// The screen that last asked for the keys, which has them once there are any.
    fileprivate weak var waiting: UIViewController?

    private let nothing = UIView()

    /// The keyboard of a screen that holds the focus for its keys alone: an empty one, for a keyboard that is said
    /// to be attached and is not, as a presenter's remote or the simulator says it, would have the menus bring
    /// the one on the glass up again.
    func blank(for responder: UIResponder) -> UIView? { responder.isFirstResponder ? nothing : nil }

    private override init() {
        super.init()
        for name in [Notification.Name.GCKeyboardDidConnect, .GCKeyboardDidDisconnect] {
            NotificationCenter.default.addObserver(self, selector: #selector(moved), name: name, object: nil)
        }
    }

    @objc private func moved(_ news: Notification) { note(attached: news.name == .GCKeyboardDidConnect) }

    /// Hands the keys to the screen in front as a keyboard is attached, and takes them back as it leaves.
    func note(attached: Bool) {
        guard attached != areAttached else { return }
        areAttached = attached
        guard let waiting, waiting.viewIfLoaded?.window != nil else { return }
        if !attached {
            if waiting.isFirstResponder { waiting.resignFirstResponder() }
        } else if waiting.presentedViewController == nil {
            waiting.takeKeys()
        }
    }
}

extension UIViewController {
    /// Takes the keys as the screen appears, unless somebody is writing on another: a column that slides in beside
    /// a conversation as an iPad turns would take the keyboard from under the message.
    func takeKeys() {
        HardwareKeys.shared.waiting = self
        guard !UIResponder.isAnyoneWriting else { return }
        becomeFirstResponder()
    }

    /// Takes the keys whoever has them.
    func seizeKeys() {
        HardwareKeys.shared.waiting = self
        becomeFirstResponder()
    }
}

extension UIResponder {
    private static weak var found: UIResponder?

    /// Whatever has the keys now.
    fileprivate static var first: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(answerAsFirst), to: nil, from: nil, for: nil)
        return found
    }

    /// Whether somebody is writing. With no field in hand the window answers for having the keys.
    static var isAnyoneWriting: Bool { first is any UIKeyInput }

    @objc private func answerAsFirst() { UIResponder.found = self }
}

/// One shortcut set and one pending-sequence state for the whole app, reloadable the same way
/// the desktops reload theirs.
@MainActor
final class KeyBridge {
    static let shared = KeyBridge()

    private(set) var shortcuts = ShortcutSet.load()
    private var pending: [KeyChord] = []

    func reload() {
        shortcuts = ShortcutSet.load()
        pending = []
    }

    func handle(
        _ chord: KeyChord, context: KeyContext, awaitingApproval: Bool,
        perform: (KeyAction) -> Bool
    ) -> Bool {
        switch shortcuts.resolve(
            chord, context: context, pending: pending, awaitingApproval: awaitingApproval)
        {
        case .run(let action):
            pending = []
            return perform(action)
        case .pending(let chords):
            let leads = shortcuts.continuations(after: chords, context: context).contains { Self.handledOnIOS($0.action) }
            pending = leads ? chords : []
            return leads
        case .unbound:
            pending = []
            return false
        }
    }

    /// While a text view is first responder the text system consumes presses before
    /// `pressesBegan` can see them, and only a registered `UIKeyCommand` is consulted first —
    /// so the insert context rides key commands. Plain printable keys are deliberately
    /// excluded: they must keep typing; what remains is the deliberate chords plus Escape.
    /// `unanswered` are the ones a screen has nothing to do for, which stay the text system's there.
    func insertKeyCommands(action: Selector, unanswered: [KeyAction] = []) -> [UIKeyCommand] {
        (shortcuts.actions[.insert] ?? [:]).compactMap { token, keyAction in
            guard !token.contains(","), Self.handledOnIOS(keyAction), !unanswered.contains(keyAction) else { return nil }
            return Self.keyCommand(
                forToken: token, action: action, title: Self.title(of: keyAction))
        }
    }

    /// What the registry calls an action, so the overlay shown while ⌘ is held lists the verb and
    /// not an empty row. Two of its names promise what only the desktops do with the key.
    static func title(of action: KeyAction) -> String {
        switch action {
        case .toggleHelp: String(localized: "Keyboard shortcuts")
        case .commandPalette: String(localized: "Slash commands")
        default: ShortcutRegistry.all.first { $0.action == action }?.title ?? ""
        }
    }

    static func keyCommand(
        forToken token: String, action: Selector, title: String = ""
    ) -> UIKeyCommand? {
        guard let chord = chord(forToken: token) else { return nil }
        var flags: UIKeyModifierFlags = []
        if chord.control { flags.insert(.control) }
        if chord.shift { flags.insert(.shift) }
        if chord.alt { flags.insert(.alternate) }
        let input: String
        switch chord.keyval {
        case Keymap.enter: input = "\r"
        case Keymap.escape: input = UIKeyCommand.inputEscape
        case Keymap.tab: input = "\t"
        case Keymap.up: input = UIKeyCommand.inputUpArrow
        case Keymap.down: input = UIKeyCommand.inputDownArrow
        case 0xFF51: input = UIKeyCommand.inputLeftArrow
        case 0xFF53: input = UIKeyCommand.inputRightArrow
        default:
            guard let scalar = Unicode.Scalar(chord.keyval), chord.keyval >= 0x20,
                chord.keyval < 0xFF00
            else { return nil }
            input = String(Character(scalar))
        }
        if flags.isEmpty, input != UIKeyCommand.inputEscape { return nil }
        let command = UIKeyCommand(
            title: title, action: action, input: input, modifierFlags: flags, propertyList: token)
        command.wantsPriorityOverSystemBehavior = true
        return command
    }

    static func chord(forToken token: String) -> KeyChord? {
        let pieces = token.split(separator: ":", maxSplits: 1)
        guard pieces.count == 2, let keyval = UInt32(pieces[1]) else { return nil }
        var state: UInt32 = 0
        if pieces[0].contains("c") { state |= KeyChord.controlMask }
        if pieces[0].contains("s") { state |= KeyChord.shiftMask }
        if pieces[0].contains("a") { state |= KeyChord.altMask }
        return KeyChord.canonical(keyval: keyval, state: state)
    }

    /// The actions this platform can mean: panes, zoom, focus cycling and working everything without
    /// a pointer belong to windowed desktops; everything else has an iOS answer somewhere.
    static func handledOnIOS(_ action: KeyAction) -> Bool {
        switch action {
        case .focus, .cycleForward, .cycleBackward, .toggleFiles,
            .toggleTerminal, .zoomIn, .zoomOut, .zoomReset, .splitPane, .splitAtTerminal,
            .closeSplit, .focusSplit, .zoomSplit, .equalizeSplits, .exchangeSplit, .cycleSplit,
            .promoteSplit, .rotateSplits, .moveSplitToEdge, .resizeSplit, .arrangeSplits, .pinSplit,
            .parkSplit, .showHints, .toggleKeyCaps, .chatMenu, .chatActions, .filterMenu, .attach, .call,
            .openMasters, .openSchedules, .openServers, .openUpdates, .openUsage, .openSettings, .openChat,
            .chatBack, .chatForward, .toggleAppearance, .toggleFullscreen, .toggleCompactTools, .toggleVimComposer:
            return false
        default:
            return true
        }
    }
}

/// The help overlay, derived from the effective bindings — overrides included — with the config
/// path and any conflicts the rebinding file produced. Reachable from Settings and from `?`.
@MainActor
final class ShortcutCheatsheetViewController: UIViewController {
    private struct Row: Hashable {
        let keys: String
        let what: String
    }

    private enum Section: Hashable {
        case category(String)
    }

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Row>!

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Keyboard shortcuts")
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })

        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.headerMode = .supplementary
        config.footerMode = .supplementary
        collectionView = UICollectionView(
            frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config))
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        configureDataSource()
        applySnapshot()
    }

    private var sections: [(title: String, rows: [Row])] {
        let set = KeyBridge.shared.shortcuts
        var result: [(String, [Row])] = []
        for category in ShortcutCategory.allCases {
            var rows: [Row] = []
            for definition in ShortcutRegistry.all
            where definition.category == category && KeyBridge.handledOnIOS(definition.action) {
                let keys = set.effective[definition.id] ?? []
                guard !keys.isEmpty else { continue }
                rows.append(
                    Row(keys: keys.joined(separator: " / "), what: KeyBridge.title(of: definition.action)))
            }
            if !rows.isEmpty { result.append((category.title, rows)) }
        }
        return result
    }

    private func configureDataSource() {
        let cell = UICollectionView.CellRegistration<SurfaceListCell, Row> {
            cell, _, row in
            var content = UIListContentConfiguration.valueCell()
            content.text = row.what
            content.textProperties.font = Theme.Ramp.font(.answer)
            content.secondaryText = row.keys
            content.secondaryTextProperties.font = .monospacedSystemFont(
                ofSize: Theme.Ramp.font(.panelLabel).pointSize, weight: .regular)
            content.secondaryTextProperties.color = Theme.Color.secondaryLabel
            cell.contentConfiguration = content
        }
        let titles = sections.map(\.title)
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { view, _, indexPath in
            var content = UIListContentConfiguration.groupedHeader()
            content.text = indexPath.section < titles.count ? titles[indexPath.section] : nil
            view.contentConfiguration = content
        }
        let sectionCount = sections.count
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { view, _, indexPath in
            var content = UIListContentConfiguration.groupedFooter()
            if indexPath.section == sectionCount - 1 {
                let issues = KeyBridge.shared.shortcuts.issues
                var lines = [
                    String(
                        localized:
                            "Rebind any of these by id in keybindings.json — in this app's folder in Files."
                    )
                ]
                if !issues.isEmpty { lines.append(issues.joined(separator: " · ")) }
                content.text = lines.joined(separator: "\n")
            }
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) {
            collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: row)
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionHeader
                ? collectionView.dequeueConfiguredReusableSupplementary(
                    using: header, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(
                    using: footer, for: indexPath)
        }
    }

    private func applySnapshot() {
        ShortcutSet.ensureConfigFile()
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        for section in sections {
            snapshot.appendSections([.category(section.title)])
            snapshot.appendItems(section.rows, toSection: .category(section.title))
        }
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    static func present(from presenter: UIViewController) {
        let nav = UINavigationController(rootViewController: ShortcutCheatsheetViewController())
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.large(), .medium()]
            sheet.prefersGrabberVisible = true
        }
        presenter.present(nav, animated: true)
    }
}
