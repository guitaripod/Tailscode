import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

/// Every model the fleet offers, one machine at a time, as one list.
///
/// The pill's menu holds what this person actually works with; a catalog of two hundred entries
/// needs a surface you can search, and one that is organised by something a reader recognises. The
/// shared `ModelChooser` decides all of it — which machine is showing, the folding of the same
/// model offered by two providers, the family sections, the ranking, the cursor and the keys — and
/// this sheet draws its answer, so the Mac and the phone are the same list rendered twice.
///
/// Beside the list stands the inspector: the model under the cursor read out, with every server
/// that runs it, the level a pick would run at as a ladder, and what taking it does. Walking the
/// list with the arrows or resting the pointer on a row reads it there, so nothing has to be
/// picked to be understood.
@MainActor
final class ModelChooserSheet: NSObject {
    enum Entry {
        case header(ModelChooserSection)
        case row(ModelChooserRow, index: Int)
    }

    private static var active: [ModelChooserSheet] = []

    /// What this opening is for: what it says about the chat and what its presses do.
    var order: ModelChooserOrder
    /// The theme and the type size it was made in, which are its own for good.
    let look = PickerLook.current
    /// What the list on it was made from, and when.
    var worn: ModelChooserAsk
    var wornAt = Date()
    /// Whether anything may have been changed on it since it was dressed: a sheet that has been on
    /// screen is always dressed again before it stands ready for another press.
    var isUsed = false

    let room = ChooserRoom()
    /// The window the chooser stands in when it cannot rise in its host's own sheet: over a panel,
    /// over another sheet, or on a window too small to give it room.
    private(set) var sheetWindow: NSWindow?
    /// The in-window sheet the Studio rises in, holding the chooser on a host wide enough for it.
    private(set) var presenter: SheetPresenter?
    private var rail: ModelWeekRailView?
    private var weekButton: NSButton?
    private var narrowLayout: [NSLayoutConstraint] = []
    private var railLayout: [NSLayoutConstraint] = []
    var chooser: ModelChooser
    var context: ChooserContext { order.context }
    var quotas: [UsageQuota]
    private let summary = FittedWrapLabel()
    let field = ChooserSearchField()
    let table = ModelChooserTable()
    let scroll = NSScrollView()
    private let top = NSStackView()
    private var masterStrip: MasterChooserStrip?
    let empty = FittedWrapLabel()
    private let fold = NSButton()
    private let machineStrip = ChipFlow()
    private let doorStrip = ChipFlow()
    private let consequence = FittedWrapLabel()
    private let hint = FittedWrapLabel()
    let inspector = ModelInspectorPane()
    var contextTokens: Int? { order.contextTokens }
    /// Whether the person has set a level on the inspector's ladder, after which a pick carries
    /// the level with the model, as a pinned pair does.
    var setsLevel = false
    var hoverRow: Int?
    var hoverToken = 0
    var entries: [Entry] = []
    private var monitor: Any?
    var onAddToParty: (@MainActor (ModelPick) -> String?)? { order.onAddToParty }
    /// Masters offered above the models: a pick starts a task with the master instead of choosing a
    /// model, so the sheet closes first and hands the master over once it has gone.
    private var masters: [MasterRow] { order.masters }
    private var pickedMaster: MasterRow?
    /// Told once the sheet has gone, however it went, for a caller that has something to open in
    /// the sheet's place and cannot while it is still sliding away.
    var onEnded: (@MainActor () -> Void)?

    var openedFor: ChooserContext { context }

    /// Every server the app knows, as the one list a chooser is built from — this conversation's
    /// own machine first. The pattern is Linux's chat pane's: catalogs come from the fleet's own
    /// memory, so the list can name what another server runs without this chat ever having talked
    /// to it, and a machine that did not answer reads as a state rather than as no models.
    static func fleetSources(
        profiles: [ConnectionProfile], current: String?, currentModels: [ModelInfo],
        backend: AgentType?, allowsServerDefault: Bool, reachable: Bool?, engine: ChatEngine = .open
    ) -> [ModelSource] {
        var reachability: [String: Bool] = [:]
        if let current, let reachable { reachability[current] = reachable }
        let sources = ModelFleet.sources(
            profiles: profiles, current: current, currentModels: currentModels,
            allowsServerDefault: allowsServerDefault, reachability: reachability, engine: engine)
        guard sources.isEmpty else { return sources }
        let agent = backend ?? .claudeCode
        return [
            ModelSource(
                profileID: current ?? "", name: "", backend: agent, models: currentModels,
                isCurrent: true, allowsServerDefault: allowsServerDefault,
                acceptsAnyModelID: agent == .claudeCode, isReachable: reachable, engine: engine)
        ]
    }

