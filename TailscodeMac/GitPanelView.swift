import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore

extension GitTone {
    var color: NSColor {
        switch self {
        case .added: return MacTheme.Color.success
        case .removed: return MacTheme.Color.danger
        case .changed: return MacTheme.Color.info
        case .untracked: return MacTheme.Color.secondaryLabel
        case .conflict: return MacTheme.Color.warning
        case .neutral: return MacTheme.Color.secondaryLabel
        }
    }
}

/// What the repository behind this conversation is doing, in a popover off the branch on the band
/// — the fact is where the question was asked, so the whole answer belongs there.
///
/// Read-only, like every git surface in this app: the state a change lands in is the thing a
/// transcript cannot tell you, while staging or committing from a remote client is a change nobody
/// reviewed on the machine that has to live with it. Clicking a path opens what actually changed
/// in it; clicking a commit opens what it did.
@MainActor
final class GitPanelViewController: NSViewController {
    private let state: GitState
    private let chatTitle: String
    private let patch: @Sendable (GitRow) async -> String?
    private let commit: @Sendable (GitCommitRow) async -> String?
    private var openDiff: ((String, String, @escaping @Sendable () async -> String?) -> Void)?
    private let here: GitStrata.Here?
    private let herePlace: String
    private let makers: (@Sendable () async -> [String: GitStrata.Maker])?
    private let openChat: ((GitStrata.Maker) -> Void)?
    /// Who made the commits as far as is known when the panel opens: the desk's held ledgers
    /// unless the opener knows better, as a fixture does.
    private let known: [String: GitStrata.Maker]?
    private let history = FillingStack()
    private var makersTask: Task<Void, Never>?
    /// What the panel says, for a check: every line it drew, top to bottom.
    private(set) var said: [String] = []

    /// - Parameters:
    ///   - here: the conversation the panel is opened from, so its own work reads as its own.
    ///   - makers: asks every server which conversation made which commit. The panel is drawn
    ///     with what is already held and its history is drawn again when the answer lands.
    ///   - openChat: opens the conversation a run of commits or a group of changes belongs to.
    init(
        state: GitState, title: String, here: GitStrata.Here? = nil, herePlace: String = "",
        known: [String: GitStrata.Maker]? = nil,
        makers: (@Sendable () async -> [String: GitStrata.Maker])? = nil,
        openChat: ((GitStrata.Maker) -> Void)? = nil,
        patch: @escaping @Sendable (GitRow) async -> String?,
        commit: @escaping @Sendable (GitCommitRow) async -> String?,
        openDiff: @escaping (String, String, @escaping @Sendable () async -> String?) -> Void
    ) {
        self.state = state
        self.chatTitle = title
        self.here = here
        self.herePlace = herePlace
        self.makers = makers
        self.known = known
        self.openChat = openChat
        self.patch = patch
        self.commit = commit
        self.openDiff = openDiff
        super.init(nibName: nil, bundle: nil)
    }

