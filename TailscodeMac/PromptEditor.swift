import AppKit
import TailscodeCore

/// The prompt box, as one thing rather than as a habit each surface repeats. A question typed to
/// start a conversation and a question typed inside one are the same act, so they are the same
/// view: a text view as tall as what is in it that stops at the height the settings window sets,
/// wrapping instead of scrolling sideways, carrying the vim engine that shadows it, the ultracode
/// aura that says the powers are on, and the placeholder that says what the box is for.
///
/// It owns composition and nothing else — where the words go, what may ride with them and which
/// keys mean send are the surface's to decide, because a chat has a conversation to send into and
/// a quick ask has a machine to mint one on.
@MainActor
final class PromptEditor: NSView {
    let vim = VimEngine()

    /// Every path that changes what is in the box lands here — a keystroke, a vim edit, a
    /// completion accepted — so a surface can record its draft in one place.
    var onChanged: (() -> Void)?
    /// Whether the box took the pasteboard for itself. Words are handed back to AppKit rather
    /// than re-implemented, which is what keeps undo, selection and the system's own behaviour.
    var onPaste: (() -> Bool)?
    /// Whether the clipboard holds something the box itself cannot read but the surface can: a
    /// chat's box and the quick ask take a picture as an attachment, the Studio's words as the
    /// start of the next render. A surface that sets `onPaste` for pictures has to set this too, or
    /// ⌘V never reaches it.
    var onCanPaste: (() -> Bool)?
    /// What vim made of a key, for the surface to send, to let go of the box, or to say the mode.
    var onVim: ((VimOutcome) -> Void)?
    /// The keyboard came to the box or left it.
    var onKeyboardMoved: (() -> Void)?
    /// The person changed the box with their own hands while a take was writing into it.
    var onEditDuringDictation: (() -> Void)?
    /// The person changed the box with their own hands while no take was writing into it.
    var onEditOutsideDictation: (() -> Void)?
    /// The field took a new height. A surface sized to its contents asks for that size again.
    var onFieldHeightChanged: (() -> Void)?
    let dictationEdge = MacDictationEdge()
    /// The voice across the field while a take's words wait for its end.
    let dictationRibbon = MacDictationRibbon()
    private var ribbonToken = 0
    private var glowToken = 0
    private(set) var dictating = false
    /// The box as it was before the take in it, which still holds a chip the take was spoken over.
    private var standing: NSAttributedString?
    private var writingDictation = false
    private var restingPlaceholder = ""
    private var suggestion: String?
    private var keyHint: String?

    let caretView = PromptCaretView()
    let chipLetters = PromptChipLetters()
    /// Vim's own words are being written, so nothing about them is news to it.
    var showingVim = false
    /// A press is being followed, and where it began, until it is let go.
    var isPointing = false
    var dragStart: Int?
    /// What vim last put on the clipboard, chips and all, and which copy of the Mac's that was.
    var copied: (change: Int, words: String)?
    private var vimWasOn = PromptEditor.vimPreferred

    let textView = PastingTextView()
    private let scrollView = NSScrollView()
    let fieldContainer = FocusingField()
    private let placeholderLabel = NSTextField(labelWithString: "")
    private var placeholderLeading: NSLayoutConstraint?
    /// What the box says after its chips while it holds nothing else: who reads the words.
    var chipPlaceholder: String? {
        didSet { if chipPlaceholder != oldValue { refreshPlaceholder() } }
    }
    /// A chip in the box was pressed, or taken with Return while selected, at this UTF-16 offset.
    var onChipPressed: ((Int) -> Void)?
    private var fieldHeight: NSLayoutConstraint?
    /// The height the box is easing to after a send, so a measure asked for mid-motion that wants
    /// the same height leaves the motion alone instead of landing it early.
    private var settleTarget: CGFloat?
    private var isMeasuring = false
    private var scrollBottom: NSLayoutConstraint?
    private var footer: NSView?
    private var footerRoom: CGFloat = 0
    private(set) var footerShown = false
    private var footerToken = 0
    static let footerHeight: CGFloat = 18
    private lazy var aura = ComposerAura(
        around: fieldContainer, cornerRadius: MacTheme.Radius.control)

    static var sendOnReturn: Bool {
        UserDefaults.standard.object(forKey: "tailscode.sendOnReturn") as? Bool ?? true
    }

    private static var composerLines: Int {
        let stored = UserDefaults.standard.integer(forKey: "tailscode.composerLines")
        return stored == 0 ? 12 : min(20, max(1, stored))
    }

