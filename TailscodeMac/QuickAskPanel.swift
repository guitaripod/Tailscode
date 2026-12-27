import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

/// The quick-ask surface, drawn as a palette: a borderless sheet of glass that arrives over whatever
/// was in front, the question as its largest thing, and everything else in the order a hand
/// reaches for it. Under the question one row of pills names where it goes — the machine, the
/// model at its level, what can be handed over — and changes any of it in one press; under that,
/// the list (`QuickAskMenu`): what was just copied with its errands, the person's actions, what is
/// waiting for later and what was asked here, walked with ↑↓ and run with Return, the first nine
/// on ⌘1…⌘9. Typing turns the list into the verbs for the words typed — ↓ from the last line steps
/// into them, ⌘1… picks one — and the foot says in one line of keys what the keys do for the box
/// as it is now. The panel is the person's to size and move: it opens under the pointer, the head
/// of the question box where the pointer is, at the size it was last given
/// (`QuickAskPlacementStore`), and the list takes whatever height the question and the foot leave
/// it.
/// Return is still the whole ceremony: the words and anything attached go out as a new
/// conversation with no project on the machine named in the pill, and the panel stays only long
/// enough for that machine to answer, so a failed mint keeps the question in hand. The aim is the
/// quick ask's own: `QuickAskDefaults` remembers where the last ask went and which model answered,
/// per server and beside the composer's memory rather than inside it.
///
/// It is a composer, so a slash means here what it means in a chat: the aimed machine's own
/// catalog, minus the commands that read a transcript the mint has yet to write, ranked and walked
/// the way the chat's box ranks and walks it — and what is typed leaves as the decision
/// `QuickAskSend` made rather than as the word it was typed as.
///
/// Model and effort are one decision here as they are in the chat's box, so the aim's second
/// half is the composer's own dial: one `DialPill` wearing the model's word and the level's heat,
/// the wheel over it and ⌃⌥↑↓ stepping the level without opening anything. A press opens the
/// party (`PartyPopover`, the very six slots the chat's pill opens — one party, this device's, not
/// a copy), and a slot taken aims the question at that model, that level and that machine as one
/// decision; ⌃⌥1-6 and the ring do the same without opening it. ⌥-press or ⌥M/⌥E opens
/// `ModelDialPopover` — the shortlist beside the ladder — over the quick ask's own memory rather
/// than the server's.
///
/// The panel is built once and kept: closing puts it away (`standby`) and the next summon brings it
/// back with what that summon knows (`arrive`), so a chord costs placing and showing a panel rather
/// than building one.
///
/// It is a surface over the desktop rather than a window of the app. A non-activating panel at the
/// floating level joins the Space the person is on and answers over a full-screen program; the
/// summon never raises the app's own window, and the program the person came from is put back in
/// front the moment the box goes without opening a conversation (`MacFocus`). Prompting is a
/// question over the work, not a visit to another app.
@MainActor
final class QuickAskPanel: NSPanel {
    private(set) static weak var frontmost: QuickAskPanel?
    /// The panel while it is put away, built and laid out, waiting for the next summon.
    private static var standby: QuickAskPanel?