    deinit { makersTask?.cancel() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidAppear() {
        super.viewDidAppear()
        MidgarSignals.noteScreen("git", feature: true)
    }

    /// A popover takes its size from the content controller's fitting height, and a scroll view
    /// has no fitting height of its own — pinning it to the container's four edges asks for zero.
    /// So the column's height is tied to the scroll below the cap, which is what makes the panel
    /// as tall as what is in it and no taller than the cap allows.
    /// The tie is weaker than a label's hold on its own height: at the strength of that hold a
    /// column taller than the cap was squeezed into it, every row a few points short, where it
    /// should have scrolled.
    override func loadView() {
        let trace = Pace.traceStart()
        defer { Pace.traceEnd("git.build", trace) }
        let column = FillingStack()
        column.spacing = MacTheme.Spacing.m
        column.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.m, left: MacTheme.Spacing.m, bottom: MacTheme.Spacing.m,
            right: MacTheme.Spacing.m)

        let held = known ?? GitStrata.makers(in: ShippedDesk.shared.held)
        let strata = GitStrata(state: state, makers: held, here: here, herePlace: herePlace)
        column.addArrangedSubview(header())
        if strata.knowsOwners {
            column.addArrangedSubview(now(strata))
        } else {
            for section in state.sections { column.addArrangedSubview(files(section)) }
        }
        if let note {
            column.addArrangedSubview(
                RowKit.wrapping(
                    note, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel))
        }
        if !strata.isEmpty {
            history.addArrangedSubview(layers(strata))
            column.addArrangedSubview(history)
            loadMakers(unless: held)
        }

        let clip = RowKit.FlippedClip()
        clip.drawsBackground = false
        let scroll = NSScrollView()
        scroll.contentView = clip
        scroll.documentView = column
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(scroll)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            column.topAnchor.constraint(equalTo: clip.topAnchor),
            column.widthAnchor.constraint(equalTo: clip.widthAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            container.widthAnchor.constraint(equalToConstant: 460),
            scroll.heightAnchor.constraint(lessThanOrEqualToConstant: 580),
        ])
        let fit = scroll.heightAnchor.constraint(equalTo: column.heightAnchor)
        fit.priority = Self.asTallAsItsRows
        fit.isActive = true
        view = container
    }

    /// How hard the panel holds to the height of what is in it: harder than a window holds to the size
    /// it opened with, or the popover stays the nothing it started as, and softer than a row's words
    /// hold to their own height, or a long history squeezes its rows to fit.
    private static let asTallAsItsRows = NSLayoutConstraint.Priority(
        rawValue: NSLayoutConstraint.Priority.windowSizeStayPut.rawValue + 10)

    private var note: String? {
        if !state.isRepository {
            return Localized.text("This conversation is not working inside a git repository.")
        }
        if state.truncated, state.hiddenCount > 0 {
            return Localized.text("%d more changed paths are not listed.", state.hiddenCount)
        }
        if state.isClean {
            return Localized.text("Nothing has been touched since the last commit.")
        }
        return nil
    }

    /// The branch, what it owes the upstream, the working tree in one line — and above all of it,
    /// when the repository is mid-merge, the line that says every other number is a snapshot of a
    /// manoeuvre rather than of work.
    private func header() -> NSView {
        let name = RowKit.label(
            chatTitle, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        let branch = RowKit.label(
            state.title, font: MacTheme.Ramp.font(.metricLarge),
            color: MacTheme.Color.label)
        branch.lineBreakMode = .byTruncatingMiddle
        let sync = RowKit.label(
            state.sync, font: MacTheme.Ramp.font(.panelLabel), color: state.syncTone.color)
        let summary = RowKit.label(
            state.summary, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        summary.attributedStringValue = Self.tinted(
            state.summaryParts, font: MacTheme.Ramp.font(.panelFootnote))

        var views: [NSView] = [name, branch, sync, summary]
        if let alert = state.alert {
            let banner = RowKit.wrapping(
                alert, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.warning)
            let box = NSView()
            box.wantsLayer = true
            box.layer?.backgroundColor = MacTheme.Color.warning.withAlphaComponent(0.14).cgColor
            box.layer?.cornerRadius = MacTheme.Radius.control
            box.layer?.cornerCurve = .continuous
            box.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(banner)
            NSLayoutConstraint.activate([
                banner.topAnchor.constraint(equalTo: box.topAnchor, constant: MacTheme.Spacing.s),
                banner.bottomAnchor.constraint(
                    equalTo: box.bottomAnchor, constant: -MacTheme.Spacing.s),
                banner.leadingAnchor.constraint(
                    equalTo: box.leadingAnchor, constant: MacTheme.Spacing.s),
                banner.trailingAnchor.constraint(
                    equalTo: box.trailingAnchor, constant: -MacTheme.Spacing.s),
            ])
            views.append(box)
        }
        let provenance = GitStrata.provenance(state)
        if !provenance.isEmpty {
            let line = RowKit.label(
                provenance, font: MacTheme.Ramp.font(.panelFootnote),
                color: MacTheme.Color.secondaryLabel)
            line.lineBreakMode = .byTruncatingMiddle
            line.toolTip = state.facts.map { $0.label + "  " + $0.value }.joined(separator: "\n")
            views.append(line)
        }
        said = [state.title, state.sync, state.summary, provenance].filter { !$0.isEmpty }
        return card(views)
    }

    private func files(_ section: GitSection) -> NSView {
        var views: [NSView] = [
            heading(section.title, trailing: "\(section.rows.count)", tone: section.tone)
        ]
        for row in section.rows { views.append(fileLine(row)) }
        return card(views)
    }

    /// One changed path: what happened to it, its name and where it lives, and how much moved.
    private func fileLine(_ row: GitRow, saysStaged: Bool = false) -> NSView {
        do {
            let glyph = RowKit.label(
                row.kind.glyph, font: MacTheme.Ramp.font(.toolOutput), color: row.tone.color)
            glyph.setContentHuggingPriority(.required, for: .horizontal)
            let name = RowKit.label(
                row.name, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
            name.lineBreakMode = .byTruncatingMiddle
            var whereabouts = row.original.map { "← \($0)" } ?? row.folder
            if saysStaged, row.staged {
                whereabouts += (whereabouts.isEmpty ? "" : " · ") + Localized.text("staged")
            }
            let place = RowKit.label(
                whereabouts, font: MacTheme.Ramp.font(.panelFootnote),
                color: MacTheme.Color.secondaryLabel)
            place.lineBreakMode = .byTruncatingHead
            let counts = NSTextField(labelWithAttributedString: Self.counts(row))
            counts.translatesAutoresizingMaskIntoConstraints = false
            counts.setContentHuggingPriority(.required, for: .horizontal)
            let line = NSStackView(views: [glyph, name, place, NSView(), counts])
            line.orientation = .horizontal
            line.spacing = MacTheme.Spacing.s
            line.toolTip = row.spoken
            said.append(row.name)
            return ClickRow(line, label: row.spoken) { [weak self] in self?.open(row) }
        }
    }

    /// The working tree by whose it is: this conversation's changes, each other conversation's
    /// under its name (a press goes to it), and last what no conversation's edit explains.
    private func now(_ strata: GitStrata) -> NSView {
        var views: [NSView] = [heading(Localized.text("NOW"), trailing: nil, tone: .neutral)]
        for group in strata.now {
            let mark = RowKit.label("●", font: MacTheme.Ramp.font(.panelFootnote), color: group.tone.color)
            mark.setContentHuggingPriority(.required, for: .horizontal)
            let title = RowKit.label(
                group.title, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label)
            title.lineBreakMode = .byTruncatingTail
            let count = RowKit.label(
                group.count, font: MacTheme.Ramp.font(.panelFootnote),
                color: MacTheme.Color.secondaryLabel)
            count.setContentHuggingPriority(.required, for: .horizontal)
            let line = NSStackView(views: [mark, title, NSView(), count])
            line.orientation = .horizontal
            line.spacing = MacTheme.Spacing.s
            said.append(group.title)
            if let maker = group.opens, let openChat {
                line.toolTip = Localized.text("Open “%@”", maker.title)
                views.append(ClickRow(line, label: group.title) { openChat(maker) })
            } else {
                views.append(line)
            }
            for row in group.rows { views.append(fileLine(row, saysStaged: true)) }
        }
        return card(views)
    }

    /// The history as layers: a line where each one begins, and under it the conversations whose
    /// commits are in it. A conversation's name opens the conversation; a commit opens its change.
    private func layers(_ strata: GitStrata) -> NSView {
        var views: [NSView] = []
        for stratum in strata.strata {
            views.append(StratumLine(stratum))
            said.append(stratum.title)
            for run in stratum.runs { views.append(contentsOf: lines(for: run)) }
        }
        return card(views)
    }

    private func lines(for run: GitStrata.Run) -> [NSView] {
        let lone = run.maker == nil
        let head = PanelLineView(
            mark: .init(
                text: lone ? "○" : "◆", font: MacTheme.Ramp.font(.panelFootnote),
                color: { lone ? MacTheme.Color.tertiaryLabel : MacTheme.Color.mark }),
            words: .init(
                text: run.title, font: MacTheme.Ramp.font(lone ? .panelLabel : .cardTitle),
                color: { MacTheme.Color.label }),
            fact: .init(
                text: run.trailing, font: MacTheme.Ramp.font(.panelFootnote),
                color: { MacTheme.Color.secondaryLabel }))
        said.append(run.title)
        guard let maker = run.maker else {
            guard let only = run.commits.first else { return [head] }
            head.toolTip = Self.tip(only)
            return [ClickRow(head, label: run.spoken) { [weak self] in self?.open(only) }]
        }
        var views: [NSView] = []
        if !run.isHere, let openChat {
            head.toolTip = Localized.text("Open “%@”", maker.title)
            views.append(ClickRow(head, label: run.spoken) { openChat(maker) })
        } else {
            views.append(head)
        }
        var hidden: [NSView] = []
        for (index, entry) in run.commits.enumerated() {
            let line = commitLine(entry)
            if index >= run.atRest.count {
                line.isHidden = true
                hidden.append(line)
            }
            views.append(line)
        }
        if let more = run.more {
            let line = PanelLineView(
                words: .init(
                    text: more, font: MacTheme.Ramp.font(.panelFootnote),
                    color: { MacTheme.Color.tertiaryLabel }),
                indent: Self.indent)
            let own = WeakRow()
            let reveal = ClickRow(line, label: more) {
                for view in hidden { view.isHidden = false }
                own.row?.isHidden = true
            }
            own.row = reveal
            views.append(reveal)
        }
        return views
    }

    /// One commit under its conversation: what it changed and how long ago. The hash is in the
    /// hover, for the day someone needs it.
    private func commitLine(_ entry: GitCommitRow) -> NSView {
        let line = PanelLineView(
            words: .init(
                text: GitStrata.line(entry), font: MacTheme.Ramp.font(.panelLabel),
                color: { MacTheme.Color.secondaryLabel }),
            fact: .init(
                text: entry.age, font: MacTheme.Ramp.font(.panelFootnote),
                color: { MacTheme.Color.tertiaryLabel }),
            indent: Self.indent)
        line.toolTip = Self.tip(entry)
        said.append(GitStrata.line(entry))
        return ClickRow(line, label: GitStrata.line(entry) + ", " + entry.age) { [weak self] in
            self?.open(entry)
        }
    }

    private static let indent: CGFloat = 18

    private static func tip(_ entry: GitCommitRow) -> String {
        var parts = [entry.short, entry.author, entry.age]
        if !entry.refs.isEmpty { parts.append(entry.refs.joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    /// Asks who made the commits and draws the history again when the answer differs from what
    /// was held when the panel opened.
    private func loadMakers(unless held: [String: GitStrata.Maker]) {
        guard let makers else { return }
        makersTask = Task { [weak self] in
            let found = await makers()
            guard !Task.isCancelled, let self, found != held else { return }
            for view in self.history.arrangedSubviews {
                self.history.removeArrangedSubview(view)
                view.removeFromSuperview()
            }
            self.history.addArrangedSubview(
                self.layers(
                    GitStrata(
                        state: self.state, makers: found, here: self.here, herePlace: self.herePlace)))
        }
    }

    private func open(_ row: GitRow) {
        let patch = patch
        openDiff?(row.name, row.path, { await patch(row) })
    }

    private func open(_ entry: GitCommitRow) {
        let commit = commit
        openDiff?(
            entry.subject, "\(entry.short) · \(entry.author) · \(entry.age)",
            { await commit(entry) })
    }

    /// Two numbers that mean opposite things, so they are never one colour — and nothing at all
    /// for a file with no lines to count, because a `+0` is a number a reader has to dismiss.
    private static func counts(_ row: GitRow) -> NSAttributedString {
        guard row.hasCounts else {
            return NSAttributedString(
                string: row.detail,
                attributes: [
                    .foregroundColor: MacTheme.Color.secondaryLabel,
                    .font: MacTheme.Ramp.font(.panelFootnote),
                ])
        }
        let text = NSMutableAttributedString()
        let font = MacTheme.Ramp.font(.rowStamp)
        if row.insertions > 0 {
            text.append(
                NSAttributedString(
                    string: "+\(GitState.number(row.insertions))",
                    attributes: [.foregroundColor: MacTheme.Color.success, .font: font]))
        }
        if row.deletions > 0 {
            if text.length > 0 { text.append(NSAttributedString(string: " ")) }
            text.append(
                NSAttributedString(
                    string: "−\(GitState.number(row.deletions))",
                    attributes: [.foregroundColor: MacTheme.Color.danger, .font: font]))
        }
        return text
    }

    /// A line whose clauses mean different things, each drawn in the colour of what it counts.
    static func tinted(_ parts: [GitBadgePart], font: NSFont) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for part in parts {
            if text.length > 0 {
                text.append(
                    NSAttributedString(
                        string: " · ",
                        attributes: [.font: font, .foregroundColor: MacTheme.Color.secondaryLabel]))
            }
            text.append(
                NSAttributedString(
                    string: part.text,
                    attributes: [
                        .font: font,
                        .foregroundColor: part.tone == .neutral
                            ? MacTheme.Color.secondaryLabel : part.tone.color,
                    ]))
        }
        return text
    }

    private func heading(_ text: String, trailing: String?, tone: GitTone) -> NSView {
        let title = RowKit.label(
            text, font: MacTheme.Ramp.font(.cardTitle),
            color: tone == .neutral ? MacTheme.Color.label : tone.color)
        var views: [NSView] = [title, NSView()]
        if let trailing {
            views.append(
                RowKit.label(
                    trailing, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel))
        }
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        return row
    }

    /// Every child spans the card, not only the rows: a tinted banner or a summary line sized to
    /// its own text is a stub floating inside a full-width box, and the reader reads the ragged
    /// right edge as a mistake rather than as a short sentence.
    private func card(_ views: [NSView]) -> NSView {
        let stack = FillingStack(views: views)
        stack.spacing = MacTheme.Spacing.xs
        stack.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.s, left: MacTheme.Spacing.s, bottom: MacTheme.Spacing.s,
            right: MacTheme.Spacing.s)
        stack.wantsLayer = true
        stack.layer?.backgroundColor = MacTheme.Color.canvasRaised.cgColor
        stack.layer?.cornerRadius = MacTheme.Radius.card
        stack.layer?.cornerCurve = .continuous
        return stack
    }
}

/// A row that answers a click without becoming a button: a push button would draw a bezel over the
/// card and take the row's own layout, and every row here is a path, not a control.
///
/// - Parameter label: the sentence Core already wrote for this row. Declining to be a control is a
///   drawing decision, not a reason for a screen reader to meet a nameless view that does nothing —
///   so the row wears the button's identity even though it wears none of its chrome.
@MainActor
final class ClickRow: NSView {
    private let action: () -> Void

    init(_ content: NSView, label: String, action: @escaping () -> Void) {
        self.action = action
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        wantsLayer = true
        layer?.cornerRadius = MacTheme.Radius.control
        layer?.cornerCurve = .continuous
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
        ])
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = MacTheme.Color.separator.withAlphaComponent(0.35).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = nil
    }

    /// With Full Keyboard Access on, every file and commit is a stop in the Tab loop and Space or
    /// Return opens its diff — the only road to a diff was the mouse or VoiceOver.
    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(
            roundedRect: bounds, xRadius: MacTheme.Radius.control, yRadius: MacTheme.Radius.control
        ).fill()
    }

    override func keyDown(with event: NSEvent) {
        guard [49, 36, 76].contains(event.keyCode) else { return super.keyDown(with: event) }
        action()
    }

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        action()
    }

    override func accessibilityPerformPress() -> Bool {
        action()
        return true
    }
}