    /// How many lines tall the box is when empty, for a surface whose box is the main thing on it:
    /// the Studio's words open on two. One for every other surface, which is what it always was.
    var minimumLines = 1 {
        didSet { scheduleMeasure() }
    }

    /// A floor in points under the box's height, for a surface that lines it up beside something of
    /// a fixed size. Zero leaves the height to the lines.
    var minimumHeight: CGFloat = 0 {
        didSet { scheduleMeasure() }
    }

    /// Where the box stops growing and scrolls, for a surface that has its own ceiling. Nil leaves
    /// it to the setting every other prompt box in the app answers to.
    var maximumLines: Int? {
        didSet { scheduleMeasure() }
    }

    /// The strip along the box's foot that belongs to a control standing on it, the Studio's Enhance.
    /// One line of words clears it by being above it; from the second on the words stop over the strip
    /// and the box is taller by it, so they are never read through the control.
    var footClearance: CGFloat = 0 {
        didSet { scheduleMeasure() }
    }

    /// A box that is the largest thing on its surface — the quick ask's — draws no edge at rest
    /// and sets its words a size up; the vim modes still colour the edge, since that is the mode
    /// speaking rather than the box.
    var isBare = false {
        didSet {
            applyRamp()
            refreshMode()
            scheduleMeasure()
        }
    }

    var resting: NSColor { isBare ? .clear : Self.restingBorder }

