import AppKit
import CodingAgentKit
import TailscodeCore

/// The sheet under `?` and the line under `:`. The first shows every key there is, the other what this
/// chat can be told to do, and with a few letters typed each finds anything the app does by its name.
///
/// It stands over the window as a panel of its own, so whatever had the keyboard there has it again the
/// moment the panel goes, and it goes with anything done elsewhere.
@MainActor
final class KeySheetPanel: NSPanel {
    enum Kind {
        case keys(KeySheet)
        case commands(KeyCommandLine, [PillsRow.MenuRow])
    }

    private struct Choice {
        let line: KeySheetBody.Line
        let run: (@MainActor () -> Void)?
    }

    private let kind: Kind
    private let search = HeardSearchField()
    private let scroller = NSScrollView()
    private let body = KeySheetBody()
    private let capsSwitch = NSSwitch()
    private var scrollHeight: NSLayoutConstraint?
    private var grid = KeySheetGrid([], columns: 1)
    private var place: KeySheetGrid.Place?
    private var choices: [Choice] = []
    private var at = 0
    private var isGoing = false
    private weak var host: NSWindow?

    /// Does what a chosen row of the app's own says, once the panel is gone and the keyboard is back
    /// where it was.
    var perform: ((KeyAction) -> Void)?
    /// Opens the page where keys are changed.
    var changeKeys: (() -> Void)?

    init(_ kind: Kind) {
        self.kind = kind
        super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        title = isKeySheet ? Localized.text("Keyboard shortcuts") : Localized.text("Commands")
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .utilityWindow
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        appearance = MacTheme.Chrome.appearance
        build()
    }

    override var canBecomeKey: Bool { true }

    private var isKeySheet: Bool {
        if case .keys = kind { return true }
        return false
    }

    private static let edge: CGFloat = 14
    /// More answers than this and the words typed are still too few to choose by.
    private static let mostAnswers = 60