/// One file's change, or one commit's, in a window of its own: a diff is read rather than glanced
/// at, and a popover that closes on the next click is the wrong container for it.
@MainActor
final class GitDiffWindowController: NSWindowController {
    private let load: @Sendable () async -> String?
    /// Told when the window closes, so whoever keeps it alive lets it go: a diff read once used to
    /// stay in memory, patch and all, until the app quit.
    var onClose: (() -> Void)?
    /// The patch, set without wrapping, because a diff line folded at the window's edge stops
    /// being a diff line. Reaching the rest of a long one is `maxSize` as much as
    /// `isHorizontallyResizable`: the flag alone lets the view grow only up to a bound AppKit
    /// takes from the clip, which is exactly the width the line already overflowed.
    private let text = PlainCopyTextView()

    init(title: String, subtitle: String, load: @escaping @Sendable () async -> String?) {
        self.load = load
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 560),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered,
            defer: false)
        window.title = title
        window.subtitle = subtitle
        window.isReleasedWhenClosed = false
        MacTheme.Chrome.adopt(window)
        super.init(window: window)

        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = true
        text.backgroundColor = MacTheme.Color.codeBackground
        text.textContainerInset = NSSize(width: 10, height: 10)
        text.isHorizontallyResizable = true
        text.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = false
        text.textContainer?.containerSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        let scroll = NSScrollView()
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = false
        window.contentView = scroll
        window.center()
        NotificationCenter.default.addObserver(
            self, selector: #selector(closing), name: NSWindow.willCloseNotification, object: window)
    }

    @objc private func closing() {
        onClose?()
        onClose = nil
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func present() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        text.textStorage?.setAttributedString(
            NSAttributedString(
                string: Localized.text("Loading…"),
                attributes: [
                    .foregroundColor: MacTheme.Color.secondaryLabel,
                    .font: MacTheme.Ramp.font(.panelLabel),
                ]))
        Task { [weak self] in
            guard let self else { return }
            let patch = await self.load()
            guard let patch else {
                self.text.textStorage?.setAttributedString(
                    NSAttributedString(
                        string: Localized.text("This server could not produce a diff for that."),
                        attributes: [
                            .foregroundColor: MacTheme.Color.secondaryLabel,
                            .font: MacTheme.Ramp.font(.panelLabel),
                        ]))
                return
            }
            self.text.textStorage?.setAttributedString(Self.render(patch))
        }
    }

    /// The gutter is part of the line rather than a column beside it: a text view that scrolls
    /// horizontally would slide the code out from under a separate column and leave the numbers
    /// pointing at nothing.
    static func render(_ patch: String) -> NSAttributedString {
        let mono = MacTheme.Ramp.font(.toolOutput)
        let lines = GitPatchReader.lines(patch)
        guard !lines.isEmpty else {
            return NSAttributedString(
                string: Localized.text("No textual change to show."),
                attributes: [.foregroundColor: MacTheme.Color.secondaryLabel, .font: mono])
        }
        let result = NSMutableAttributedString()
        for line in lines {
            let gutter = line.kind == .deletion ? line.oldLine : line.newLine
            let number = gutter.map { String(format: "%5d ", $0) } ?? "      "
            result.append(
                NSAttributedString(
                    string: number,
                    attributes: [.foregroundColor: MacTheme.Color.tertiaryLabel, .font: mono]))
            let sign: String
            let colour: NSColor
            switch line.kind {
            case .addition:
                sign = "+ "
                colour = MacTheme.Color.success
            case .deletion:
                sign = "− "
                colour = MacTheme.Color.danger
            case .hunk:
                sign = ""
                colour = MacTheme.Color.info
            case .meta:
                sign = ""
                colour = MacTheme.Color.tertiaryLabel
            case .context:
                sign = "  "
                colour = MacTheme.Color.secondaryLabel
            }
            result.append(
                NSAttributedString(
                    string: sign + line.text + "\n",
                    attributes: [.foregroundColor: colour, .font: mono]))
        }
        return result
    }
}