    @discardableResult
    static func present(
        on host: NSWindow, sources: [ModelSource], selected: ModelSelection?,
        quotas: [UsageQuota] = [], context: ChooserContext = .chat, aim: ChooserAim? = nil,
        contextTokens: Int? = nil,
        onAddToParty: (@MainActor (ModelPick) -> String?)? = nil,
        masters: [MasterRow] = [], onMaster: (@MainActor (MasterRow) -> Void)? = nil,
        reached: Set<ModelSelection>? = nil,
        onPick: @escaping @MainActor (ModelPick) -> Void
    ) -> ModelChooserSheet {
        present(
            ModelChooserOrder(
                sources: sources, selected: selected, quotas: quotas, context: context, aim: aim,
                contextTokens: contextTokens, masters: onMaster == nil ? [] : masters, reached: reached,
                onAddToParty: onAddToParty, onMaster: onMaster, onPick: onPick),
            on: host)
    }

    /// Opens the chooser over a window. The one standing ready is uncovered; where none is, one is
    /// made on the spot.
    @discardableResult
    static func present(_ order: ModelChooserOrder, on host: NSWindow) -> ModelChooserSheet {
        let controller = ModelChooserStand.shared.take(order, inSheet: risesInSheet(on: host))
        active.append(controller)
        ModelIntelDesk.shared.refreshIfStale()
        controller.isUsed = true
        controller.installMonitor()
        if let presenter = controller.presenter {
            presenter.onClosed = { [weak controller] in controller?.ended() }
            presenter.show(in: host, ready: { _ = host.makeFirstResponder(controller.field) })
        } else if let window = controller.sheetWindow {
            host.beginSheet(window) { _ in controller.ended() }
            window.makeFirstResponder(controller.field)
        }
        controller.revealCursor()
        return controller
    }

    /// The chooser rises in the window's own sheet, as the Studio does, when that window is a
    /// plain one with nothing standing on it and room for the list, its pane and the week; a panel,
    /// a sheet or a small window keeps it in a sheet window of its own.
    static func risesInSheet(on host: NSWindow) -> Bool {
        guard host.sheetParent == nil, host.attachedSheet == nil, !(host is NSPanel),
            SheetStack.shared.presenters.isEmpty, let content = host.contentView
        else { return false }
        return content.bounds.width >= smallest.width + 48 && content.bounds.height >= smallest.height + 96
    }

    private func ended() {
        putAway()
        Self.active.removeAll { $0 === self }
        let ended = onEnded
        let master = pickedMaster
        onEnded = nil
        pickedMaster = nil
        ended?()
        if let master { order.onMaster?(master) }
        ModelChooserStand.shared.returned(self)
    }

    init(order: ModelChooserOrder, ask: ModelChooserAsk, inSheet: Bool) {
        self.order = order
        worn = ask
        quotas = order.quotas
        chooser = ModelChooserShelf.shared.take(ask)
        if !inSheet {
            let window = ChooserWindow(
                contentRect: NSRect(origin: .zero, size: Self.rememberedSize),
                styleMask: [.titled, .fullSizeContentView, .resizable], backing: .buffered,
                defer: false)
            window.contentMinSize = Self.smallest
            window.isReleasedWhenClosed = false
            sheetWindow = window
        }
        super.init()

        let content = room
        sheetWindow?.contentView = content

        summary.font = MacTheme.Ramp.font(.toolOutput)
        summary.textColor = MacTheme.Color.secondaryLabel
        summary.alignment = .left
        summary.maximumNumberOfLines = 2
        summary.cell?.truncatesLastVisibleLine = true
        summary.setContentHuggingPriority(.defaultLow, for: .horizontal)
        summary.setContentCompressionResistancePriority(.init(249), for: .horizontal)

        field.placeholderString = Localized.text("Search models, providers, ids")
        field.delegate = self

        consequence.font = MacTheme.Ramp.font(.rowNote)
        consequence.textColor = MacTheme.Color.warning
        consequence.isSelectable = false
        consequence.maximumNumberOfLines = 2

        fold.bezelStyle = .accessoryBarAction
        fold.controlSize = .small
        fold.target = self
        fold.action = #selector(foldAll)
        fold.setContentHuggingPriority(.required, for: .horizontal)

        var bandViews: [NSView] = [summary]
        if chooser.knowsTheWeek {
            let week = NSButton(title: "↗ " + Localized.text("This week"), target: self, action: #selector(pressWeek(_:)))
            week.bezelStyle = .accessoryBarAction
            week.controlSize = .small
            week.contentTintColor = MacTheme.Color.info
            week.toolTip = Localized.text("This week on OpenRouter")
            week.setAccessibilityLabel(Localized.text("This week on OpenRouter"))
            week.setContentHuggingPriority(.required, for: .horizontal)
            week.setContentCompressionResistancePriority(.required, for: .horizontal)
            bandViews.append(week)
            weekButton = week
        }
        bandViews.append(fold)
        let band = NSStackView(views: bandViews)
        band.orientation = .horizontal
        band.alignment = .firstBaseline
        band.spacing = MacTheme.Spacing.s

        top.setViews(
            inSheet
                ? [machineStrip, doorStrip, consequence, band]
                : [field, machineStrip, doorStrip, consequence, band], in: .leading)
        top.orientation = .vertical
        top.alignment = .leading
        top.spacing = MacTheme.Spacing.s
        top.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(top)

        table.headerView = nil
        table.rowSizeStyle = .custom
        table.style = .plain
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        table.allowsEmptySelection = true
        table.refusesFirstResponder = true
        table.intercellSpacing = NSSize(width: 0, height: 1)
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("model")))
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.menuForRow = { [weak self] row in self?.rowMenu(entry: row) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(iconsChanged), name: MarkLookStore.didChange, object: nil)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(scroll)