    let editor = PromptEditor(placeholder: Localized.text("Ask anything…"))
    /// The mark at the head of the question box: the point of the panel the pointer lands on.
    let spark = NSImageView(
        image: NSImage(systemSymbolName: "sparkle", accessibilityDescription: nil) ?? NSImage())
    let machinePill: QuickAskMachinePill
    let dialPill = DialPill()
    let vimBadge = VimBadgeView()
    let attachButton = SymbolChip()
    let screenButton = SymbolChip()
    let sendButton = QuickAskSendButton()
    let chips = AttachmentChips()
    let status = NSTextField(wrappingLabelWithString: "")
    let starters = NSStackView()
    let listScroll = NSScrollView()
    /// What the list and the terminal's drawer share: the drawer rises over the list rather than
    /// moving it, so a question and its foot of keys stay exactly where they were.
    let listWell = NSView()
    let terminalChip = SymbolChip()
    let listRule = NSBox()
    let footKeys = NSStackView()
    let chordLabel = NSTextField(labelWithString: "")
    /// The card inside the glass, pinned to it edge to edge, so the panel's size is the card's and
    /// what the card needs at least is what the panel can be made no smaller than.
    var card: NSView?
    var menuItems: [QuickAskMenuItem] = []
    var menuRows: [QuickAskRowView] = []
    /// The list as drawn for each state of the box on each machine, kept so going back to one costs
    /// nothing.
    var starterPages: [QuickAskStarterPage.Key: QuickAskStarterPage] = [:]
    /// The keys the foot was last drawn with, so a redraw that says the same thing builds nothing.
    var footShown: [QuickAskFooter.Key] = []
    var menuCursor = QuickAskMenuCursor()
    /// Whether the list was last drawn for a typed box, so it is redrawn as the verbs or as
    /// everything only when that flips.
    var typingShown: Bool?
    let completion = CompletionPopover(inGlass: true)
    var servers: [ConnectionProfile]
    var recents: [SessionEntry]
    var attachments: [PendingAttachment] = []
    var offered: [QuickAskStarter] = []
    /// What the pasteboard was last seen holding, as far as it could be told without reading it,
    /// and the change count that names it.
    var clipboard: (holding: QuickAskClipboardHolding, fingerprint: String)?
    var copied: QuickAskCopied?
    var picks: [QuickAskMenuItem] = []
    var commands: [AgentCommand] = []
    var completionMatches: [SlashMatch] = []
    var completionCursor = 0
    var pastedImageCount = 0
    var asking = false
    var draftProfileID: String?
    var keyMonitor: Any?
    var releaseMonitor: Any?
    /// The panel is a surface, not a window: the click that moves to something else puts it away,
    /// unless what took the keyboard is this app's own sheet or popover.
    var resignObserver: NSObjectProtocol?
    /// Closing tears down the panel's bookkeeping, and the resign that closing itself causes must
    /// not run it a second time.
    private var isClosing = false
    let dictationEngines: MacDictationEngines
    private(set) lazy var dictation = MacDictationController(host: self, engines: dictationEngines)
    /// Set once the panel has been put under the pointer, so a panel that never stood on a screen —
    /// one a self-test made — never overwrites the size the person keeps it at.
    var isPlaced = false
    var chosenSize: NSSize?
    var roomScheduled = false
    /// The card's room as the panel last measured it — the width it was solved at, the status
    /// line and the chips it held — with the height the card needed. A keystroke that asks for
    /// room the panel already has costs a comparison rather than four layout passes.
    var roomAsked: (room: QuickAskRoom, needed: CGFloat)?
    var liveResizeObserver: NSObjectProtocol?
    var modelSheet: ModelChooserSheet?
    var dialPopover: ModelDialPopover?
    var dialClosedAt: Date?
    var partyPopover: PartyPopover?
    var keptParty: PartyPopover?
    var readying: Task<Void, Never>?
    var makeRoomPopover: PartyPopover?
    var partyClosedAt: Date?
    /// The shell, built the first time the aim's Terminal chip is pressed and put down with the
    /// panel. While it is up its drawer covers the list from the foot rather than moving it.
    var terminalDrawer: QuickAskTerminalDrawer?
    var terminalUp = false
    var terminalHeightConstraint: NSLayoutConstraint?
    /// Which raise the slide-down belongs to, so a drawer opened again before the last one has
    /// finished going does not let go of the shell it just picked up.
    var terminalVisit = 0
    var shortcuts = ShortcutSet.load()
    var catalogWatch: Task<Void, Never>?
    var watchedServerID: String?
    var commandFetch: Task<Void, Never>?
    var onAsk:
        (String, QuickAskSend, [PendingAttachment], @escaping @MainActor (NewChatFailure?) -> Void)
            -> Void
    var onResume: (SessionEntry) -> Void
    var onAskParty: (QuickAskPartySend, @escaping @MainActor (NewChatFailure?) -> Void) -> Void
    /// Which summon the panel is serving. A mint answers long after its Return, and the panel it
    /// answers may by then have been put away and brought back for another question.
    var visit = 0
    /// The aim an action moved for one question, put back once the question has left.
    var hold: QuickAskAimHold?
    /// An action part way through fetching what its template names.
    var gathering: QuickAskGathering?
    var actionsObserver: NSObjectProtocol?
    var laterObserver: NSObjectProtocol?
    var actionSheet: QuickAskActionSheet?
    /// The constraints that stand the mark and the buttons level with the box's first line, kept
    /// so a type-scale change moves them with the words.
    private var lanes: [(middle: NSLayoutConstraint, height: NSLayoutConstraint, width: NSLayoutConstraint?)] = []

