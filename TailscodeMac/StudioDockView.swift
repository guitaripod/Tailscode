import AppKit
import ImageIO
import TailscodeCore
import UniformTypeIdentifiers

/// The brief, read left to right like a sentence: where to start from, the words, how, and go. It is
/// the one floating glass layer of the Studio — the stage under it is opaque canvas and the picture
/// is never covered by it — two rows tall: the start-from slot, the words box with Enhance at its
/// trailing edge and Generate beside it, then the chips, which are Core's `ImageGenField` list
/// wearing the pill look the chat composer's own row does, so the composer's Image lane and the
/// Studio can never disagree about what a picture is made from. The estimate sits quietly at the
/// foot. A rewrite rises out of the top edge as a card over the stage and never moves it.
@MainActor
final class StudioDockView: NSView, StudioDocking {
    var onHeightChange: (() -> Void)?
    var onOpenMachine: ((NSView) -> Void)?
    var onNotice: ((String, StudioOffer?) -> Void)?

    private let brief: any StudioBriefing
    private let glass = NSGlassEffectView()
    private let content = NSView()
    private let slotView: StudioStartSlot
    private let words: PromptEditor
    private let enhance = StudioEnhanceControl()
    private let go = StudioGoButton()
    private let chipRow: StudioChipRow
    private let card = StudioRewriteCard()
    private var lastDraft = ""
    private var lastHeight: CGFloat = 0
    private var popover: NSPopover?

    static let baseHeight: CGFloat = StudioTheme.dockBase
    private static let enhanceHeight: CGFloat = 24
    private static let enhanceInset: CGFloat = 7