        empty.font = MacTheme.Ramp.font(.panelLabel)
        empty.textColor = MacTheme.Color.secondaryLabel
        empty.alignment = .center
        empty.isSelectable = false
        empty.maximumNumberOfLines = 0
        empty.isHidden = true
        empty.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(empty)

        hint.stringValue = hintWords
        hint.font = MacTheme.Ramp.font(.rowNote)
        hint.textColor = MacTheme.Color.tertiaryLabel
        hint.maximumNumberOfLines = 0
        hint.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(hint)

        inspector.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(inspector)
        wireInspector()

        let inset = MacTheme.Spacing.l
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: content.topAnchor, constant: inset),
            top.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: inset),
            band.widthAnchor.constraint(equalTo: top.widthAnchor),
            consequence.widthAnchor.constraint(equalTo: top.widthAnchor),
            machineStrip.widthAnchor.constraint(equalTo: top.widthAnchor),
            doorStrip.widthAnchor.constraint(equalTo: top.widthAnchor),
            scroll.topAnchor.constraint(equalTo: top.bottomAnchor, constant: MacTheme.Spacing.s),
            scroll.leadingAnchor.constraint(equalTo: top.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: inspector.leadingAnchor),
            inspector.topAnchor.constraint(equalTo: scroll.topAnchor),
            inspector.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            inspector.trailingAnchor.constraint(equalTo: top.trailingAnchor),
            inspector.widthAnchor.constraint(equalToConstant: ModelInspectorPane.width),
            empty.leadingAnchor.constraint(
                equalTo: scroll.leadingAnchor, constant: MacTheme.Spacing.l),
            empty.trailingAnchor.constraint(
                equalTo: scroll.trailingAnchor, constant: -MacTheme.Spacing.l),
            empty.topAnchor.constraint(equalTo: scroll.topAnchor, constant: MacTheme.Spacing.xl),
            hint.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: MacTheme.Spacing.s),
            hint.leadingAnchor.constraint(equalTo: top.leadingAnchor),
            hint.trailingAnchor.constraint(equalTo: top.trailingAnchor),
            hint.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -inset),
        ])

        if !inSheet { field.widthAnchor.constraint(equalTo: top.widthAnchor).isActive = true }
        narrowLayout = [top.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -inset)]
        NSLayoutConstraint.activate(narrowLayout)
        if chooser.knowsTheWeek { makeRail(beside: top, inset: inset) }
        if inSheet { makeSheet() }

        layMasters()
        rebuildMachines()
        rebuild()
    }

    /// The masters above the models, drawn again only when they are other masters.
    func layMasters() {
        masterStrip?.removeFromSuperview()
        masterStrip = nil
        guard !masters.isEmpty else { return }
        let strip = MasterChooserStrip(rows: masters) { [weak self] row in self?.chooseMaster(row) }
        top.insertArrangedSubview(strip, at: 0)
        strip.widthAnchor.constraint(equalTo: top.widthAnchor).isActive = true
        masterStrip = strip
    }

    /// Whether the week stands on this sheet, as a button and a column that are laid once.
    var showsTheWeek: Bool { rail != nil }
    /// Whether the week has its own column now, which takes the suggestion out of the list.
    var railStands: Bool { rail.map { !$0.isHidden } ?? false }

    /// The week's own column, laid in beside the pane and shown once the room is wide enough.
    private func makeRail(beside top: NSView, inset: CGFloat) {
        let chooser = chooser
        let asks = ModelWeekRailView.Asks(
            take: { [weak self] in self?.takeSuggestion() },
            skip: { [weak self] in self?.skipSuggestion() },
            inspect: { [weak self] in self?.inspectSuggestion() },
            takeWord: { [weak self] row in self?.takeWord(for: row) ?? "" })
        let made = ModelWeekRailView(read: { chooser.intelBoard(order: $0) }, asks: asks) { [weak self] route in
            self?.reach(route)
        }
        made.isHidden = true
        room.addSubview(made)
        railLayout = [
            top.trailingAnchor.constraint(equalTo: made.leadingAnchor, constant: -Self.railGap),
            made.trailingAnchor.constraint(equalTo: room.trailingAnchor, constant: -inset),
            made.topAnchor.constraint(equalTo: room.topAnchor, constant: inset),
            made.bottomAnchor.constraint(equalTo: room.bottomAnchor, constant: -inset),
        ]
        rail = made
        room.onWidth = { [weak self] width in self?.fitRail(width: width) }
    }

    /// The host the Studio uses: a toolbar with the search centred and Done, over the room.
    private func makeSheet() {
        let toolbar = SheetToolbarView()
        let title = NSTextField(
            labelWithAttributedString: NSAttributedString(
                string: Localized.text("Model"),
                attributes: [
                    .font: NSFont.systemFont(ofSize: 13 * MacTheme.UIScale.factor, weight: .semibold),
                    .foregroundColor: MacTheme.Color.secondaryLabel,
                ]))
        title.sizeToFit()
        toolbar.leading = [title]
        field.preferredWidth = Self.searchWidth
        toolbar.title = field
        let done = RowKit.ActionButton(title: Localized.text("Done")) { [weak self] in self?.dismiss() }
        done.answers(to: "escape", .always)
        toolbar.trailing = [GuideButton { MacGuide.show(.models, beside: $0) }, done]
        let view = SheetView(
            content: room, toolbar: toolbar, dialogName: Localized.text("Model"), closeLabel: Localized.text("Close"))
        view.arrival = .atOnce
        presenter = SheetPresenter(sheet: view)
    }

    private static var searchWidth: CGFloat { 460 * MacTheme.UIScale.factor }
    private static let railGap: CGFloat = 16
    /// The narrowest room that holds the list whole, the pane and the week's column beside them.
    private static var railFrom: CGFloat {
        480 * MacTheme.UIScale.factor + ModelInspectorPane.width + ModelWeekRailView.width + 2 * MacTheme.Spacing.l
            + 2 * railGap
    }

    /// The week takes a column of its own once the room has space for one, and gives it back when
    /// it narrows: Worth a look leaves the list for the column's card, and the pane's and the
    /// band's ways onto the week step aside while the board stands open beside them.
    private func fitRail(width: CGFloat) {
        guard let rail else { return }
        let wants = width >= Self.railFrom
        guard wants == rail.isHidden else { return }
        rail.isHidden = !wants
        if wants {
            NSLayoutConstraint.deactivate(narrowLayout)
            NSLayoutConstraint.activate(railLayout)
            weekPopover?.close()
            weekPopover = nil
            shownWeek = nil
        } else {
            NSLayoutConstraint.deactivate(railLayout)
            NSLayoutConstraint.activate(narrowLayout)
        }
        weekButton?.isHidden = wants
        inspector.onWeek = wants ? nil : { [weak self] anchor in self?.openWeek(from: anchor) }
        inspector.invalidate()
        chooser.setLookInRail(wants)
        rebuildKeepingScroll()
    }

    /// Every mark in the sheet follows the icons as they are chosen, one made ready for a later press too.
    @objc nonisolated func iconsChanged() {
        DispatchQueue.main.async { [weak self] in
            MainThread.call {
                guard let self else { return }
                self.rail?.wearIcons()
                self.rebuildMachines()
                self.rebuildKeepingScroll()
            }
        }
    }

    private func syncRail() {
        guard let rail, !rail.isHidden else { return }
        let row = chooser.suggestion
        rail.sync(suggestion: row, card: chooser.intelCard(for: row))
    }

    /// The suggestion, taken as a pick from the list would take it.
    private func takeSuggestion() {
        guard let row = chooser.suggestion else { return }
        pick(row)
    }

    /// The suggested model, found in the list with the cursor on it, so the pane reads it.
    private func inspectSuggestion() {
        guard chooser.focusSuggestion() else { return }
        rebuild()
        revealCursor()
    }

    /// Lets go of everything an opening held: the keys, what was popped over it, the size it was
    /// dragged to. The sheet itself stays where it is, out of sight, for the next press.
    private func putAway() {
        briefingPopover?.close()
        briefingPopover = nil
        weekPopover?.close()
        weekPopover = nil
        shownWeek = nil
        EventLine.remove(monitor)
        monitor = nil
        if let size = sheetWindow?.contentView?.frame.size {
            UserDefaults.standard.set(NSStringFromSize(size), forKey: Self.sizeKey)
        }
    }

    private static let sizeKey = "tailscode.mac.modelChooser.size"
    /// The narrowest sheet a row still reads whole in — name, wall with its reset, marks, star —
    /// at the type size in force, so a larger scale widens the floor rather than crushing the name.
    private static var smallest: NSSize {
        let room = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1_600, height: 1_000)
        let scale = MacTheme.UIScale.factor
        let wanted = 520 * scale + ModelInspectorPane.width
        return NSSize(
            width: min(wanted, max(room.width - 80, 520)),
            height: min(460 * scale, max(room.height - 80, 420)))
    }

    /// Two hundred models read better on a tall sheet, so the sheet can be dragged bigger and
    /// opens next time at the size it was left.
    private static var rememberedSize: NSSize {
        guard let saved = UserDefaults.standard.string(forKey: sizeKey) else {
            return NSSize(width: 660 + ModelInspectorPane.width, height: 660)
        }
        let size = NSSizeFromString(saved)
        let room = NSScreen.main?.visibleFrame.size ?? size
        return NSSize(
            width: min(max(size.width, smallest.width), max(room.width - 80, smallest.width)),
            height: min(max(size.height, smallest.height), max(room.height - 80, smallest.height)))
    }

    /// Closes the sheet without a pick.
    func dismiss() {
        if let presenter {
            presenter.dismiss()
        } else if let sheetWindow {
            sheetWindow.sheetParent?.endSheet(sheetWindow)
        }
    }

    /// Whether the chooser stands in its host's own sheet, as the Studio does, for a harness.
    var risesInSheet: Bool { presenter != nil }
    /// The week's column, for a harness: shown only on a room wide enough for it.
    var shownRail: ModelWeekRailView? { rail.flatMap { $0.isHidden ? nil : $0 } }
    var shownWeekButton: Bool { weekButton.map { !$0.isHidden && $0.window != nil } ?? false }
    var suggestedRow: ModelChooserRow? { chooser.suggestion }

    /// A master pressed above the models: the sheet goes, and the master is handed over once it
    /// has, so the task sheet that follows has a window to stand on.
    private func chooseMaster(_ row: MasterRow) {
        pickedMaster = row
        dismiss()
    }

    /// The masters offered above the models, for a harness.
    var offeredMasters: [String] { masters.map(\.master.name) }

    /// A catalog that arrived while the sheet is open: the list, the summary and the machine strip
    /// are re-answered from it, and what the reader was doing — the query, the tab — survives the
    /// answer. A server that comes back from a restart reaches the open sheet this way.
    func update(sources: [ModelSource], quotas: [UsageQuota]? = nil) {
        if let quotas { self.quotas = quotas }
        let query = chooser.query
        let machine = chooser.machine
        let door = chooser.door
        chooser = ModelChooser(
            sources: sources, selected: chooser.selected, quotas: self.quotas, aim: chooser.aim,
            reached: worn.reached)
        chooser.setLookInRail(railStands)
        chooser.search(query)
        chooser.setMachine(machine)
        chooser.setDoor(door)
        rebuildMachines()
        rebuild()
        revealCursor()
    }

    /// ⌃→ / ⌃← open and close a folded row, and ⌃1–9 take a machine's tab. ⌘P puts the model under
    /// the cursor in the party, ⌥↑ and ⌥↓ climb the level a pick will run at, and ⌘R goes to the
    /// next server that runs the model. AppKit hands ⌃N/⌃P
    /// to the field as `moveDown:`/`moveUp:` already, but the arrows and the digits with a
    /// modifier never reach `doCommandBy`. ⌘S stars whatever row the cursor is on — a chord,
    /// because a star is a decision made from the keyboard while the hand is already there.
    private func installMonitor() {
        EventLine.remove(monitor)
        monitor = EventLine.add(.keyDown) { [weak self] event in
            guard let self, let window = self.sheetWindow ?? self.presenter?.sheet.host,
                event.window === window, self.presenter?.ownsKeys ?? true
            else { return event }
            if self.presenter != nil, event.keyCode == 53,
                event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
            {
                self.dismiss()
                return nil
            }
            if event.modifierFlags.contains(.command),
                event.charactersIgnoringModifiers?.lowercased() == "s"
            {
                guard let selection = self.chooser.focused?.selection else { return event }
                self.chooser.togglePin(selection)
                return self.refreshed()
            }
            if event.modifierFlags.contains(.command),
                event.charactersIgnoringModifiers?.lowercased() == "p"
            {
                guard let row = self.chooser.focused, self.addToParty(row) else { return event }
                return nil
            }
            if event.modifierFlags.contains(.command),
                event.charactersIgnoringModifiers?.lowercased() == "r"
            {
                return self.turnRoute() ? nil : event
            }
            if event.modifierFlags.contains(.option), !event.modifierFlags.contains(.control),
                event.keyCode == 126 || event.keyCode == 125
            {
                return self.stepLevel(by: event.keyCode == 126 ? 1 : -1) ? nil : event
            }
            if event.modifierFlags.contains(.option), !event.modifierFlags.contains(.control) {
                guard let digit = self.digit(of: event), self.handled(.door(digit == 0 ? nil : digit - 1))
                else { return event }
                self.machineChanged()
                return nil
            }
            guard event.modifierFlags.contains(.control) else { return event }
            let all = event.modifierFlags.contains(.shift)
            switch (event.keyCode, all) {
            case (124, true): return self.chooser.setAllCollapsed(false) ? self.refreshed() : event
            case (123, true): return self.chooser.setAllCollapsed(true) ? self.refreshed() : event
            case (124, false): return self.handled(.expand) ? self.refreshed() : event
            case (123, false): return self.handled(.collapse) ? self.refreshed() : event
            default: break
            }
            guard let digit = event.charactersIgnoringModifiers.flatMap({ Int($0) }), digit > 0,
                self.handled(.machine(digit - 1))
            else { return event }
            self.machineChanged()
            return nil
        }
    }

    /// A state reached by hand, reached from the command line instead — `--open models:<steps>` —
    /// so a tab, a door, a search, an open row or a folded catalog can be measured with nobody at
    /// the keyboard. Steps are comma separated: `machine=N`, `door=N` (0 is every door),
    /// `search=text`, `expand`, `fold`.
    func demonstrate(_ script: String) {
        for step in script.split(separator: ",").map(String.init) {
            let parts = step.split(separator: "=", maxSplits: 1).map(String.init)
            let value = parts.count > 1 ? parts[1] : ""
            switch parts.first ?? "" {
            case "machine":
                if let index = Int(value), chooser.machines.indices.contains(index) {
                    _ = chooser.setMachine(chooser.machines[index].profileID)
                }
            case "door":
                if let index = Int(value) {
                    let doors = chooser.doors
                    _ = chooser.setDoor(index > 0 && index <= doors.count ? doors[index - 1].providerID : nil)
                }
            case "search":
                field.stringValue = value
                chooser.search(value)
            case "expand":
                if let index = chooser.rows.firstIndex(where: \.canExpand) {
                    chooser.focus(index)
                    _ = chooser.setExpanded(true, at: index)
                }
            case "fold":
                _ = chooser.setAllCollapsed(true)
            default:
                break
            }
        }
        rebuildMachines()
        rebuild()
        revealCursor()
    }

    private func handled(_ command: ModelChooserCommand) -> Bool {
        chooser.handle(command).handled
    }

    /// The digit under ⌥, read off the key rather than the character — with Option down the
    /// character is whatever the layout puts there, and on a Finnish keyboard ⌥2 is “@”.
    private func digit(of event: NSEvent) -> Int? {
        let keys: [UInt16: Int] = [
            29: 0, 18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9,
        ]
        return keys[event.keyCode]
    }

    private func refreshed() -> NSEvent? {
        rebuildKeepingScroll()
        revealCursor()
        return nil
    }

    /// Reloading a table whose row count just changed clamps the clip view, and the reveal that
    /// follows then aims at a cursor that was never on screen — which is how opening one family
    /// threw the whole catalog past the place it was being read. Opening or shutting a fold is
    /// still the same list, so it is rebuilt around the position rather than over it.
    func rebuildKeepingScroll() {
        let held = scroll.contentView.bounds.origin
        rebuild()
        scroll.contentView.scroll(to: held)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// One chip per machine, the tab under the cursor in accent. Drawn only past one machine: a
    /// tab bar with one tab is chrome pretending to be a control.
    func rebuildMachines() {
        briefingPopover?.close()
        briefingPopover = nil
        machineStrip.isHidden = !chooser.showsMachines
        var chips: [NSView] = []
        if chooser.showsMachines {
            for (index, machine) in chooser.machines.enumerated() {
                chips.append(
                    MachineChip(
                        title: machine.title, count: machine.count, detail: machine.detail,
                        dot: Self.dot(machine.state), selected: index == chooser.machineIndex,
                        onInfo: { [weak self] anchor in
                            guard let self, let card = self.chooser.briefing(machine: machine.profileID)
                            else { return }
                            self.presentBriefing(card, from: anchor)
                        }
                    ) { [weak self] in
                        guard let self, self.chooser.setMachine(machine.profileID) else { return }
                        self.machineChanged()
                    })
            }
        }
        machineStrip.setChips(chips)
        rebuildDoors()
    }

    /// The doors under the tab — every door first, then each provider the machine reaches its
    /// models through, biggest first (⌥0–9). Drawn only past one door, and wrapped onto as many
    /// lines as the sheet's width asks for: a machine with a dozen providers is ordinary, and a
    /// strip that kept them on one line held the sheet twice as wide as anybody dragged it.
    private func rebuildDoors() {
        doorStrip.isHidden = !chooser.showsDoors
        guard chooser.showsDoors else {
            doorStrip.setChips([])
            return
        }
        var chips: [NSView] = []
        chips.append(
            MachineChip(
                title: Localized.text("All"), count: chooser.allDoorsCount,
                detail: Localized.text("Every provider in this list"), dot: nil,
                selected: chooser.doorIndex == 0
            ) { [weak self] in
                guard let self, self.chooser.setDoor(nil) else { return }
                self.machineChanged()
            })
        for (index, door) in chooser.doors.enumerated() {
            chips.append(
                MachineChip(
                    title: door.title, count: door.count, detail: door.detail,
                    dot: door.kind == .local ? MacTheme.Color.info : nil,
                    selected: index + 1 == chooser.doorIndex, mark: door.mark,
                    onInfo: { [weak self] anchor in
                        guard let self, let card = self.chooser.briefing(door: door.providerID)
                        else { return }
                        self.presentBriefing(card, from: anchor)
                    }
                ) { [weak self] in
                    guard let self, self.chooser.setDoor(door.providerID) else { return }
                    self.machineChanged()
                })
        }
        doorStrip.setChips(chips)
    }

    private static func dot(_ state: ModelMachineState) -> NSColor? {
        guard state.wearsDot else { return nil }
        return BriefingPanelViewController.colour(state.tone)
    }

    private var briefingPopover: NSPopover?
    var weekPopover: NSPopover?
    var shownWeek: ModelIntelBoardController?

    /// The card behind a chip, in a popover off the chip itself.
    private func presentBriefing(_ card: ChooserBriefing, from anchor: NSView) {
        briefingPopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.ground(BriefingPanelViewController(briefing: card))
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        briefingPopover = popover
    }

    /// Opens on the machines that have agents rather than on the one the chat is on.
    func showAgents() {
        guard chooser.showAgents() else { return }
        machineChanged()
    }

    private func machineChanged() {
        rebuildMachines()
        rebuild()
        scroll.contentView.scroll(to: .zero)
        revealCursor()
    }

    func rebuild() {
        entries = []
        var index = 0
        for section in chooser.sections {
            if !section.title.isEmpty { entries.append(.header(section)) }
            for row in section.rows {
                entries.append(.row(row, index: index))
                index += 1
            }
        }
        summary.stringValue = chooser.summary
        hint.stringValue = hintWords
        summary.toolTip = chooser.summary
        empty.stringValue = chooser.emptyResult ?? ""
        empty.isHidden = chooser.emptyResult == nil
        let line = chooser.shownMachine?.consequence(for: context)
        consequence.textColor = MacTheme.Color.warning
        consequence.stringValue = line ?? ""
        consequence.isHidden = line == nil
        if let action = chooser.foldAction {
            fold.title = action.title
            fold.isHidden = false
        } else {
            fold.isHidden = true
        }
        table.reloadData()
        syncSelection()
        syncInspector()
        syncRail()
    }

    private var hintWords: String {
        chooser.hint + " · " + chooser.inspectorHint(offersParty: onAddToParty != nil, onMac: true)
    }

    func syncSelection() {
        guard
            let target = entries.firstIndex(where: {
                if case .row(_, let index) = $0 { return index == chooser.cursor }
                return false
            })
        else {
            table.deselectAll(nil)
            return
        }
        table.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
    }

    func revealCursor() {
        guard table.selectedRow >= 0 else { return }
        table.scrollRowToVisible(table.selectedRow)
    }

    func move(by delta: Int) {
        chooser.move(by: delta)
        syncSelection()
        revealCursor()
        syncInspector()
    }

    @objc private func clicked() {
        let clicked = table.clickedRow
        guard entries.indices.contains(clicked) else { return }
        switch entries[clicked] {
        case .header(let section):
            guard chooser.toggleSection(section.id) else { return }
            rebuildKeepingScroll()
        case .row(let row, let index):
            chooser.focus(index)
            pick(row)
        }
    }

    @objc private func foldAll() {
        guard let action = chooser.foldAction, chooser.setAllCollapsed(action.collapses) else {
            return
        }
        rebuildKeepingScroll()
        revealCursor()
    }

    func pick(_ row: ModelChooserRow) {
        let handler = order.onPick
        let taken = levelled(row)
        dismiss()
        handler(taken)
    }

    /// The pick with the level the inspector shows for it, once the person has set one there:
    /// the model and its level leave together, as a pinned pair does, so the caller sets both.
    /// A model that takes no level, and a pick made before the ladder was touched, go as they are.
    private func levelled(_ row: ModelChooserRow) -> ModelPick {
        let chosen = row.pick
        guard setsLevel, chosen.preset == nil, let selection = chosen.selection,
            let reading = row.reading
        else { return chosen }
        return ModelPick(
            profileID: chosen.profileID, selection: selection, isElsewhere: chosen.isElsewhere,
            serverName: chosen.serverName, modelName: chosen.modelName,
            preset: ModelPreset(
                selection: selection, effort: reading.level.map { .level($0) } ?? .server))
    }

    /// The pane beside the list and what it reads, for a harness.
    var inspectorPane: ModelInspectorPane { inspector }
    var contentForPicture: NSView? { room }

    /// One key of the sheet's own, pressed for a harness: the level a step warmer or cooler, or
    /// the next server that runs the model in focus.
    func demonstrateLevel(by delta: Int) -> Bool { stepLevel(by: delta) }
    func demonstrateNextRoute() -> Bool { turnRoute() }
    var focusedRow: ModelChooserRow? { chooser.focused }
    var shownServer: String? { chooser.shownMachine?.profileID }

    /// Puts a row's model in the party and says where it went, in the line the sheet keeps for
    /// what a pick will do. A row that is not a model — the server's own choice — has nothing to
    /// put there.
    @discardableResult
    func addToParty(_ row: ModelChooserRow) -> Bool {
        guard let onAddToParty, row.selection != nil else { return false }
        if let said = onAddToParty(row.pick) {
            consequence.stringValue = said
            consequence.textColor = MacTheme.Color.success
            consequence.isHidden = false
        }
        return true
    }

    /// What a right press on a row offers: the party, turning the suggestion down, and the week.
    private func rowMenu(entry index: Int) -> NSMenu? {
        guard entries.indices.contains(index), case .row(let row, let cursor) = entries[index] else {
            return nil
        }
        let menu = NSMenu()
        if onAddToParty != nil, row.selection != nil {
            let item = NSMenuItem(
                title: Localized.text("Add to party"), action: #selector(addToPartyFromMenu(_:)),
                keyEquivalent: "p")
            item.keyEquivalentModifierMask = .command
            item.target = self
            item.tag = index
            menu.addItem(item)
        }
        if row.sectionID == ModelChooser.lookID {
            let item = NSMenuItem(
                title: Localized.text("Don't suggest it"), action: #selector(skipSuggestion), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        if let subject = row.markSubject {
            menu.addItem(
                ClosureMenuItem(title: MarkLookWords.change) { [weak self] in
                    self?.scroll.window.map { AvatarPickerSheet.present(subject, over: $0) }
                })
        }
        if chooser.knowsTheWeek {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            let item = NSMenuItem(
                title: Localized.text("This week on OpenRouter"), action: #selector(openWeekFromMenu),
                keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        guard !menu.items.isEmpty else { return nil }
        chooser.focus(cursor)
        syncSelection()
        syncInspector()
        return menu
    }

    /// The rows the list shows and the views drawing them, for a harness.
    var shownRows: [ModelChooserRow] { chooser.rows }
    var visibleRowViews: [NSView] {
        let range = table.rows(in: table.visibleRect)
        return (range.location..<(range.location + range.length)).compactMap {
            table.view(atColumn: 0, row: $0, makeIfNecessary: false)
        }
    }

    /// Puts the cursor on a row, as the arrows would, and reads it into the pane.
    func demonstrateFocus(on row: ModelChooserRow) -> Bool {
        guard let index = chooser.rows.firstIndex(where: { $0.id == row.id }) else { return false }
        chooser.focus(index)
        syncSelection()
        syncInspector()
        revealCursor()
        return true
    }

    @objc private func addToPartyFromMenu(_ sender: NSMenuItem) {
        guard entries.indices.contains(sender.tag), case .row(let row, _) = entries[sender.tag]
        else { return }
        addToParty(row)
    }

    private func toggle(_ index: Int) {
        chooser.focus(index)
        guard chooser.setExpanded(!(chooser.focused?.isExpanded ?? false), at: index) else {
            return
        }
        rebuildKeepingScroll()
    }

    func expandAction(_ index: Int) -> () -> Void {
        { [weak self] in self?.toggle(index) }
    }

    func togglePinAction(_ index: Int) -> () -> Void {
        { [weak self] in self?.togglePin(at: index) }
    }

    private func togglePin(at index: Int) {
        guard entries.indices.contains(index), case .row(let row, _) = entries[index] else {
            return
        }
        chooser.focus(index)
        guard let selection = row.selection else { return }
        chooser.togglePin(selection)
        rebuildKeepingScroll()
    }
}