    static func present(
        over window: NSWindow?, servers: [ConnectionProfile], preferredServer: String?,
        recents: [SessionEntry],
        onAsk: @escaping (
            String, QuickAskSend, [PendingAttachment], @escaping @MainActor (NewChatFailure?) -> Void
        ) -> Void,
        onResume: @escaping (SessionEntry) -> Void,
        onAskParty: @escaping (QuickAskPartySend, @escaping @MainActor (NewChatFailure?) -> Void)
            -> Void
    ) {
        guard !servers.isEmpty else { return }
        if let frontmost, frontmost.isVisible { frontmost.close() }
        let panel =
            standby
            ?? QuickAskPanel(
                servers: servers, preferredServer: preferredServer, recents: recents, onAsk: onAsk,
                onResume: onResume, onAskParty: onAskParty)
        standby = nil
        panel.arrive(
            servers: servers, preferredServer: preferredServer, recents: recents, onAsk: onAsk,
            onResume: onResume, onAskParty: onAskParty)
        panel.place(at: NSEvent.mouseLocation, near: window)
        panel.makeKeyAndOrderFront(nil)
        panel.readyPickers()
        panel.editor.focus()
        frontmost = panel
        DispatchQueue.main.async { [weak panel] in
            guard let panel, panel.isVisible, NSApp.isActive, !panel.isKeyWindow else { return }
            panel.makeKey()
            panel.editor.focus()
        }
    }

    /// Builds the panel ahead of the first summon and keeps it out of sight.
    static func prepare(
        over window: NSWindow?, servers: [ConnectionProfile], preferredServer: String?,
        recents: [SessionEntry],
        onAsk: @escaping (
            String, QuickAskSend, [PendingAttachment], @escaping @MainActor (NewChatFailure?) -> Void
        ) -> Void,
        onResume: @escaping (SessionEntry) -> Void,
        onAskParty: @escaping (QuickAskPartySend, @escaping @MainActor (NewChatFailure?) -> Void)
            -> Void
    ) {
        guard frontmost == nil, standby == nil, !servers.isEmpty else { return }
        let panel = QuickAskPanel(
            servers: servers, preferredServer: preferredServer, recents: recents, onAsk: onAsk,
            onResume: onResume, onAskParty: onAskParty)
        panel.unwatch()
        panel.commandFetch?.cancel()
        panel.catalogWatch?.cancel()
        standby = panel
    }

    /// Brings the panel up for one summon, with what that summon knows: the machines, the chats it
    /// can reopen, what sending does, the draft filed under the machine it aims at, and whatever
    /// the pasteboard holds now.
    func arrive(
        servers: [ConnectionProfile], preferredServer: String?, recents: [SessionEntry],
        onAsk: @escaping (
            String, QuickAskSend, [PendingAttachment], @escaping @MainActor (NewChatFailure?) -> Void
        ) -> Void,
        onResume: @escaping (SessionEntry) -> Void,
        onAskParty: @escaping (QuickAskPartySend, @escaping @MainActor (NewChatFailure?) -> Void)
            -> Void
    ) {
        visit += 1
        self.servers = servers
        self.recents = recents
        self.onAsk = onAsk
        self.onResume = onResume
        self.onAskParty = onAskParty
        aimedServerID = QuickAskDefaults.target(
            among: servers.map(\.id), fallback: preferredServer)
        machinePill.reload(servers: servers)
        shortcuts = ShortcutSet.load()
        editor.applyPreferences()
        alignHead()
        terminalDrawer?.applyTypeScale()
        vimBadge.restyle()
        watch()
        restoreDraft()
        clipboard = Self.detectClipboard()
        refreshAim()
        refreshCommands()
    }

    init(
        servers: [ConnectionProfile], preferredServer: String?, recents: [SessionEntry],
        onAsk: @escaping (
            String, QuickAskSend, [PendingAttachment], @escaping @MainActor (NewChatFailure?) -> Void
        ) -> Void,
        onResume: @escaping (SessionEntry) -> Void,
        onAskParty: @escaping (QuickAskPartySend, @escaping @MainActor (NewChatFailure?) -> Void)
            -> Void,
        dictationEngines: MacDictationEngines = .shared
    ) {
        self.dictationEngines = dictationEngines
        self.servers = servers
        self.recents = recents
        self.onAsk = onAsk
        self.onResume = onResume
        self.onAskParty = onAskParty
        self.machinePill = QuickAskMachinePill(servers: servers)
        super.init(
            contentRect: NSRect(
                x: 0, y: 0, width: QuickAskGeometry.defaultWidth,
                height: QuickAskGeometry.defaultHeight),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: false)
        title = Localized.text("Quick ask")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(kind)?.isHidden = true
        }
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isFloatingPanel = true
        isReleasedWhenClosed = false
        level = .floating
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentMinSize = NSSize(
            width: QuickAskGeometry.minimumWidth, height: QuickAskGeometry.minimumHeight)