/// A row a closure made before the row existed can still reach, without keeping it alive.
@MainActor
private final class WeakRow {
    weak var row: NSView?
}

/// The line a layer begins at: a short rule, the layer's name in its own ink, and the rule carried
/// to the edge.
final class StratumLine: NSView {
    init(_ stratum: GitStrata.Stratum) {
        super.init(frame: .zero)
        let ink = stratum.tone.color
        let name = RowKit.label(
            stratum.title.uppercased(), font: MacTheme.Ramp.font(.sectionLabel), color: ink)
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentHuggingPriority(.required, for: .horizontal)
        let lead = Self.rule(ink)
        let rest = Self.rule(ink)
        lead.widthAnchor.constraint(equalToConstant: 12).isActive = true
        rest.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [lead, name, rest])
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor, constant: MacTheme.Spacing.s),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(stratum.title)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func rule(_ ink: NSColor) -> NSView {
        let rule = NSView()
        rule.wantsLayer = true
        rule.layer?.backgroundColor = ink.withAlphaComponent(0.35).cgColor
        rule.translatesAutoresizingMaskIntoConstraints = false
        rule.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return rule
    }
}

/// One line of the history drawn as text instead of built from labels: a mark, the words cut at
/// the end when they run long, and a fact at the trailing edge, on one baseline. A run of thirty
/// commits as stacks of labels was several hundred constraints, most of what opening the panel
/// cost; as drawn lines it is one view and one height each.
final class PanelLineView: NSView {
    struct Part {
        let text: String
        let font: NSFont
        /// Read when the line is drawn, so the ink follows the appearance in force then.
        let color: () -> NSColor
    }