    init(brief: any StudioBriefing) {
        self.brief = brief
        words = PromptEditor(placeholder: brief.wordsPlaceholder)
        slotView = StudioStartSlot(brief: brief)
        chipRow = StudioChipRow(brief: brief)
        super.init(frame: .zero)
        glass.cornerRadius = 24
        glass.contentView = content
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        addSubview(glass)
        card.isHidden = true

        words.minimumLines = 2
        words.minimumHeight = 56
        words.maximumLines = 6
        words.footClearance = Self.enhanceHeight + Self.enhanceInset
        words.onFieldHeightChanged = { [weak self] in self?.followWords() }
        words.translatesAutoresizingMaskIntoConstraints = false
        words.setAccessibilityLabel(ImageGenStudioWords.wordsTitle)
        words.onChanged = { [weak self] in self?.wordsChanged() }
        words.onPaste = { [weak self] in self?.takePastedPicture() ?? false }
        words.onCanPaste = { StudioDrop.accepts(.general) }
        slotView.translatesAutoresizingMaskIntoConstraints = false
        enhance.translatesAutoresizingMaskIntoConstraints = false
        go.translatesAutoresizingMaskIntoConstraints = false
        chipRow.translatesAutoresizingMaskIntoConstraints = false
        for view in [slotView, words, go, chipRow] { content.addSubview(view) }
        words.addSubview(enhance)

        let pad: CGFloat = 14
        let rowGap: CGFloat = 10
        NSLayoutConstraint.activate([
            slotView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: pad),
            slotView.topAnchor.constraint(equalTo: content.topAnchor, constant: pad),
            slotView.widthAnchor.constraint(equalToConstant: 56),
            slotView.heightAnchor.constraint(equalToConstant: 56),
            words.leadingAnchor.constraint(equalTo: slotView.trailingAnchor, constant: 12),
            words.topAnchor.constraint(equalTo: content.topAnchor, constant: pad),
            go.leadingAnchor.constraint(equalTo: words.trailingAnchor, constant: 12),
            go.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -pad),
            go.centerYAnchor.constraint(equalTo: slotView.centerYAnchor),
            go.heightAnchor.constraint(equalToConstant: 44),
            chipRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: pad),
            chipRow.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -pad),
            chipRow.heightAnchor.constraint(equalToConstant: 28),
            chipRow.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -pad),
            chipRow.topAnchor.constraint(greaterThanOrEqualTo: slotView.bottomAnchor, constant: rowGap),
            chipRow.topAnchor.constraint(greaterThanOrEqualTo: words.bottomAnchor, constant: rowGap),
            enhance.trailingAnchor.constraint(equalTo: words.trailingAnchor, constant: -8),
            enhance.bottomAnchor.constraint(equalTo: words.bottomAnchor, constant: -Self.enhanceInset),
        ])
        let rowTop = chipRow.topAnchor.constraint(equalTo: content.topAnchor, constant: pad + 56 + rowGap)
        rowTop.priority = .defaultLow
        rowTop.isActive = true

        slotView.onPickLibrary = { [weak self] anchor in self?.presentLibrary(from: anchor) }
        enhance.onEnhance = { [weak self] in self?.startEnhance() }
        enhance.wears(key: StudioKey.enhance.tag)
        words.textView.wears("composer.write")
        enhance.onPicker = { [weak self] anchor in self?.openHelperMenu(from: anchor) }
        go.onPress = { [weak self] in self?.goPressed() }
        go.onSeveral = { [weak self] anchor in self?.openSeveral(from: anchor) }
        chipRow.onWords = { [weak self] anchor, field in self?.presentWords(field, from: anchor) }
        chipRow.onPickLibrary = { [weak self] anchor in self?.presentLibrary(from: anchor) }
        card.onUse = { [weak self] in self?.useRewrite() }
        card.onKeep = { [weak self] in self?.brief.dismissRewrite() }
        card.onAgain = { [weak self] in self?.rewriteAgain() }
        card.onRevise = { [weak self] instruction in
            guard let self else { return }
            self.brief.enhance(self.words.text, instruction: instruction)
        }
        brief.noticeHandler = { [weak self] line, offer in self?.onNotice?(line, offer) }
        go.title = brief.goTitle
        go.offersSeveral = !brief.severalCounts.isEmpty
        registerForDraggedTypes(StudioDrop.registered)

        if !brief.draftWords.isEmpty {
            words.setText(brief.draftWords, caretAtEnd: true)
            lastDraft = brief.draftWords
        }
        syncControls()
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    @objc private func themeChanged() { needsLayout = true }

    var wordsAreFocused: Bool { words.hasFocus }

    func focusWords() { words.focus() }

    /// Starter words and a note from a surface: they land in the box with the caret at the end, and
    /// nothing is sent by it.
    func take(brief text: String) {
        words.setText(text, caretAtEnd: true)
        words.focus()
    }

    var text: String { words.text }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard StudioDrop.accepts(sender.draggingPasteboard) else { return [] }
        slotView.lightUp(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { slotView.lightUp(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        slotView.lightUp(false)
        return hold(StudioDrop.readAll(sender.draggingPasteboard))
    }

    /// Starts from what was dropped or pasted, and says whether there was anything to start from.
    private func hold(_ drops: [StudioDrop]) -> Bool {
        guard !drops.isEmpty else { return false }
        brief.hold(drops: drops) { _ in }
        return true
    }

    override func layout() {
        super.layout()
        glass.frame = bounds
        layoutCard()
    }

    /// In a pane beside others the words come first: what stands next to them gives up its own.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let isNarrow = newSize.width < 480
        go.isCompact = isNarrow
        enhance.isCompact = isNarrow
    }

    func preferredHeight(forWidth width: CGFloat) -> CGFloat {
        let row = max(56, words.fittingSize.height)
        return max(Self.baseHeight, 14 + row + 10 + 28 + 14)
    }

    private func layoutCard() {
        guard !card.isHidden else { return }
        card.frame = cardFrame
    }

    private var cardFrame: NSRect {
        let width = min(bounds.width - 32, 640)
        let height = card.fitting(width: width)
        return NSRect(x: (bounds.width - width) / 2, y: -height - 8, width: width, height: height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if !card.isHidden, card.frame.contains(local), let hit = card.hitTest(convert(local, to: card.superview)) {
            return hit
        }
        return super.hitTest(point)
    }

    /// The studio changed: the words follow it only where it wrote them (a render that landed keeps
    /// its words in the box, a refused one hands them back) and never over what is being typed.
    func studioChanged(_ change: StudioLaneChange) {
        switch change {
        case .everything:
            words.placeholder = brief.wordsPlaceholder
            syncWords()
            syncControls()
            chipRow.reload()
            slotView.reload()
        case .shelf, .tile, .progress, .sketch:
            return
        }
        updateRewriteCard()
        followWords()
    }

    func rewriteChanged() {
        updateRewriteCard()
    }

    private func syncWords() {
        let draft = brief.draftWords
        guard draft != lastDraft else { return }
        lastDraft = draft
        guard words.text.trimmingCharacters(in: .whitespacesAndNewlines) != draft else { return }
        guard !words.hasFocus || words.text.isEmpty else { return }
        words.setText(draft, caretAtEnd: true)
    }

    private func syncControls() {
        let busy = brief.isBusy
        go.mode = busy ? .stop : .generate
        go.cost = brief.goCost
        go.isEnabled = busy || canGenerate
        enhance.state = enhanceState
    }

    private var canGenerate: Bool {
        !brief.isAsking && !words.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var enhanceState: StudioEnhanceControl.Mode {
        if brief.enhancing { return .writing }
        guard let helper = brief.helper else {
            return brief.surveying ? .looking : .find
        }
        return helper.enabled ? .ready(helper) : .off(helper)
    }

    private func wordsChanged() {
        brief.rememberDraft(words.text)
        lastDraft = brief.draftWords
        go.isEnabled = brief.isBusy || canGenerate
        enhance.state = enhanceState
        followWords()
    }

    /// The box measures itself a moment after its words change, so the dock asks for its height again
    /// when the box has taken its own.
    private func followWords() {
        let height = preferredHeight(forWidth: bounds.width)
        guard abs(height - lastHeight) > 0.5 else { return }
        lastHeight = height
        onHeightChange?()
    }

    private func takePastedPicture() -> Bool {
        !StudioDrop.isWords(.general) && hold(StudioDrop.readAll(.general))
    }

    func submit(count: Int = 1) {
        guard !brief.isBusy else { return }
        let text = words.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        brief.submit(prompt: text, count: count)
    }

    func putAwayCard() -> Bool {
        guard brief.draft != nil else { return false }
        brief.dismissRewrite()
        return true
    }

    func startEnhance() {
        let text = words.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        brief.enhance(text)
    }

    private func goPressed() {
        if brief.isBusy { brief.stop() } else { submit() }
    }

    /// The same words asked for several times over, each from a number of its own, with what each
    /// choice should cost.
    private func openSeveral(from anchor: NSView) {
        let menu = NSMenu()
        for count in brief.severalCounts {
            let item = ClosureMenuItem(title: ImageGenJobWords.several(count)) { [weak self] in
                self?.submit(count: count)
            }
            item.subtitle = brief.estimate(count: count)
            item.toolTip = ImageGenJobWords.severalHint
            if count == ImageGenAction.severalCount { StudioKey.several.mark(item) }
            menu.addItem(item)
        }
        if let detail = brief.oneFromEachDetail {
            menu.addItem(.separator())
            let both = ClosureMenuItem(title: CloudWords.oneFromEach) { [weak self] in
                guard let self else { return }
                self.brief.submitToEach(prompt: self.words.text)
            }
            both.subtitle = detail
            both.image = StudioTheme.symbol(CloudWords.oneFromEachSymbol, size: 12)
            menu.addItem(both)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 6), in: anchor)
    }

    private func useRewrite() {
        guard let draft = brief.draft, draft.isUsable else { return }
        words.replaceAll(with: draft.written)
        brief.followWriter(aspect: draft.aspect)
        brief.dismissRewrite()
        words.focus()
    }

    private func rewriteAgain() {
        let source = brief.draft?.original ?? words.text
        brief.enhance(source)
    }

    private func updateRewriteCard() {
        guard let draft = brief.draft else {
            guard !card.isHidden else { return }
            card.dismiss(animated: StudioTheme.motionAllowed)
            return
        }
        let wasHidden = card.isHidden
        card.show(draft)
        let final = cardFrame
        guard wasHidden else {
            card.frame = final
            return
        }
        card.isHidden = false
        guard StudioTheme.motionAllowed else {
            card.alphaValue = 1
            card.frame = final
            return
        }
        card.alphaValue = 0
        card.frame = final.offsetBy(dx: 0, dy: StudioRewriteCard.riseDistance)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = StudioTheme.rewriteRise
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            card.animator().alphaValue = 1
            card.animator().frame = final
        }
    }

    private func presentWords(_ field: StudioWordsField, from anchor: NSView) {
        closePopover()
        let popover = StudioWordsPopover(words: field) { [weak self] words in
            field.apply(words)
            self?.closePopover()
        } cancel: { [weak self] in
            self?.closePopover()
        }
        show(popover, from: anchor)
    }

    private func presentLibrary(from anchor: NSView) {
        closePopover()
        let picker = StudioLibraryPicker(brief: brief) { [weak self] item in
            self?.brief.hold(gallery: item)
            self?.closePopover()
        }
        show(picker, from: anchor)
        brief.refreshLibrary()
    }

    private func show(_ controller: NSViewController, from anchor: NSView) {
        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentViewController = controller
        pop.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        popover = pop
    }

    private func closePopover() {
        popover?.close()
        popover = nil
    }

    private func openHelperMenu(from anchor: NSView) {
        if brief.helperServers.isEmpty, !brief.surveying { brief.surveyHelpers() }
        let menu = NSMenu()
        let current = brief.helper
        if let device = BriefDevice.helper {
            let item = ClosureMenuItem(title: device.name) { [weak self] in self?.brief.writeOnDevice() }
            item.subtitle = BriefDeviceWords.staysHere
            item.state = current?.isOnDevice == true ? .on : .off
            menu.addItem(item)
            menu.addItem(.separator())
        }
        for server in brief.helperServers {
            let heading = NSMenuItem(title: server.heading, action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            for model in server.models {
                let item = ClosureMenuItem(title: model.label) { [weak self] in
                    self?.brief.setHelper(ImageGenHelper(address: server.address, model: model))
                }
                item.subtitle = model.detail ?? ""
                item.state = current?.address == server.address && current?.model == model.id ? .on : .off
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }
        if brief.surveying {
            let looking = NSMenuItem(title: ImageGenRewriteWords.lookingTitle, action: nil, keyEquivalent: "")
            looking.isEnabled = false
            menu.addItem(looking)
        } else {
            if brief.helperServers.isEmpty {
                let none = NSMenuItem(
                    title: ImageGenRewriteWords.noneFoundTitle(besideDevice: BriefDevice.helper != nil), action: nil,
                    keyEquivalent: "")
                none.isEnabled = false
                none.toolTip = ImageGenRewriteWords.noneFoundHint
                menu.addItem(none)
            }
            let again = ClosureMenuItem(title: ImageGenRewriteWords.lookAgainTitle) { [weak self] in
                self?.brief.surveyHelpers()
            }
            again.toolTip = ImageGenRewriteWords.lookAgainHint
            menu.addItem(again)
        }
        if let current, !current.isOnDevice {
            let toggle = ClosureMenuItem(
                title: current.enabled ? ImageGenRewriteWords.offTitle : ImageGenRewriteWords.onTitle
            ) { [weak self] in
                self?.brief.toggleHelper()
            }
            toggle.toolTip = current.enabled ? ImageGenWords.helperOffHint : current.displayHost
            menu.addItem(toggle)
        }
        let yours = ClosureMenuItem(title: YourModelWords.menuTitle) {
            let main = NSApp.windows.lazy.compactMap { $0.windowController as? MainWindowController }.first
            main?.presentPreferences(page: PreferencesWindow.page(named: "yourModel"))
        }
        yours.toolTip = YourModelWords.menuHint
        menu.addItem(.separator())
        menu.addItem(yours)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4), in: anchor)
    }

}