    init(placeholder: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        restingPlaceholder = placeholder
        placeholderLabel.stringValue = placeholder
        build()
        textView.setAccessibilityLabel(placeholder)
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
        refreshMode()
        scheduleMeasure()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func themeChanged() {
        refreshMode()
    }

    private func build() {
        textView.isRichText = false
        textView.textContainerInset = NSSize(width: MacTheme.Spacing.s, height: MacTheme.Spacing.s)
        textView.drawsBackground = false
        textView.allowsUndo = true
        textView.delegate = self
        textView.onPaste = { [weak self] in self?.takesPaste() ?? false }
        textView.onPasted = { [weak self] in self?.tellVim() }
        textView.onCanPaste = { [weak self] in self?.canTakeClipboard ?? false }
        textView.onPointerFocus = { [weak self] in self?.pointerFocused() }
        textView.onPointing = { [weak self] start in self?.pointing(from: start) }
        textView.onFocusChanged = { [weak self] here in self?.keyboardMoved(here: here) }
        textView.onChipPress = { [weak self] location in self?.onChipPressed?(location) }
        textView.takesKeyboard { [weak self] in self?.enter(with: VimKey(character: "i")) }
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.unregisterDraggedTypes()
        wireVim()

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        keepTextUnderThePlaceholder()
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        placeholderLabel.textColor = MacTheme.Color.onGlassSecondary
        placeholderLabel.lineBreakMode = .byTruncatingTail
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        applyRamp()

        fieldContainer.target = textView
        fieldContainer.wantsLayer = true
        fieldContainer.layer?.cornerRadius = MacTheme.Radius.control
        fieldContainer.layer?.borderWidth = 1
        fieldContainer.layer?.borderColor = resting.cgColor
        fieldContainer.translatesAutoresizingMaskIntoConstraints = false
        fieldContainer.addSubview(scrollView)
        fieldContainer.addSubview(placeholderLabel)
        fieldContainer.addSubview(dictationRibbon)
        addSubview(fieldContainer)
        dictationEdge.cornerRadius = MacTheme.Radius.control
        addSubview(dictationEdge)

        let height = fieldContainer.heightAnchor.constraint(equalToConstant: 34)
        fieldHeight = height
        NSLayoutConstraint.activate([
            height,
            fieldContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            fieldContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            fieldContainer.topAnchor.constraint(equalTo: topAnchor),
            fieldContainer.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: fieldContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: fieldContainer.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: fieldContainer.topAnchor),
            scrollBottomConstraint(),
            placeholderLeadingConstraint(),
            placeholderLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: fieldContainer.trailingAnchor,
                constant: -(MacTheme.Spacing.s + 5)),
            placeholderLabel.topAnchor.constraint(
                equalTo: fieldContainer.topAnchor, constant: MacTheme.Spacing.s),
            dictationEdge.leadingAnchor.constraint(equalTo: fieldContainer.leadingAnchor),
            dictationEdge.trailingAnchor.constraint(equalTo: fieldContainer.trailingAnchor),
            dictationEdge.topAnchor.constraint(equalTo: fieldContainer.topAnchor),
            dictationEdge.bottomAnchor.constraint(equalTo: fieldContainer.bottomAnchor),
            dictationRibbon.leadingAnchor.constraint(
                equalTo: fieldContainer.leadingAnchor, constant: MacTheme.Spacing.s + 3),
            dictationRibbon.trailingAnchor.constraint(
                equalTo: fieldContainer.trailingAnchor, constant: -(MacTheme.Spacing.s + 3)),
            dictationRibbon.topAnchor.constraint(equalTo: fieldContainer.topAnchor),
            dictationRibbon.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
        ])
    }

    private func placeholderLeadingConstraint() -> NSLayoutConstraint {
        let leading = placeholderLabel.leadingAnchor.constraint(
            equalTo: fieldContainer.leadingAnchor, constant: Self.placeholderInset)
        placeholderLeading = leading
        return leading
    }

    private static let placeholderInset = MacTheme.Spacing.s + 5

    /// A scroll view that reaches under a window's titlebar is inset by AppKit by the part of the bar
    /// it sits under, and the quick ask's box sits at the top of a titled panel whose bar is hidden:
    /// the words and the caret were pushed fourteen points below the placeholder, which is drawn
    /// outside the scroll view and was not. The box is never under a bar it has to clear.
    private func keepTextUnderThePlaceholder() {
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
    }

    /// The ramp is read rather than remembered: the box is set in the role that exists for what a
    /// person types, and what that role is worth changes with the window's type scale.
    private func applyRamp() {
        let base = MacTheme.Ramp.font(.composer)
        let font = isBare ? NSFont(descriptor: base.fontDescriptor, size: base.pointSize * 1.25) ?? base : base
        textView.font = font
        placeholderLabel.font = font
    }

    /// The edge of the field at rest. The box floats inside the composer's glass, and glass
    /// resolves its own light or dark register from whatever is behind it — only a system colour
    /// follows it there, so a palette hex would sit on the material without flipping with it.
    private static var restingBorder: NSColor {
        MacTheme.Color.onGlassSecondary.withAlphaComponent(0.35)
    }

    override func layout() {
        super.layout()
        scheduleMeasure()
        aura.layout()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshMode()
    }

    var placeholder: String {
        get { restingPlaceholder }
        set {
            restingPlaceholder = newValue
            textView.setAccessibilityLabel(newValue)
            refreshPlaceholder()
        }
    }

    func showSuggestion(_ text: String?) {
        guard suggestion != text else { return }
        suggestion = text
        refreshPlaceholder()
    }

    var hasSuggestion: Bool { suggestion != nil }

    /// What the empty box says while the keys are the app's: which of them comes back to it.
    func showKeyHint(_ hint: String?) {
        guard keyHint != hint else { return }
        keyHint = hint
        refreshPlaceholder()
    }

    private func refreshPlaceholder() {
        placeholderLeading?.constant = Self.placeholderInset
        if let chipPlaceholder, holdsOnlyChips, !dictating {
            placeholderLabel.stringValue = chipPlaceholder
            placeholderLabel.isHidden = false
            placeholderLeading?.constant = Self.placeholderInset + chipsWidth
            textView.setAccessibilityLabel(chipPlaceholder)
            return
        }
        if let suggestion, textView.string.isEmpty, !dictating {
            placeholderLabel.stringValue = suggestion
            placeholderLabel.isHidden = false
            textView.setAccessibilityLabel(suggestion)
        } else {
            placeholderLabel.stringValue =
                dictating ? DictationReading.listeningPlaceholder : keyHint ?? restingPlaceholder
            placeholderLabel.isHidden = !textView.string.isEmpty
            textView.setAccessibilityLabel(restingPlaceholder)
        }
    }

    /// Where a take's words would go: the text before the selection and the text after it, and the
    /// selection itself so a cancel can put the caret back.
    func dictationAnchor() -> (insertion: DictationInsertion, selection: NSRange) {
        let text = textView.string as NSString
        let range = textView.selectedRange()
        let start = min(range.location, text.length)
        let end = min(range.location + range.length, text.length)
        return (DictationInsertion(before: text.substring(to: start), after: text.substring(from: end)), range)
    }

    /// Opens or closes the box to a take: the placeholder says it is listening, the ultracode
    /// aura steps aside for the lit edge, and the words the take writes are not the person's typing.
    func setDictating(_ value: Bool) {
        guard value != dictating else { return }
        if value, let storage = textView.textStorage { standing = NSAttributedString(attributedString: storage) }
        dictating = value
        refreshPlaceholder()
        aura.setParked(value)
    }

    /// Words the box is written anew with, every chip they still hold in its place.
    private func seated(_ words: String) -> NSAttributedString {
        let text = NSMutableAttributedString(string: words, attributes: baseAttributes)
        seatChips(in: text)
        return text
    }

    private func seatChips(in text: NSMutableAttributedString) {
        let now = textView.textStorage.map { NSAttributedString(attributedString: $0) }
        ChipSeats.seat(text, from: [now, standing].compactMap { $0 })
    }

    var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: textView.font ?? MacTheme.Ramp.font(.composer), .foregroundColor: NSColor.textColor]
    }

    var chipTextView: PastingTextView { textView }
    var chipFont: NSFont { textView.font ?? MacTheme.Ramp.font(.composer) }
    var chipBaseAttributes: [NSAttributedString.Key: Any] { baseAttributes }

    /// The box with a take in it, outside the undo history: only the take's last state becomes an
    /// undo step, in `commitDictation`.
    func showDictation(_ composition: DictationComposition, struck: Bool) {
        writingDictation = true
        let storage = textView.textStorage
        let text = NSMutableAttributedString(string: composition.text, attributes: baseAttributes)
        text.addAttribute(
            .foregroundColor, value: MacTheme.Color.accent.withAlphaComponent(0.9), range: composition.heardUTF16)
        if struck {
            text.addAttributes(
                [.foregroundColor: NSColor.tertiaryLabelColor, .strikethroughStyle: NSUnderlineStyle.single.rawValue],
                range: composition.takeUTF16)
        }
        seatChips(in: text)
        storage?.setAttributedString(text)
        textView.typingAttributes = baseAttributes
        textView.setSelectedRange(NSRange(location: composition.caretUTF16, length: 0))
        textView.scrollRangeToVisible(textView.selectedRange())
        writingDictation = false
        contentChanged()
    }

    /// The take's words as one undo step back to the box as it was before the take. The caret goes
    /// after the take unless the caller names where the typing left it.
    func commitDictation(_ composition: DictationComposition, from original: String, caretUTF16: Int? = nil) {
        writingDictation = true
        let before = seated(original)
        let after = seated(composition.text)
        textView.textStorage?.setAttributedString(before)
        let whole = NSRange(location: 0, length: (original as NSString).length)
        if composition.text != original, textView.shouldChangeText(in: whole, replacementString: composition.text) {
            textView.breakUndoCoalescing()
            textView.textStorage?.replaceCharacters(
                in: whole, with: after)
            textView.didChangeText()
            textView.undoManager?.setActionName(DictationReading.undoActionName)
        }
        textView.typingAttributes = baseAttributes
        let length = (textView.string as NSString).length
        textView.setSelectedRange(NSRange(location: min(caretUTF16 ?? composition.caretUTF16, length), length: 0))
        textView.scrollRangeToVisible(textView.selectedRange())
        writingDictation = false
        setDictating(false)
        tellVim()
        contentChanged()
    }

    /// Trades the words for the ribbon while a take's words wait for its end, and back: the words
    /// and the placeholder fade out as the voice fades in.
    func setDictationRibbonShown(_ shown: Bool) {
        let ribbon = dictationRibbon
        if shown { ribbon.isHidden = false }
        ribbonToken += 1
        let token = ribbonToken
        NSAnimationContext.runAnimationGroup { context in
            context.duration = shown ? 0.18 : 0.26
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            ribbon.alphaValue = shown ? 1 : 0
            self.scrollView.alphaValue = shown ? 0 : 1
            self.placeholderLabel.alphaValue = shown ? 0 : 1
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.ribbonToken == token, !shown else { return }
                ribbon.isHidden = true
            }
        }
    }

    /// Words a take that waited for its end has just landed arrive lit in the accent and dry into
    /// the text's ink, so the eye finds what came in without reading the box again.
    func glowDictation(_ range: NSRange) {
        guard let storage = textView.textStorage, range.length > 0, NSMaxRange(range) <= storage.length else { return }
        glowToken += 1
        let token = glowToken
        let expected = textView.string
        let steps = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 10
        paintGlow(range, dryness: 0)
        for step in 1...steps {
            let delay = 0.4 + 0.5 * Double(step) / Double(steps)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.glowToken == token else { return }
                guard self.textView.string == expected else {
                    self.glowToken += 1
                    self.paintGlow(NSRange(location: 0, length: storage.length), dryness: 1)
                    return
                }
                self.paintGlow(range, dryness: Double(step) / Double(steps))
            }
        }
    }

    private func paintGlow(_ range: NSRange, dryness: Double) {
        guard let storage = textView.textStorage, NSMaxRange(range) <= storage.length, range.length > 0 else { return }
        var color = NSColor.textColor
        if dryness < 1 {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let ink = NSColor.textColor.usingColorSpace(.sRGB) ?? .textColor
                let lit = MacTheme.Color.accent.usingColorSpace(.sRGB) ?? MacTheme.Color.accent
                color = lit.blended(withFraction: CGFloat(dryness), of: ink) ?? ink
            }
        }
        storage.addAttribute(.foregroundColor, value: color, range: range)
    }

    /// The box exactly as it was before a take that was thrown away.
    func restoreDictation(_ original: String, selection: NSRange) {
        writingDictation = true
        textView.textStorage?.setAttributedString(seated(original))
        let length = (original as NSString).length
        let location = min(selection.location, length)
        textView.setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
        textView.typingAttributes = baseAttributes
        writingDictation = false
        setDictating(false)
        tellVim()
        contentChanged()
    }

    /// The words stay exactly as shown, in ink: a take stopped by typing or by leaving the chat.
    func keepDictationAsShown() {
        if let storage = textView.textStorage {
            ChipSeats.ink(storage, baseAttributes, in: NSRange(location: 0, length: storage.length))
        }
        textView.typingAttributes = baseAttributes
        setDictating(false)
    }

    var text: String { textView.string }

    /// Whether Paste is offered for what only the surface can read. A box that is locked while its
    /// question is out takes nothing.
    var canTakeClipboard: Bool { isEditable && onCanPaste?() == true }

    var isEditable: Bool {
        get { textView.isEditable }
        set { textView.isEditable = newValue }
    }

    var hasFocus: Bool { window?.firstResponder === textView }

    /// Told when the box takes the keyboard and when it gives it up, for the edge a theme
    /// strikes while it holds it.
    var onFocusChanged: ((Bool) -> Void)?

    /// Whether keys come here now, on the text view's own word: the window names its first responder
    /// only once the view has said yes.
    private(set) var hasKeyboard = false

    private func keyboardMoved(here: Bool) {
        hasKeyboard = here
        if here { showKeyHint(nil) }
        refreshMode()
        onFocusChanged?(here)
        onKeyboardMoved?()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil, hasKeyboard { keyboardMoved(here: false) }
    }

    /// Whether an input method is still composing in the box — a Japanese or Chinese candidate
    /// open, a Korean syllable not yet committed. Return, Escape, Tab and the arrows belong to the
    /// input method until then: a Return that sent the message instead of committing the
    /// candidate made the box unusable in three of the languages the app speaks.
    var isComposing: Bool { textView.hasMarkedText() }

    /// Where the popover that completes a command hangs from, and where a surface measures the
    /// box for anything it draws beside it.
    var fieldView: NSView { fieldContainer }

    var focusTarget: NSView { textView }

    /// How far below the box's top edge the middle of its first line falls — where the placeholder
    /// stands and where the first words land — for a surface that lines a mark or a button up with
    /// the words rather than with the box's edge.
    var firstLineMiddle: CGFloat {
        let font = textView.font ?? MacTheme.Ramp.font(.composer)
        return textView.textContainerInset.height + ceil(font.ascender - font.descender + font.leading) / 2
    }

    func focus() {
        window?.makeFirstResponder(textView)
    }

    /// AppKit follows a press until it is let go and draws the selection as it goes, so vim's caret
    /// stands aside until then and is told where the press ended. Vim is told first where the caret was,
    /// since a press while letters are being typed ends one change and begins another.
    private func pointing(from start: Int?) {
        if start != nil, hasVim { vim.awaitPointer(text: vimText, cursor: caret) }
        isPointing = start != nil
        if let start { dragStart = start } else { followPointer() }
        if start == nil { dragStart = nil }
        showCaret()
    }

    func setText(_ text: String, caretAtEnd: Bool) {
        textView.string = text
        if caretAtEnd {
            textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
        contentChanged()
    }

    /// Puts the caret at a character offset, for words written with a place left for the person.
    func placeCaret(at offset: Int) {
        let text = textView.string
        let index = text.index(text.startIndex, offsetBy: max(0, min(offset, text.count)))
        let location = NSRange(index..<index, in: text).location
        textView.setSelectedRange(NSRange(location: location, length: 0))
        tellVim()
    }

    /// A path clicked in the file tree, or a command picked from a menu, lands where the caret is
    /// standing rather than at the end of whatever sentence is half-written — and it goes through
    /// the text view, so it replaces the selection and joins AppKit's own undo. Vim is told, so `u`
    /// takes it back whole.
    func insertAtCaret(_ text: String) {
        if !putOverSelection(text) {
            textView.insertText(text, replacementRange: textView.selectedRange())
            tellVim()
            contentChanged()
        }
        focus()
    }

    /// Puts other words in the box through the text view rather than around it, so the sentence that
    /// was there is one ⌘Z away: a rewrite taken is never a rewrite that cannot be taken back.
    func replaceAll(with text: String) {
        let whole = NSRange(location: 0, length: (textView.string as NSString).length)
        textView.insertText(text, replacementRange: whole)
        tellVim()
        contentChanged()
        focus()
    }

    func selectedText() -> String? {
        let range = textView.selectedRange()
        guard range.length > 0 else { return nil }
        return (textView.string as NSString).substring(with: range)
    }

    /// Settings changed underneath a live box: a vim toggle must move the caret and the border to
    /// the truth right now, typing either way so no draft ends up behind a caret that commands, and a
    /// new height ceiling re-measures the field.
    func applyPreferences() {
        if hasVim != vimWasOn {
            vimWasOn = hasVim
            restartVim()
        }
        applyRamp()
        refreshMode()
        scheduleMeasure()
    }

    func auraActive(effort: String?, inFlight: Bool) -> Bool {
        Ultracode.auraActive(effort: effort, draft: textView.string, inFlightInvoked: inFlight)
    }

    var auraTier: PowerTier { aura.tier }

    /// Wears `tier` with a crossfade; the box never transforms, since the agent powers up only
    /// when a message goes out at a higher level, and answers a pick through `shiftingAura`.
    func wearAura(_ tier: PowerTier) {
        aura.wear(tier)
    }

    /// Runs `change`, a pick of the level, and lets the box answer it as a pick is set
    /// (`ComposerAura.shifting`), `level` read before and after.
    @discardableResult
    func shiftingAura<Result>(level: () -> String?, _ change: () -> Result) -> Result {
        aura.shifting(level: level, change)
    }

    /// Plays what a message just sent set off round this box, its agent `calledUp` out of it when the
    /// chat came into the window with the message.
    func transform(_ up: SentEffort.PowerUp, calledUp: Bool = false) {
        var lift = (window?.windowController as? MainWindowController)?.liftedFace(from: up.from, to: up.move.tier)
        lift?.box = fieldContainer
        lift?.begins = up.begins
        lift?.calledUp = calledUp
        TransformationStage.play(
            up.move, on: window.flatMap(TransformationStage.Surface.init(window:)), box: fieldContainer, aura: aura, lift: lift)
    }

    func setAuraParked(_ parked: Bool) {
        aura.setParked(parked)
    }

    private func scrollBottomConstraint() -> NSLayoutConstraint {
        let constraint = scrollView.bottomAnchor.constraint(equalTo: fieldContainer.bottomAnchor)
        scrollBottom = constraint
        return constraint
    }

    /// The box's last line: what a take says about itself, inside the field under the words rather
    /// than a label outside it, set trailing so it ends beside the microphone. While it shows, the
    /// words stop a line short of the field's bottom and the field grows by that line, so the caret
    /// and the last words are never under it.
    /// Types as a person would, through the text view's own path, for the self-test.
    func harnessType(_ words: String) {
        textView.insertText(words, replacementRange: textView.selectedRange())
    }

    func mountDictationFooter(_ view: NSView) {
        guard footer == nil else { return }
        view.translatesAutoresizingMaskIntoConstraints = false
        view.alphaValue = 0
        view.isHidden = true
        fieldContainer.addSubview(view)
        NSLayoutConstraint.activate([
            view.trailingAnchor.constraint(equalTo: fieldContainer.trailingAnchor, constant: -(MacTheme.Spacing.s + 2)),
            view.leadingAnchor.constraint(greaterThanOrEqualTo: fieldContainer.leadingAnchor, constant: MacTheme.Spacing.s),
            view.widthAnchor.constraint(
                lessThanOrEqualTo: fieldContainer.widthAnchor, constant: -(MacTheme.Spacing.s * 2 + 2)),
            view.bottomAnchor.constraint(equalTo: fieldContainer.bottomAnchor, constant: -3),
            view.heightAnchor.constraint(equalToConstant: Self.footerHeight),
        ])
        footer = view
    }

    func setDictationFooterShown(_ shown: Bool, animated: Bool) {
        guard let footer, shown != footerShown else { return }
        footerShown = shown
        footerToken += 1
        let token = footerToken
        footerRoom = shown ? Self.footerHeight + 3 : 0
        if shown { footer.isHidden = false }
        let motion = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? (motion ? 0.2 : 0.12) : 0
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            footer.alphaValue = shown ? 1 : 0
            self.measureField(animated: motion)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.footerToken == token, !self.footerShown else { return }
                footer.isHidden = true
            }
        }
    }

    func contentChanged() {
        refreshPlaceholder()
        scheduleMeasure()
        hearOutsideEdit()
        onChanged?()
    }

    /// The prompt box is as tall as what is in it: one line when empty, taller as the text wraps
    /// or a paragraph is pasted, and it stops growing at `tailscode.composerLines` — after which
    /// it scrolls, so nothing beside it is squeezed off the screen. Measured on the next runloop
    /// pass, never inline: a text view that was just emptied still reports the height it had
    /// until the next layout.
    private func scheduleMeasure() {
        guard !isMeasuring else { return }
        isMeasuring = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isMeasuring = false
            self.measureField()
            self.showCaret()
        }
    }

    /// The box settling to one line as the words it held leave for the transcript: measured at once
    /// rather than a hop later — an empty box needs no layout to know its height — and moved on the
    /// same clock as the prompt rising, so the two read as one motion. Reduced motion lands at once.
    func settleAfterSend(duration: TimeInterval, curve: CAMediaTimingFunction) {
        guard textView.string.isEmpty else { return }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, window != nil else {
            measureField()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = curve
            measureField(through: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.settleTarget = nil }
        }
    }

    /// The measure without the hop, for the self-test, which holds the main queue while it runs.
    func measureNow() { measureField() }

    private func measureField(animated: Bool = false, through animator: Bool = false) {
        guard let font = textView.font else { return }
        let line = ceil(font.ascender - font.descender + font.leading)
        let inset = textView.textContainerInset.height * 2 + 2 + footerRoom
        let floor = max(line * CGFloat(max(1, minimumLines)) + inset, minimumHeight + footerRoom)
        let ceiling = max(floor, line * CGFloat(maximumLines ?? Self.composerLines) + inset)
        var wanted = floor
        var clearance: CGFloat = 0
        if !textView.string.isEmpty {
            var used = floor
            if let layout = textView.textLayoutManager {
                layout.ensureLayout(for: layout.documentRange)
                used = layout.usageBoundsForTextContainer.height + inset
            } else if let manager = textView.layoutManager, let container = textView.textContainer {
                manager.ensureLayout(for: container)
                used = manager.usedRect(for: container).height + inset
            }
            if used - inset > line * 1.5 { clearance = footClearance }
            wanted = max(floor, min(ceiling, ceil(used)) + clearance)
        }
        scrollBottom?.constant = -(footerRoom + clearance)
        if !animator, let settleTarget, abs(settleTarget - wanted) <= 0.5 { return }
        guard let fieldHeight, abs(fieldHeight.constant - wanted) > 0.5 else { return }
        if animator {
            settleTarget = wanted
            fieldHeight.animator().constant = wanted
        } else {
            settleTarget = nil
            fieldHeight.constant = wanted
        }
        if animated { superview?.layoutSubtreeIfNeeded() }
        onFieldHeightChanged?()
    }
}