        editor.isBare = true
        editor.onChanged = { [weak self] in
            if let self, !self.asking, !self.status.isHidden { self.setStatus("") }
            self?.releaseHoldIfEmptied()
            self?.stashDraft()
            self?.refreshStarterVisibility()
            self?.updateSlashCompletion()
            self?.refreshAura()
            self?.renderTyping()
            self?.refreshSend()
        }
        editor.onPaste = { [weak self] in self?.takeClipboard() ?? false }
        editor.onCanPaste = { PasteboardPicture.holds(.general) }
        wireVim()
        editor.onFieldHeightChanged = { [weak self] in self?.boxGrew() }

        aimedServerID = QuickAskDefaults.target(
            among: servers.map(\.id), fallback: preferredServer)
        machinePill.onPick = { [weak self] id in
            guard let self, id != self.aimedServerID else { return }
            self.aim(at: id)
            self.refreshAim()
            self.editor.focus()
        }

        dialPill.onPress = { [weak self] in self?.pressModelPill() }
        dialPill.onNear = { [weak self] in self?.readyPickers(after: .zero) }
        dialPill.onStep = { [weak self] delta in self?.stepEffort(by: delta) }
        dialPill.onRestate = { [weak self] in self?.refreshAim() }
        dialPill.usage = Localized.text(
            "The model the question runs on and how hard it thinks — scroll to step the effort")