    private let mark: Part?
    private let words: Part
    private let fact: Part?
    private let indent: CGFloat
    private static let gap: CGFloat = 8
    private static let rise: CGFloat = 2

    override var isFlipped: Bool { true }

    init(mark: Part? = nil, words: Part, fact: Part? = nil, indent: CGFloat = 0) {
        self.mark = mark
        self.words = words
        self.fact = fact
        self.indent = indent
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .vertical)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var parts: [Part] { [mark, words, fact].compactMap { $0 } }

    private var ascent: CGFloat { parts.map { $0.font.ascender }.max() ?? 0 }
    private var descent: CGFloat { parts.map { -$0.font.descender }.max() ?? 0 }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: ceil(ascent + descent) + Self.rise * 2)
    }

    override func draw(_ dirtyRect: NSRect) {
        let baseline = Self.rise + ascent
        var x = indent
        if let mark {
            let drawn = string(mark)
            drawn.draw(at: NSPoint(x: x, y: baseline - mark.font.ascender))
            x += ceil(drawn.size().width) + Self.gap
        }
        var limit = bounds.width
        if let fact {
            let drawn = string(fact)
            let width = ceil(drawn.size().width)
            drawn.draw(at: NSPoint(x: bounds.width - width, y: baseline - fact.font.ascender))
            limit = bounds.width - width - Self.gap
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let text = NSAttributedString(
            string: words.text,
            attributes: [.font: words.font, .foregroundColor: words.color(), .paragraphStyle: style])
        let height = ceil(words.font.ascender - words.font.descender)
        text.draw(
            with: NSRect(x: x, y: baseline - words.font.ascender, width: max(0, limit - x), height: height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func string(_ part: Part) -> NSAttributedString {
        NSAttributedString(
            string: part.text, attributes: [.font: part.font, .foregroundColor: part.color()])
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