extension PromptEditor: NSTextViewDelegate {
    /// A keystroke that types or takes away the word that summons ultracode is answered by the box
    /// the way a picked level is; a draft put back by the app is not.
    func textDidChange(_ notification: Notification) {
        aura.shifting(level: { nil }) { contentChanged() }
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        markSelectedChips()
        followPointer()
    }

    func textView(
        _ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?
    ) -> Bool {
        if !writingDictation {
            if dictating { onEditDuringDictation?() } else { onEditOutsideDictation?() }
        }
        return true
    }
}

/// The visible box of the prompt, every point of which is the text view's. The words sit inside a
/// scroll view that can be a point or two shorter than the box, a placeholder label is drawn over
/// the field, and a press on either used to land on something that takes no keyboard — the box
/// looked clicked and showed no caret until the chat was left and entered again. A scroller keeps
/// its own presses, so a long draft can still be scrolled by hand.
@MainActor
final class FocusingField: NSView {
    weak var target: NSView?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSScroller || hit is NSButton ? hit : target ?? hit
    }
}

/// A text view whose paste is asked about first. AppKit routes ⌘V and the Edit menu's Paste to
/// `paste(_:)`, so one override covers both, and the composer answers whether it took the
/// clipboard for itself — a paste that was words is handed straight back to AppKit rather than
/// re-implemented, which is what keeps undo, selection and the system's own behaviour intact.
final class PastingTextView: NSTextView {
    var onPaste: (() -> Bool)?
    /// The view put the pasteboard's words in itself.
    var onPasted: (() -> Void)?
    var onCanPaste: (() -> Bool)?
    var onPointerFocus: (() -> Void)?
    /// A press began, at the place its selection starts from, or was let go.
    var onPointing: ((Int?) -> Void)?
    /// Told when the box takes the keyboard and when it gives it up.
    var onFocusChanged: ((Bool) -> Void)?
    /// A press on a chip, at its UTF-16 offset.
    var onChipPress: ((Int) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        if took, NSApp.currentEvent?.type == .leftMouseDown { onPointerFocus?() }
        if took { onFocusChanged?(true) }
        return took
    }