    private func build() {
        let ground = KeySheetGround()
        search.controlSize = .large
        search.font = MacTheme.Ramp.font(.panelLabel)
        search.placeholderString =
            isKeySheet
            ? Localized.text("Do anything by name, or look up a key")
            : Localized.text("Type a command, or anything the app does")
        search.onWords = { [weak self] in self?.find() }
        scroller.hasVerticalScroller = true
        scroller.autohidesScrollers = true
        scroller.drawsBackground = false
        scroller.documentView = body
        body.onPress = { [weak self] id in self?.press(id) }
        var parts: [NSView] = [search, scroller]
        if isKeySheet { parts += [Self.hairline(), makeFoot()] }
        for part in parts {
            part.translatesAutoresizingMaskIntoConstraints = false
            ground.addSubview(part)
        }
        let edge = Self.edge
        var rules = [
            search.topAnchor.constraint(equalTo: ground.topAnchor, constant: edge),
            search.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: edge),
            search.trailingAnchor.constraint(equalTo: ground.trailingAnchor, constant: -edge),
            scroller.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 10),
            scroller.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: edge),
            scroller.trailingAnchor.constraint(equalTo: ground.trailingAnchor, constant: -edge),
        ]
        if parts.count == 4 {
            rules += [
                parts[2].topAnchor.constraint(equalTo: scroller.bottomAnchor, constant: 8),
                parts[2].leadingAnchor.constraint(equalTo: ground.leadingAnchor),
                parts[2].trailingAnchor.constraint(equalTo: ground.trailingAnchor),
                parts[3].topAnchor.constraint(equalTo: parts[2].bottomAnchor, constant: 8),
                parts[3].leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: edge),
                parts[3].trailingAnchor.constraint(equalTo: ground.trailingAnchor, constant: -edge),
                parts[3].bottomAnchor.constraint(equalTo: ground.bottomAnchor, constant: -10),
            ]
        } else {
            rules.append(scroller.bottomAnchor.constraint(equalTo: ground.bottomAnchor, constant: -10))
        }
        let height = scroller.heightAnchor.constraint(equalToConstant: 0)
        scrollHeight = height
        NSLayoutConstraint.activate(rules + [height])
        contentView = ground
        initialFirstResponder = search
    }

    /// The two things a person does about keys once they have read them: have them shown on the
    /// controls, and change them.
    private func makeFoot() -> NSView {
        let words = Self.label(Localized.text("Arrows choose, Return does it, Esc closes"), .panelFootnote, dim: true)
        words.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        words.lineBreakMode = .byTruncatingTail
        let caps = Self.label(Localized.text("Show keys on controls"), .panelLabel, dim: false)
        capsSwitch.controlSize = .mini
        capsSwitch.state = KeyLayer.shared.showsCaps ? .on : .off
        capsSwitch.target = self
        capsSwitch.action = #selector(switchCaps)
        capsSwitch.setAccessibilityLabel(caps.stringValue)
        let change = NSButton(title: Localized.text("Change keys…"), target: self, action: #selector(openKeys))
        change.bezelStyle = .accessoryBarAction
        change.font = MacTheme.Ramp.font(.panelLabel)
        let foot = NSStackView(views: [words, RowKit.spacer(), caps, capsSwitch, change])
        foot.spacing = MacTheme.Spacing.s
        return foot
    }

    private static func label(_ words: String, _ role: TypeRole, dim: Bool) -> NSTextField {
        let label = NSTextField(labelWithString: words)
        label.font = MacTheme.Ramp.font(role)
        label.textColor = dim ? MacTheme.Color.secondaryLabel : MacTheme.Color.label
        return label
    }

    private static func hairline() -> NSView {
        let line = NSBox()
        line.boxType = .separator
        return line
    }

    /// Puts the panel over the window, or on what opened it, and gives it the keyboard.
    func show(over window: NSWindow, from anchor: NSView? = nil) {
        fit(over: window, from: anchor)
        host = window
        window.addChildWindow(self, ordered: .above)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(search)
    }

    /// Sizes the panel for the screen it is on. It keeps that size while it is up, whatever is typed, so
    /// nothing moves under a hand that is choosing.
    func fit(over window: NSWindow, from anchor: NSView? = nil) {
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        let scale = MacTheme.UIScale.factor
        let around = contentView?.fittingSize.height ?? 0
        var size: NSSize
        switch kind {
        case .keys(let sheet):
            let room = min(screen.width - 80, max(window.frame.width - 56, 900 * scale))
            size = NSSize(width: 0, height: around)
            var columns = max(1, min(4, Int(room / (400 * scale))))
            repeat {
                grid = KeySheetGrid(sheet.sections, columns: columns)
                size.width = min(room, CGFloat(grid.columns.count) * 430 * scale)
                size.height = around + laySheet(width: size.width - Self.edge * 2)
                columns -= 1
            } while body.isCramped && columns > 0
            size.height = min(size.height, screen.height - 80, max(window.frame.height - 56, 640 * scale))
        case .commands:
            size = NSSize(width: min(screen.width - 40, 560 * scale), height: min(screen.height - 80, 400 * scale))
        }
        scrollHeight?.constant = max(40, size.height - around)
        size = NSSize(width: size.width.rounded(), height: (around + (scrollHeight?.constant ?? 0)).rounded())
        setFrame(NSRect(origin: corner(for: size, in: screen, over: window, from: anchor), size: size), display: false)
        contentView?.layoutSubtreeIfNeeded()
        find()
    }

    /// In the middle of the window, or standing on what opened it, wholly on the screen either way.
    private func corner(for size: NSSize, in screen: NSRect, over window: NSWindow, from anchor: NSView?) -> NSPoint {
        var corner = NSPoint(x: window.frame.midX - size.width / 2, y: window.frame.midY - size.height / 2)
        if let anchor {
            let place = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            corner = NSPoint(x: place.minX, y: place.maxY + 8)
        }
        return NSPoint(
            x: max(screen.minX + 8, min(corner.x, screen.maxX - size.width - 8)).rounded(),
            y: max(screen.minY + 8, min(corner.y, screen.maxY - size.height - 8)).rounded())
    }

    /// Takes the panel away and gives the keyboard back to the window it stood over.
    override func close() {
        guard !isGoing else { return }
        isGoing = true
        let host = host
        let hadKeys = isKeyWindow
        host?.removeChildWindow(self)
        super.close()
        if hadKeys, let host, host.isVisible { host.makeKey() }
        KeyLayer.shared.refresh()
    }

    override func performClose(_ sender: Any?) { close() }

    override func cancelOperation(_ sender: Any?) { close() }

    /// Anything done elsewhere takes the panel away.
    override func resignKey() {
        super.resignKey()
        guard !isGoing, isVisible, attachedSheet == nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isKeyWindow else { return }
            self.close()
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true,
            let chord = MacKeys.chord(for: event), take(chord)
        {
            return
        }
        super.sendEvent(event)
    }

    /// A key while the panel is up: whether it was taken. The rest is typed into the search field.
    func take(_ chord: KeyChord) -> Bool {
        let letter = chord.control ? Keymap.scalar(chord.keyval) : nil
        switch chord.keyval {
        case Keymap.escape: close()
        case Keymap.question where isKeySheet && !chord.alt && (query.isEmpty || chord.control): close()
        case Keymap.enter, Keymap.keypadEnter: runChosen()
        case Keymap.down: step(.down)
        case Keymap.up: step(.up)
        case Keymap.left where isAtRest: step(.left)
        case Keymap.right where isAtRest: step(.right)
        case Keymap.pageDown: page(1)
        case Keymap.pageUp: page(-1)
        case _ where letter == "n" || letter == "j": step(.down)
        case _ where letter == "p" || letter == "k": step(.up)
        default: return false
        }
        return true
    }

    private var query: String { search.stringValue.trimmingCharacters(in: .whitespaces) }

    /// Whether the whole sheet is showing, in its columns.
    private var isAtRest: Bool { isKeySheet && query.isEmpty }

    /// Types into the field, as a hand would.
    func type(_ words: String) {
        search.stringValue = words
        find()
    }

    private func find() {
        at = 0
        place = nil
        switch kind {
        case .keys(let sheet):
            choices = query.isEmpty
                ? [] : sheet.found(query).prefix(Self.mostAnswers).map { choice(of: $0, most: 6, note: $0.group) }
        case .commands(let line, let own):
            let found = line.answers(to: search.stringValue)
            choices = (query.isEmpty ? found : Array(found.prefix(Self.mostAnswers))).map { answer in
                switch answer {
                case .action(let row): return choice(of: row, most: 1, note: nil)
                case .command(let index):
                    return Choice(
                        line: KeySheetBody.Line(
                            id: "own \(index)", title: own[index].title, note: own[index].subtitle, isNoteUnder: true,
                            legends: [], does: true), run: own[index].handler)
                }
            }
        }
        draw()
        scroller.contentView.scroll(to: .zero)
        scroller.reflectScrolledClipView(scroller.contentView)
    }

    private func choice(of row: KeySheet.Row, most: Int, note: String?) -> Choice {
        var run: (@MainActor () -> Void)?
        if let action = row.action { run = { [weak self] in self?.perform?(action) } }
        return Choice(
            line: KeySheetBody.Line(
                id: row.id, title: row.title, note: note, legends: row.legends, most: most, does: row.action != nil),
            run: run)
    }

    private func draw() {
        let width = scroller.contentView.bounds.width
        if isAtRest {
            laySheet(width: width)
        } else if choices.isEmpty {
            body.lay([[.words(Localized.text("Nothing goes by that name."))]], width: width, apart: 0)
        } else {
            body.lay([choices.map { .line($0.line) }], width: min(width, 760 * MacTheme.UIScale.factor), apart: 0)
        }
        light()
    }

    @discardableResult
    private func laySheet(width: CGFloat) -> CGFloat {
        let columns = grid.columns.map { sections in
            sections.flatMap { section -> [KeySheetBody.Block] in
                [.heading(section.title)]
                    + section.rows.map { .line(choice(of: $0, most: $0.action == nil ? 4 : 3, note: nil).line) }
            }
        }
        return body.lay(columns, width: width, apart: 22)
    }

    private func step(_ step: KeySheetGrid.Step) {
        if isAtRest {
            place = grid.step(step, from: place)
        } else {
            at = max(0, min(choices.count - 1, at + (step == .up ? -1 : 1)))
        }
        light()
        speak()
    }

    private func page(_ by: CGFloat) {
        let clip = scroller.contentView
        let most = max(0, body.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: 0, y: min(most, max(0, clip.bounds.minY + by * (clip.bounds.height - 40)))))
        scroller.reflectScrolledClipView(clip)
    }

    private var chosen: KeySheetBody.Line? {
        guard isAtRest else { return choices.indices.contains(at) ? choices[at].line : nil }
        return place.flatMap(grid.row(at:)).map { choice(of: $0, most: 1, note: nil).line }
    }

    /// Marks the chosen line and keeps it in sight.
    private func light() {
        body.chosen = chosen?.id
        if let id = body.chosen, let frame = body.frame(of: id) {
            body.scrollToVisible(frame.insetBy(dx: 0, dy: -28))
        }
    }

    /// Tells a screen reader what the arrows came to, because the keyboard stays in the field.
    private func speak() {
        guard NSWorkspace.shared.isVoiceOverEnabled, let chosen else { return }
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [
                .announcement: ([chosen.title] + chosen.legends.map(\.spoken)).joined(separator: ", "),
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
    }

    private func runChosen() {
        guard let chosen else { return }
        press(chosen.id)
    }

    private func press(_ id: String) {
        let run: (@MainActor () -> Void)?
        if isAtRest {
            let row = grid.columns.lazy.flatMap { $0 }.flatMap(\.rows).first { $0.id == id }
            run = row.flatMap { choice(of: $0, most: 1, note: nil).run }
        } else {
            run = choices.first { $0.line.id == id }?.run
        }
        guard let run else { return }
        close()
        guard id != "help.toggle" else { return }
        run()
    }

    @objc private func switchCaps() { KeyLayer.shared.showCaps(capsSwitch.state == .on) }

    @objc private func openKeys() {
        close()
        changeKeys?()
    }

    /// What the panel is showing, for a check.
    var reading: (rows: Int, chosen: String?, columns: Int) {
        (isAtRest ? grid.columns.flatMap { $0 }.flatMap(\.rows).count : choices.count, chosen?.id, isAtRest ? grid.columns.count : 1)
    }
}

/// The panel's own ground, which has the theme's colours and round corners.
@MainActor
private final class KeySheetGround: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        MacTheme.Color.windowGround.setFill()
        shape.fill()
        MacTheme.Color.separator.setStroke()
        shape.stroke()
    }
}