        for (chip, title, symbol, action) in [
            (attachButton, Localized.text("Attach"), "paperclip", #selector(pickAttachments)),
            (screenButton, Localized.text("Screen"), "rectangle.dashed", #selector(grabScreenPressed)),
        ] {
            chip.symbol = symbol
            chip.text = title
            chip.setAccessibilityLabel(title)
            chip.target = self
            chip.action = action
            chip.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        screenButton.toolTip = Localized.text("Drag over part of the screen")
        machinePill.answers(to: "tab", .always)
        dialPill.answers(to: "alt+m", .always)
        attachButton.wears("composer.attach")
        screenButton.answers(toCommand: "⇧⌘S")
        terminalChip.wears("pane.terminal")

        sendButton.target = self
        sendButton.action = #selector(submit)

        status.font = MacTheme.Ramp.font(.panelFootnote)
        status.textColor = MacTheme.Color.accent
        status.isSelectable = false
        status.maximumNumberOfLines = 0
        status.isHidden = true

        starters.orientation = .vertical
        starters.alignment = .leading
        starters.spacing = 1
        starters.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 10, right: 10)
        starters.translatesAutoresizingMaskIntoConstraints = false
        listScroll.contentView = QuickAskTopClip()
        listScroll.documentView = starters
        listScroll.drawsBackground = false
        listScroll.hasVerticalScroller = true
        listScroll.autohidesScrollers = true
        listScroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            starters.leadingAnchor.constraint(equalTo: listScroll.contentView.leadingAnchor),
            starters.trailingAnchor.constraint(equalTo: listScroll.contentView.trailingAnchor),
            starters.topAnchor.constraint(equalTo: listScroll.contentView.topAnchor),
        ])
        listWell.translatesAutoresizingMaskIntoConstraints = false
        listWell.wantsLayer = true
        listWell.layer?.masksToBounds = true
        listWell.addSubview(listScroll)
        listScroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            listScroll.leadingAnchor.constraint(equalTo: listWell.leadingAnchor),
            listScroll.trailingAnchor.constraint(equalTo: listWell.trailingAnchor),
            listScroll.topAnchor.constraint(equalTo: listWell.topAnchor),
            listScroll.bottomAnchor.constraint(equalTo: listWell.bottomAnchor),
        ])
        listWell.setContentHuggingPriority(.init(1), for: .vertical)
        listWell.setContentCompressionResistancePriority(.init(1), for: .vertical)
        listWell.heightAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true

        chips.onRemove = { [weak self] id in
            guard let self else { return }
            for gone in self.attachments where gone.id == id { UploadLauncher.drop(gone, on: self.targetBackend) }
            self.attachments.removeAll { $0.id == id }
            self.syncAttachments()
        }
        chips.onStudio = { [weak self] attachment, errand in
            StudioCourier.carry(attached: attachment, for: errand, in: nil) { [weak self] in self?.setStatus($0) }
        }

        completion.hasProject = false
        completion.onPick = { [weak self] command in self?.accept(command) }

        spark.symbolConfiguration = .init(pointSize: 17, weight: .semibold)
        spark.contentTintColor = MacTheme.Color.accent
        spark.setContentHuggingPriority(.required, for: .horizontal)
        let actions = NSStackView(views: [dictation.button, sendButton])
        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = 6
        actions.setContentHuggingPriority(.required, for: .horizontal)
        let sparkLane = lane(holding: spark, width: QuickAskList.tileSide)
        let field = NSStackView(views: [sparkLane, editor, lane(holding: actions, width: nil)])
        field.orientation = .horizontal
        field.alignment = .top
        field.spacing = 10
        field.setCustomSpacing(6, after: sparkLane)

        terminalChip.symbol = "terminal"
        terminalChip.text = QuickAskTerminal.chip
        terminalChip.setAccessibilityLabel(QuickAskTerminal.chip)
        terminalChip.toolTip = QuickAskTerminal.usage
        terminalChip.setContentCompressionResistancePriority(.required, for: .horizontal)
        terminalChip.onTap = { [weak self] in self?.toggleTerminal() }

        let slack = NSView()
        slack.setContentHuggingPriority(.init(1), for: .horizontal)
        slack.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let aim = NSStackView(views: [
            machinePill, dialPill, attachButton, screenButton, slack, vimBadge, terminalChip,
        ])
        aim.orientation = .horizontal
        aim.spacing = 6

        let head = NSStackView(views: [field, completion, aim, chips, status])
        head.orientation = .vertical
        head.alignment = .leading
        head.spacing = 10
        head.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 14, right: 18)

        listRule.boxType = .separator
        let footRule = NSBox()
        footRule.boxType = .separator
        footKeys.orientation = .horizontal
        footKeys.spacing = 12
        chordLabel.font = MacTheme.Ramp.font(.panelFootnote)
        chordLabel.textColor = MacTheme.Color.tertiaryLabel
        let footSlack = NSView()
        footSlack.setContentHuggingPriority(.init(1), for: .horizontal)
        footSlack.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let foot = NSStackView(views: [footKeys, footSlack, chordLabel])
        foot.orientation = .horizontal
        foot.distribution = .fill
        foot.edgeInsets = NSEdgeInsets(top: 9, left: 18, bottom: 11, right: 18)
        holdMargins(of: foot, around: footKeys)
        chordLabel.centerYAnchor.constraint(equalTo: footKeys.centerYAnchor).isActive = true

        let column = QuickAskDropView(views: [head, listRule, listWell, footRule, foot])
        column.orientation = .vertical
        column.alignment = .leading
        column.distribution = .fill
        column.spacing = 0
        for view in [head, listRule, footRule, foot] {
            view.setContentHuggingPriority(.defaultHigh, for: .vertical)
            view.setContentCompressionResistancePriority(.required, for: .vertical)
        }
        column.onDrop = { [weak self] urls in self?.attach(paths: urls.map(\.path)) }
        column.onDropImage = { [weak self] image in self?.takePicture(image) }
        column.registerForDraggedTypes([.fileURL, .png, .tiff])
        for view in [head, listRule, listWell, footRule, foot] {
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        for view in [field, aim, status] {
            view.widthAnchor.constraint(equalTo: head.widthAnchor, constant: -36).isActive = true
        }
        starters.widthAnchor.constraint(equalTo: listScroll.widthAnchor).isActive = true
        card = column
        let glass = MacTheme.glass(around: column, cornerRadius: 20)
        column.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            column.topAnchor.constraint(equalTo: glass.topAnchor),
            column.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
        ])
        contentView = glass
        clipboard = Self.detectClipboard()
        refreshAim()
        refreshCommands()
        watch()
    }

    /// What reaches into the panel while it is up: its keys, the person's actions and waiting
    /// questions changing elsewhere, and a resize by hand finishing.
    private func watch() {
        unwatch()
        installMonitor()
        actionsObserver = NotificationCenter.default.addObserver(
            forName: QuickAskActions.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.renderStarters() }
        }
        liveResizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didEndLiveResizeNotification, object: self, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.sizeChosen() }
        }
        laterObserver = NotificationCenter.default.addObserver(
            forName: QuickAskLaterStore.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.asking else { return }
                self.renderStarters()
            }
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: self, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !NSApp.isActive, self.isVisible else { return }
                self.close()
            }
        }
    }

    /// A centred horizontal stack keeps its top and bottom insets only as a wish, so the list above
    /// the foot squeezed it two points shorter than its keys and their margins and the bottom
    /// margin was the one cut. The keys hold both margins outright; the list gives the two points.
    private func holdMargins(of stack: NSStackView, around keys: NSView) {
        NSLayoutConstraint.activate([
            keys.topAnchor.constraint(equalTo: stack.topAnchor, constant: stack.edgeInsets.top),
            stack.bottomAnchor.constraint(equalTo: keys.bottomAnchor, constant: stack.edgeInsets.bottom),
        ])
    }

    /// How faint a control is while a question is out and it cannot be pressed.
    static let heldAlpha: CGFloat = 0.5

    /// The aim's controls while a question is out: none of them can be pressed, and each fades so
    /// it does not look as if it could, since a chip draws no disabled face of its own. Send fades
    /// with them: its words are still there, so it would otherwise stay lit while it does nothing.
    func holdAim(_ held: Bool) {
        machinePill.isEnabled = !held
        for chip in [dialPill, attachButton, screenButton] as [ChipButton] {
            chip.isEnabled = !held
            chip.alphaValue = held ? Self.heldAlpha : 1
        }
        sendButton.alphaValue = held ? Self.heldAlpha : 1
    }

    /// The mark and the two buttons stand level with the box's first line of words rather than with
    /// its top edge, so a question that grows to more lines keeps them beside the line it started
    /// on. Each stands in a lane the height of that line's middle twice over; the mark's lane is a
    /// list tile wide, so it sits on the same axis as the glyphs in the list below it.
    private func lane(holding view: NSView, width: CGFloat?) -> NSView {
        let lane = NSView()
        lane.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        lane.addSubview(view)
        let middle = view.centerYAnchor.constraint(equalTo: lane.topAnchor, constant: editor.firstLineMiddle)
        let height = lane.heightAnchor.constraint(equalToConstant: editor.firstLineMiddle * 2)
        var pins = [
            middle, height,
            view.topAnchor.constraint(greaterThanOrEqualTo: lane.topAnchor),
            view.bottomAnchor.constraint(lessThanOrEqualTo: lane.bottomAnchor),
        ]
        var across: NSLayoutConstraint?
        if let width {
            let fixed = lane.widthAnchor.constraint(equalToConstant: width)
            across = fixed
            pins += [fixed, view.centerXAnchor.constraint(equalTo: lane.centerXAnchor)]
        } else {
            pins += [
                view.leadingAnchor.constraint(equalTo: lane.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: lane.trailingAnchor),
            ]
        }
        NSLayoutConstraint.activate(pins)
        lanes.append((middle, height, across))
        return lane
    }

    /// The lanes follow the box's type: a scale changed while the panel was put away moves the
    /// first line, and the mark and the buttons move with it.
    func alignHead() {
        let middle = editor.firstLineMiddle
        for lane in lanes {
            lane.middle.constant = middle
            lane.height.constant = middle * 2
            lane.width?.constant = QuickAskList.tileSide
        }
    }

    override var canBecomeKey: Bool { true }

    /// The pasteboard is looked at again whenever the panel comes back to the front, since the
    /// thing a person copies is often copied with the panel already open behind them.
    override func becomeKey() {
        super.becomeKey()
        readCopied()
    }

    override func cancelOperation(_ sender: Any?) {
        if terminalUp, terminalDrawer?.ownsFocus(in: self) == true {
            lowerTerminal()
            return
        }
        if menuCursor.index != nil {
            clearSelection()
            return
        }
        if gathering != nil {
            cancelGathering()
            return
        }
        close()
    }

    @objc func grabScreenPressed() {
        grabScreen()
    }

    private func unwatch() {
        if let actionsObserver { NotificationCenter.default.removeObserver(actionsObserver) }
        actionsObserver = nil
        if let laterObserver { NotificationCenter.default.removeObserver(laterObserver) }
        laterObserver = nil
        if let liveResizeObserver { NotificationCenter.default.removeObserver(liveResizeObserver) }
        liveResizeObserver = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        EventLine.remove(keyMonitor)
        keyMonitor = nil
        if let releaseMonitor { NSEvent.removeMonitor(releaseMonitor) }
        releaseMonitor = nil
    }

    /// A question is only ever lost in the moment nobody thought to save it, and a panel dismissed
    /// with escape is exactly that moment. The panel a summon showed is then put away for the next
    /// one rather than let go: what was typed is filed under its machine, and what was in hand,
    /// what was copied, the line picked and a notice are let go, so it comes back the way a new one
    /// would.
    override func close() {
        guard !isClosing else { return }
        isClosing = true
        defer { isClosing = false }
        dictation.stopKeepingShown()
        remember()
        super.close()
        releaseHold(retargeting: false)
        gathering = nil
        actionSheet?.dismiss()
        unwatch()
        stashDraft()
        DraftStore.flush()
        dialPopover?.close()
        partyPopover?.close()
        makeRoomPopover?.close()
        terminalUp = false
        terminalVisit += 1
        terminalChip.accented = false
        terminalHeightConstraint?.constant = 0
        terminalDrawer?.lowerNow()
        dismissCompletion()
        commandFetch?.cancel()
        catalogWatch?.cancel()
        if asking { unlock() }
        clipboard = nil
        copied = nil
        attachments = []
        pastedImageCount = 0
        syncAttachments()
        setStatus("")
        menuCursor.clear()
        paintSelection()
        if Self.frontmost === self { Self.standby = self }
        MacFocus.restoreUnlessSomethingElseTookIt()
    }

    /// Whether an answer that arrives now belongs to the question on screen: the one asked on this
    /// visit, with the panel still up for it.
    func isServing(_ visit: Int) -> Bool {
        Self.frontmost === self && isVisible && self.visit == visit
    }

    /// The box is the person's again after a send that did not go out, or one the panel was put
    /// away in the middle of.
    func unlock() {
        asking = false
        editor.isEditable = true
        holdAim(false)
        dictation.waiting = false
        refreshSend()
    }

    /// What a question that went out leaves behind, whether or not the panel is still up for it,
    /// since it may have been put away while the machine was minting: what was copied is set
    /// aside, and the words stop being a draft unless something new was written over them since.
    static func sent(_ text: String, on profileID: String, settling offer: String?) {
        if let offer { QuickAskClipboardMemory.settle(offer) }
        let scope = DraftScope.quickAsk(profileID: profileID)
        let filed = DraftStore.text(for: scope).trimmingCharacters(in: .whitespacesAndNewlines)
        guard filed == text else { return }
        DraftStore.clear(scope)
        guard let open = frontmost, open.isVisible, open.targetServer.id == profileID,
            open.editor.text.trimmingCharacters(in: .whitespacesAndNewlines) == text
        else { return }
        open.write("")
    }

    /// The powers are visibly on before the question is sent: the aim's own effort, or the word
    /// typed into the draft, lights the same ring the chat's box wears.
    func refreshAura() {
        let effort = QuickAskDefaults.effort(forProfileID: targetServer.id)
        let lit = editor.auraActive(effort: effort, inFlight: false)
        editor.wearAura(PowerTier.read(effort: effort, summoned: lit))
    }

    /// The clipboard, whatever it is holding: a screenshot or a file copied in the Finder becomes
    /// a chip, and words are handed back to AppKit so undo and selection stay the system's. A
    /// picture the source wrote only as TIFF lands once it is encoded, without holding the panel.
    private func takeClipboard() -> Bool {
        let pasteboard = NSPasteboard.general
        var offer = ClipboardOffer(paths: copiedPaths(on: pasteboard))
        if offer.paths.isEmpty {
            if PasteboardPicture.read(from: pasteboard, { [weak self] in self?.takePicture($0) }) {
                return true
            }
            offer.text = pasteboard.string(forType: .string)
        }
        return take(offer)
    }

    func take(_ offer: ClipboardOffer) -> Bool {
        let plan = PasteIntake.plan(
            for: offer, abilities: abilities, alreadyNamed: pastedImageCount)
        pastedImageCount = plan.named
        if let notice = plan.notices.first { setStatus(notice) }
        guard plan.text == nil else { return false }
        guard !plan.attachments.isEmpty else { return !plan.notices.isEmpty }
        attachments.append(contentsOf: plan.attachments)
        syncAttachments()
        return true
    }

    private func copiedPaths(on pasteboard: NSPasteboard) -> [String] {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] else { return [] }
        return urls.filter(\.isFileURL).map(\.path)
    }

    /// The pasteboard whole, in the one shape a paste is decided against: copied files first, then
    /// a picture, then words, the order a person means them in.
    func pasteboardOffer() -> ClipboardOffer {
        let pasteboard = NSPasteboard.general
        var offer = ClipboardOffer(paths: copiedPaths(on: pasteboard))
        if offer.paths.isEmpty, let image = PasteboardPicture.now(on: pasteboard) {
            offer.images = [image]
        }
        if offer.paths.isEmpty, offer.images.isEmpty {
            offer.text = pasteboard.string(forType: .string)
        }
        return offer
    }

    /// The panel's own chords: a number picks the line wearing it — an errand or an action for an
    /// empty box, a verb for a typed one — and ⌘⇧V takes the pasteboard's picture. Everything else
    /// belongs to the field, which is where the question is. A number past the lines on show is
    /// left alone rather than reaching for an action nobody can see.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !terminalDrawerActive else { return super.performKeyEquivalent(with: event) }
        guard !asking, event.modifierFlags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        if event.modifierFlags.contains(.shift), event.charactersIgnoringModifiers?.lowercased() == "v" {
            pasteImageAttachment()
            return true
        }
        if event.charactersIgnoringModifiers?.lowercased() == "l",
            !event.modifierFlags.contains(.option), !event.modifierFlags.contains(.control),
            !event.modifierFlags.contains(.shift)
        {
            offerLater()
            return true
        }
        if event.charactersIgnoringModifiers?.lowercased() == "s",
            !event.modifierFlags.contains(.option), !event.modifierFlags.contains(.control)
        {
            if event.modifierFlags.contains(.shift) { grabScreen() } else { saveAsAction() }
            return true
        }
        guard let characters = event.charactersIgnoringModifiers, let digit = Int(characters),
            digit > 0, digit <= picks.count
        else { return super.performKeyEquivalent(with: event) }
        pick(at: digit - 1)
        return true
    }

    var aimedServerID: String?

    var draftScope: DraftScope { .quickAsk(profileID: targetServer.id) }

    /// The panel outlives Enter the way the new-chat sheet outlives Start: the mint happens on
    /// another machine, and a surface that vanished the instant a request went out could never
    /// say it failed. Success closes it; failure names itself and gives the words — and the
    /// pictures — back.
    @objc func submit() {
        guard !asking else { return }
        if dictation.stopAndSend() { return }
        let text = editor.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard QuickAskComposition.canSend(text: text, attachments: attachments.count) else { return }
        let server = targetServer
        let onOffer = copied?.fingerprint
        let send = QuickAskSend.decide(
            text: text, commands: commands,
            resolvesFromPromptText: ServerDirectory.shared.backend(for: server)?
                .resolvesCommandsFromPromptText == true)
        asking = true
        dismissCompletion()
        editor.isEditable = false
        dialPopover?.close()
        partyPopover?.close()
        makeRoomPopover?.close()
        holdAim(true)
        sendButton.isEnabled = false
        dictation.waiting = true
        refreshStarterVisibility()
        setStatus(QuickAskComposition.waitingTitle(server: server.name))
        let visit = visit
        onAsk(server.id, send, attachments) { [weak self] failure in
            guard let self else { return }
            if failure == nil {
                QuickAskDefaults.record(profileID: server.id)
                Self.sent(text, on: server.id, settling: onOffer)
            }
            guard self.isServing(visit) else { return }
            guard let failure else {
                self.releaseHold(retargeting: false)
                self.close()
                return
            }
            self.unlock()
            self.setStatus("\(failure.title) — \(failure.detail)", tone: .failure)
            self.refreshStarterVisibility()
            self.editor.focus()
        }
    }
}