    override func resignFirstResponder() -> Bool {
        let gave = super.resignFirstResponder()
        if gave { onFocusChanged?(false) }
        return gave
    }

    override func paste(_ sender: Any?) {
        guard onPaste?() != true else { return }
        super.paste(sender)
        onPasted?()
    }

    /// The first Backspace after a chip selects it, so a whole model never leaves on a stray key;
    /// the second takes it.
    override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, selection.location > 0, chip(at: selection.location - 1) != nil {
            setSelectedRange(NSRange(location: selection.location - 1, length: 1))
            return
        }
        super.deleteBackward(sender)
    }

    /// A press on a chip opens its menu rather than putting the caret beside it.
    override func mouseDown(with event: NSEvent) {
        if let location = chipLocation(under: event) {
            setSelectedRange(NSRange(location: location, length: 1))
            onChipPress?(location)
            return
        }
        let pressed = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        onPointing?(event.modifierFlags.contains(.shift) ? selectedRange().location : pressed)
        super.mouseDown(with: event)
        onPointing?(nil)
    }

    func chip(at location: Int) -> PeerChipAttachment? {
        guard let storage = textStorage, location >= 0, location < storage.length else { return nil }
        return storage.attribute(.attachment, at: location, effectiveRange: nil) as? PeerChipAttachment
    }

    /// The chip under a press, found by the screen rectangles of the characters either side of
    /// where the press would put the caret, so it holds under either text system.
    private func chipLocation(under event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        guard let window else { return nil }
        let screen = window.convertPoint(toScreen: event.locationInWindow)
        for location in [index - 1, index] where chip(at: location) != nil {
            let rect = firstRect(forCharacterRange: NSRange(location: location, length: 1), actualRange: nil)
            if rect.insetBy(dx: -1, dy: -2).contains(screen) { return location }
        }
        return nil
    }

    /// AppKit decides whether Paste is available before it ever sends `paste:`, and a plain text
    /// view refuses a pasteboard that holds only a picture. A surface that can take one — the
    /// Studio holds it as the start of the next render — answers yes here, so ⌘V reaches `paste`.
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        let pastes =
            item.action == #selector(NSText.paste(_:))
            || item.action == #selector(NSTextView.pasteAsPlainText(_:))
        if pastes, onCanPaste?() == true { return true }
        return super.validateUserInterfaceItem(item)
    }

    /// A file dragged onto the prompt box is an attachment, not a path pasted into the draft, so
    /// the box takes no drag at all and the drop falls through to the surface that registered for
    /// it. AppKit re-registers a text view's drag types whenever its editability changes, which is
    /// why the refusal has to be an override rather than one call at build time.
    override func updateDragTypeRegistration() {
        unregisterDraggedTypes()
    }

    override func pasteAsPlainText(_ sender: Any?) {
        guard onPaste?() != true else { return }
        super.pasteAsPlainText(sender)
        onPasted?()
    }

    /// ⌘⌫ is delete-to-line-start in every text field on the Mac, and it is also the chord of the
    /// menu's Delete conversation. A key equivalent reaches the view under the cursor before the
    /// menu bar, so the box takes it here and the menu never sees a person editing a draft.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers == .command, event.keyCode == 51, window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        deleteToBeginningOfLine(nil)
        return true
    }
}