/// What the quick ask's card is measured against: the width the card is solved at, the status
/// line it carries, the chips that ride under it and how tall the command list is that opens over
/// the words. The box's own height is not part of it — the editor reports that growth itself, and
/// drops the measure rather than describing it.
struct QuickAskRoom: Equatable, Sendable {
    var width: CGFloat
    var status: String
    var chips: String
    var completion: CGFloat

    /// What the head's own insets take from the card's width before the status line wraps.
    static let headMargin: CGFloat = 36
}

/// The list's clip, flipped so the list reads from its top: an unflipped clip shows the bottom of a
/// list taller than the panel lets it be.
@MainActor
final class QuickAskTopClip: NSClipView {
    override var isFlipped: Bool { true }
}

/// The panel's body, which is also where a picture lands. A drop is taken anywhere on the surface
/// rather than on a button: something dragged from a browser or the Finder is a question about
/// that thing, and aiming it at a small target is not a gesture anybody should have to make.
@MainActor
final class QuickAskDropView: NSStackView {
    var onDrop: (([URL]) -> Void)?
    var onDropImage: (@MainActor @Sendable (ClipboardImage?) -> Void)?

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], !urls.isEmpty {
            onDrop?(urls)
            return true
        }
        return PasteboardPicture.read(from: pasteboard) { [weak self] in self?.onDropImage?($0) }
    }
}
