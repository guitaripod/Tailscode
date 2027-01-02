import AppKit
import CodingAgentKit
import TailscodeCore

/// One conversation, in the grammar `docs/session-list.md` sets for all three desks: the agent's
/// face in a state column whose badge always means something, the title on a line of its own, a line of news only
/// when there is news, and who, where and with what last, which is the detailed look: the others
/// keep fewer of those lines or give them more room (``ChatRowShape``). Kept transparent: the system
/// sidebar glass is the only background this row ever has.
///
/// Every word is placed by frame from ``SidebarRowMetrics``, the arithmetic the table also asks
/// for the row's height (``height(for:dress:width:)``), so the row and its words can never
/// disagree about how tall it is, and a row the list redraws costs no constraint solving.
final class SidebarSessionCell: NSView {
    private let glyph = NSTextField(labelWithString: "")
    /// The agent's face, with the state's own symbol, breathing or knocking, in its badge, or the
    /// unread dot there, in the state column rather than trailing the title, so either is found by
    /// running an eye down one edge. The text glyph stays for the one thing that is not a state:
    /// the check of a marked row.
    private var face = AgentFaceView(size: .list)
    /// The look the face was made for, because a face keeps the size it is made at.
    private var faceLook = ChatRowPreset.standard
    private let title = NSTextField(labelWithString: "")
    /// The small marks after the title, set as one run of symbols so a row with none of them
    /// has nothing there to lay out.
    private let marks = NSTextField(labelWithString: "")
    private var markCount = 0
    /// Laid over the pull request's stamp at the end of the marks, so a click there opens the pull
    /// request rather than the chat.
    private let pullButton = StampButton()
    private var pullWidth: CGFloat = 0
    /// The marks at every length the title line can be said in, as the plan's ladder runs.
    private var markFits: [SessionRowPlan.Title: MarkFit] = [:]
    private let news = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    /// How long ago the conversation moved, in a column of its own down the trailing edge.
    private let age = NSTextField(labelWithString: "")
    /// The verbs a resting pointer is offered, standing where the age was: the one thing on the
    /// row nobody needs while deciding what to do with it. The last line gives way to them rather
    /// than running underneath, and the title and the news keep their width, so a row never
    /// changes height under the pointer that is resting on it.
    private let actions = NSStackView()
    private var quickState: SidebarQuickState?
    private var inked: (model: SessionRowModel, marked: Bool)?
    private var dressed: SidebarRowDress?
    private var said: ChatRowNews?
    private var peerLine: String?
    /// Every fact the row may say under the list's preset, and every shorter way of saying it.
    private var plan: SessionRowPlan?
    private var metaLadder: [SessionRowPlan.Meta] = []
    /// The last line at every length it can be said in, longest first, as the plan's ladder runs.
    /// The one that fits is drawn, so a narrow sidebar loses a whole fact — the effort, then the
    /// model, the agent and the machine — rather than the end of a word.
    private var detailFits: [NSAttributedString] = []
    /// What every word on the row measures, taken once when the row is dressed: AppKit lays a
    /// cell out again each time it prepares the row's view, and measuring a label is the costly
    /// part of placing it.
    private var measured = Measured()
    var onQuickAction: ((SidebarQuickAction, NSView) -> Void)?
    /// Which way each verb would go now, asked when a screen reader lists the row's actions.
    /// Read then and not kept, because the stores can change under a row nobody redraws.
    var verbState: (() -> SidebarQuickState)?
    /// What the row is called aloud, kept as facts and put into words only when asked.
    private var spokenFacts: SessionRowSpoken?
    /// Told the width this cell was laid out at, the one figure about a row the list cannot know
    /// before the table has placed one: how far the table's style sets its cells in.
    var onPlaced: ((CGFloat) -> Void)?
    private var placedWidth: CGFloat = 0

    /// Whether the table's selection is on this row: the conversation open in the window, or the
    /// one the keyboard is passing over. Either way it is the row being looked at, so its title is
    /// never the stepped-back ink of a row at rest.
    var isChosen = false {
        didSet {
            guard isChosen != oldValue, let inked else { return }
            title.textColor = Self.titleColor(inked.model, chosen: isChosen)
        }
    }

    override var isFlipped: Bool { true }

    private struct MarkFit {
        let text: NSAttributedString
        let count: Int
        let size: NSSize
    }

    private struct Measured {
        var title: CGFloat = 0
        var age: NSSize = .zero
        var ageBaseline: CGFloat = 0
        var glyph: CGFloat = 0
        /// Each saying of the last line: how wide its label draws it and where its baseline sits,
        /// which moves when the model chip's face is in the line.
        var details: [(width: CGFloat, baseline: CGFloat)] = []
        /// The least room the last line cuts a project into rather than leaving it out.
        var projectFloor: CGFloat = 0
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = MacTheme.Radius.control
        glyph.font = MacTheme.Ramp.font(.panelLabel)
        glyph.alignment = .center

        face.translatesAutoresizingMaskIntoConstraints = true

        title.font = MacTheme.Ramp.font(.rowTitle)
        title.lineBreakMode = .byTruncatingTail
        title.cell?.usesSingleLineMode = true
        title.cell?.truncatesLastVisibleLine = true

        news.isSelectable = false
        news.maximumNumberOfLines = 1
        news.cell?.truncatesLastVisibleLine = true

        detail.font = MacTheme.Ramp.font(.panelFootnote)
        detail.textColor = MacTheme.Color.secondaryLabel
        detail.lineBreakMode = .byTruncatingTail
        detail.maximumNumberOfLines = 1
        detail.cell?.usesSingleLineMode = true

        age.font = .monospacedDigitSystemFont(ofSize: MacTheme.Ramp.font(.panelFootnote).pointSize, weight: .regular)
        age.textColor = MacTheme.Color.secondaryLabel
        age.alignment = .right

        actions.orientation = .horizontal
        actions.spacing = 2
        actions.isHidden = true
        pullButton.isHidden = true
        pullButton.target = self
        pullButton.action = #selector(openPullRequest)
        for view in [glyph, face, title, marks, pullButton, news, detail, age, actions] as [NSView] {
            addSubview(view)
        }
    }

    @objc private func openPullRequest() {
        guard let link = plan?.pullRequest?.link else { return }
        NSWorkspace.shared.open(link)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The verbs come up with the pointer and go with it. `state` says which way each would go —
    /// pinned shows the way out of the pin — and nil puts the age back.
    func setHovered(_ state: SidebarQuickState?) {
        guard state != quickState else { return }
        quickState = state
        guard let state else {
            actions.isHidden = true
            age.isHidden = false
            needsLayout = true
            return
        }
        actions.setViews(
            Self.verbs(state).map { Self.quickButton($0.action, symbol: $0.symbol, tip: $0.name, cell: self) },
            in: .leading)
        age.isHidden = true
        actions.isHidden = false
        needsLayout = true
    }

    /// The row's verbs, each named for the way it would go: pinned offers the way out of the pin.
    static func verbs(_ state: SidebarQuickState) -> [(action: SidebarQuickAction, symbol: String, name: String)] {
        [
            (.pin, state.pinned ? "pin.slash" : "pin",
             state.pinned ? Localized.text("Unpin") : Localized.text("Pin")),
            (.save, state.saved ? "bookmark.fill" : "bookmark",
             state.saved ? Localized.text("Unsave") : Localized.text("Save")),
            (.archive, state.archived ? "tray.and.arrow.up" : "archivebox",
             state.archived ? Localized.text("Unarchive") : Localized.text("Archive")),
            (.more, "ellipsis", Localized.text("More")),
        ]
    }

    override func accessibilityLabel() -> String? {
        spokenFacts?.sentence() ?? super.accessibilityLabel()
    }

    /// The verbs the pointer is offered, offered to a screen reader whether or not the person
    /// shows them on hover.
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        let pull = plan?.pullRequest.map { face in
            NSAccessibilityCustomAction(name: face.openTitle) { [weak self] in
                self?.openPullRequest()
                return true
            }
        }
        guard let state = verbState?() else {
            return pull.map { [$0] } ?? super.accessibilityCustomActions()
        }
        let verbs = Self.verbs(state).map { verb in
            NSAccessibilityCustomAction(name: verb.name) { [weak self] in
                guard let self, let onQuickAction = self.onQuickAction else { return false }
                onQuickAction(verb.action, self)
                return true
            }
        }
        return (pull.map { [$0] } ?? []) + verbs
    }

    /// Whether the verbs are up, for a harness that proves they come and go with the pointer.
    var showsQuickActions: Bool { !actions.isHidden }

    private static func quickButton(
        _ action: SidebarQuickAction, symbol: String, tip: String, cell: SidebarSessionCell
    ) -> NSButton {
        let button = QuickButton { [weak cell] sender in cell?.onQuickAction?(action, sender) }
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?
            .withSymbolConfiguration(
                NSImage.SymbolConfiguration(
                    pointSize: (11 * MacTheme.UIScale.factor).rounded(), weight: .medium))
        button.toolTip = tip
        button.setAccessibilityLabel(tip)
        return button
    }

    /// A borderless glyph that does not take the keyboard from the list it sits in.
    private final class QuickButton: NSButton {
        private let handler: (NSView) -> Void

        init(handler: @escaping (NSView) -> Void) {
            self.handler = handler
            super.init(frame: .zero)
            isBordered = false
            imagePosition = .imageOnly
            refusesFirstResponder = true
            contentTintColor = MacTheme.Color.onGlassSecondary
            target = self
            action = #selector(fire)
            translatesAutoresizingMaskIntoConstraints = false
            let side = (18 * MacTheme.UIScale.factor).rounded()
            widthAnchor.constraint(equalToConstant: side).isActive = true
            heightAnchor.constraint(equalToConstant: side).isActive = true
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        @objc private func fire() { handler(self) }
    }

    /// A press with nothing of its own to draw, over a stamp the marks already show, that says it
    /// can be pressed with the hand the pointer becomes over a link.
    private final class StampButton: NSButton {
        init() {
            super.init(frame: .zero)
            isTransparent = true
            isBordered = false
            refusesFirstResponder = true
            setAccessibilityElement(false)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    /// The row as a picture of itself, where nothing in it is pressed.
    func standStill() { pullButton.isEnabled = false }

    /// The width of the column the state is read in: the agent's face, held to the type scale, so
    /// its badge is never a speck beside a title twice its size once the ramp is stepped up.
    static func stateColumn(_ preset: ChatRowPreset = .standard) -> CGFloat {
        faceSize(preset).whole
    }

    /// The face's size in one look, measured against the detailed row's own.
    static func faceSize(_ preset: ChatRowPreset) -> AgentFaceView.Size {
        preset.shape.face == 1 ? .list : .shown(24 * CGFloat(preset.shape.face))
    }

    /// Puts a face of this look's size in the state column.
    private func takeFace(_ preset: ChatRowPreset) {
        guard preset != faceLook else { return }
        faceLook = preset
        let made = AgentFaceView(size: Self.faceSize(preset))
        made.translatesAutoresizingMaskIntoConstraints = true
        replaceSubview(face, with: made)
        face = made
    }

    /// Lets a title wrap in a look that gives it lines to wrap on.
    private func takeTitleLines(_ lines: Int) {
        title.maximumNumberOfLines = lines
        title.cell?.usesSingleLineMode = lines == 1
        title.cell?.wraps = lines > 1
        title.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
    }

    /// What the row is drawing, for a harness that proves the grammar without a screen.
    struct Reading {
        let titleFont: NSFont
        let titleColor: NSColor
        let titleFrame: NSRect
        let showsDot: Bool
        let dotFrame: NSRect
        let actsState: Bool
        let marks: Int
        let news: NSAttributedString?
        let newsLines: Int
        let detail: NSAttributedString
        let detailFrame: NSRect
        let age: String
        let ageFrame: NSRect
    }

    var reading: Reading {
        Reading(
            titleFont: title.font ?? MacTheme.Ramp.font(.rowTitle),
            titleColor: title.textColor ?? MacTheme.Color.label,
            titleFrame: convert(title.bounds, from: title),
            showsDot: !face.isHidden && face.isUnread, dotFrame: face.frame,
            actsState: !face.isHidden && face.actsState,
            marks: markCount,
            news: news.isHidden ? nil : news.attributedStringValue,
            newsLines: news.maximumNumberOfLines, detail: detail.attributedStringValue,
            detailFrame: convert(detail.bounds, from: detail), age: age.stringValue,
            ageFrame: convert(age.bounds, from: age))
    }

    /// - Parameter marked: a marked row wears the accent wash and lends its state column to the
    ///   check, because the mark is the only thing about the row that a verb is about to act on;
    ///   what the row was doing is still said by its news line, so nothing a marked row says is
    ///   lost.
    /// - Parameter dress: what the list around the row decides for it: which facts the listing
    ///   already says, the heading it sits under, and its news.
    func configure(with model: SessionRowModel, marked: Bool, dress: SidebarRowDress = .plain) {
        let wasUnplaced = inked?.model.entry.session.id == model.entry.session.id && plan?.project == nil
        inked = (model, marked)
        dressed = dress
        layer?.backgroundColor =
            marked
            ? MacTheme.Color.accent.withAlphaComponent(0.16).cgColor : NSColor.clear.cgColor
        takeFace(dress.preset)
        let crest = AgentCrest.read(model.entry)
        let seed = model.entry.session.id
        switch model.columnMark {
        case .activity(let activity): face.show(crest, icon: activity.icon, seed: seed)
        case .unread: face.show(crest, icon: nil, unread: true, seed: seed)
        case .none: face.show(crest, icon: nil, settled: true, seed: seed)
        }
        face.isHidden = marked
        glyph.stringValue = marked ? "✓" : ""
        glyph.font = MacTheme.Ramp.font(.panelLabel)
        glyph.textColor = MacTheme.Color.accent

        takeTitleLines(dress.preset.shape.titleLines)
        title.font = SidebarRowMetrics.titleFont(model.emphasis, preset: dress.preset)
        title.stringValue = Self.titleWords(model, dress: dress)
        title.textColor = Self.titleColor(model, chosen: isChosen)

        let plan = SessionRowPlan.eligible(
            model, preset: dress.preset, vocabulary: dress.vocabulary, section: dress.section,
            news: dress.news, chip: ModelBadge.chip(for: model.entry))
        self.plan = plan
        if wasUnplaced, plan.project != nil { fadeDetailIn() }
        let titleMarks = plan.marks
        let master = plan.master ? MasterDesk.shared.row(for: model.entry) : nil
        measureMarks(plan.titleLadder, master: master, pullRequest: plan.pullRequest)
        marks.toolTip =
            ([master.map { Localized.text("A task of %@", $0.master.name) }].compactMap { $0 }
            + titleMarks.map { $0 == .pullRequest ? plan.pullRequest?.spoken ?? $0.spoken : $0.spoken })
            .joined(separator: ", ").nilIfBlank
        marks.setAccessibilityElement(false)

        said = plan.news
        if let said = plan.news {
            let lines = ChatRowInk.newsLines(said.voice, preset: dress.preset)
            news.font = MacTheme.Ramp.font(.panelDetail)
            news.maximumNumberOfLines = lines
            news.cell?.usesSingleLineMode = lines == 1
            news.cell?.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
            news.attributedStringValue = Self.newsText(said, lines: lines)
            news.toolTip = said.spoken
            news.isHidden = false
        } else if let line = Self.peerLine(dress) {
            news.font = MacTheme.Ramp.font(.panelFootnote)
            news.maximumNumberOfLines = 1
            news.cell?.usesSingleLineMode = true
            news.cell?.lineBreakMode = .byTruncatingTail
            news.attributedStringValue = NSAttributedString(
                string: line,
                attributes: [.font: MacTheme.Ramp.font(.panelFootnote), .foregroundColor: MacTheme.Color.secondaryLabel])
            news.toolTip = line
            news.isHidden = false
        } else {
            news.stringValue = ""
            news.toolTip = nil
            news.isHidden = true
        }
        peerLine = plan.news == nil ? Self.peerLine(dress) : nil

        detail.font = MacTheme.Ramp.font(.panelFootnote)
        let strength = ChatRowInk.chipOpacity(model.emphasis)
        let facts = ChatRowInk.factsOpacity(model.emphasis)
        metaLadder = plan.metaLadder
        if plan.preset.shape.place == .besideTitle, let beside = plan.beside, !metaLadder.contains(beside) {
            metaLadder.append(beside)
        }
        detailFits = metaLadder.map { Self.detailLine($0, mark: plan.projectMark, strength: strength, facts: facts) }
        detail.attributedStringValue = detailFits.first ?? NSAttributedString()
        age.stringValue = plan.figure
        age.toolTip = model.time.spoken
        let ageFace = NSFont.monospacedDigitSystemFont(
            ofSize: MacTheme.Ramp.font(.panelFootnote).pointSize, weight: .regular)
        age.font = ageFace
        age.textColor = MacTheme.Color.secondaryLabel(at: facts)
        measure(metaLadder, ageFace: ageFace)

        spokenFacts = SessionRowSpoken(row: model, plan: plan, master: master?.master.name)
        setAccessibilityValue(marked ? Localized.text("Marked") : "")
        needsLayout = true
    }

    /// Takes every width and baseline the row is placed by, so laying it out again reads numbers
    /// and measures nothing.
    private func measure(_ ladder: [SessionRowPlan.Meta], ageFace: NSFont) {
        let padding = SidebarRowMetrics.labelPadding()
        measured.title = SidebarRowMetrics.titleWidth(title.stringValue, font: title.font ?? MacTheme.Ramp.font(.rowTitle))
        measured.age = SidebarRowMetrics.ageSize(age.stringValue, face: ageFace)
        measured.ageBaseline = SidebarRowMetrics.baseline(age: ageFace)
        measured.glyph = SidebarRowMetrics.lineHeight(glyph.font ?? MacTheme.Ramp.font(.panelLabel))
        measured.details = zip(ladder, detailFits).map { meta, line in
            (ceil(line.size().width) + padding, SidebarRowMetrics.detailBaseline())
        }
        let floor = NSAttributedString(
            string: "Abc\u{2026}", attributes: [.font: MacTheme.Ramp.font(.panelFootnote)])
        measured.projectFloor = ceil(floor.size().width) + padding
    }

    /// Sets each length of the title's marks once and keeps how wide it draws, starting the row on
    /// the longest. The master's mark is worn only when this Mac knows the master.
    private func measureMarks(
        _ ladder: [SessionRowPlan.Title], master: MasterRow?, pullRequest: PullRequestFace?
    ) {
        markFits.removeAll(keepingCapacity: true)
        for line in ladder.reversed() {
            let worn = line.master ? master : nil
            let text = Self.markText(line.marks, master: worn, pullRequest: pullRequest)
            let count = line.marks.count + (worn == nil ? 0 : 1)
            marks.attributedStringValue = text
            markFits[line] = MarkFit(text: text, count: count, size: count > 0 ? Self.drawn(marks) : .zero)
        }
        let widest = ladder.first.flatMap { markFits[$0] }
        marks.attributedStringValue = widest?.text ?? NSAttributedString()
        markCount = widest?.count ?? 0
        pullWidth = pullRequest.map { Self.drawnWidth(Self.pullRequestStamp($0)) } ?? 0
        pullButton.toolTip = pullRequest.map { "\($0.spoken)\n\($0.openTitle)" }
    }

    /// How wide a run of marks draws, measured in a field of its own so the row's marks keep what
    /// they show.
    private static func drawnWidth(_ text: NSAttributedString) -> CGFloat {
        let field = NSTextField(labelWithAttributedString: text)
        return drawn(field).width
    }

    private static func titleWords(_ model: SessionRowModel, dress: SidebarRowDress) -> String {
        (dress.nested ? "↳ " : "") + model.title
    }

    /// A peer chat's line, in a look that has a line for it.
    private static func peerLine(_ dress: SidebarRowDress) -> String? {
        dress.preset.shape.place == .besideTitle ? nil : dress.peerLine
    }

    /// The lines of a row under its title, as they are counted for its height and placed down it.
    @MainActor
    private struct Lines {
        var news: CGFloat?
        var drawsMeta: Bool

        var height: CGFloat {
            (news.map { $0 + SidebarRowMetrics.gap } ?? 0)
                + (drawsMeta ? SidebarRowMetrics.detailHeight() + SidebarRowMetrics.gap : 0)
        }
    }

    private static func lines(
        news: ChatRowNews?, peerLine: String?, preset: ChatRowPreset, columnWidth: CGFloat
    ) -> Lines {
        let height =
            news.map { SidebarRowMetrics.newsHeight($0, preset: preset, width: columnWidth) }
            ?? peerLine.map { _ in SidebarRowMetrics.lineHeight(MacTheme.Ramp.font(.panelFootnote)) }
        return Lines(news: height, drawsMeta: preset.shape.drawsPlace(news: height != nil))
    }

    /// The least a row stands: its face and the room over and under it.
    private static func leastHeight(_ preset: ChatRowPreset) -> CGFloat {
        ceil(stateColumn(preset) + SidebarRowMetrics.inset(preset) * 2 - faceSize(preset).notch)
    }

    /// How tall a row saying this is at this width: the inset, the title's line or lines, the news
    /// when there is news, the last line where the look has one and the inset again. The table asks it
    /// of every row, so it reads only faces and widths it has already measured once.
    static func height(for model: SessionRowModel, dress: SidebarRowDress, width: CGFloat) -> CGFloat {
        let preset = dress.preset
        let column = SidebarRowMetrics.columnWidth(in: width, preset: preset)
        let font = SidebarRowMetrics.titleFont(model.emphasis, preset: preset)
        let count = preset.shape.titleLines
        let room = count > 1 ? column - worn(by: model, dress: dress) : column
        let title = SidebarRowMetrics.titleHeight(titleWords(model, dress: dress), font: font, lines: count, width: room)
        let under = lines(
            news: preset.keeps(dress.news), peerLine: peerLine(dress), preset: preset, columnWidth: column)
        return max(leastHeight(preset), SidebarRowMetrics.inset(preset) * 2 + title + under.height)
    }

    private struct WornKey: Hashable {
        let marks: [ChatRowInk.TitleMark]
        let pullRequest: PullRequestFace?
        let master: String?
        let scale: CGFloat
    }

    private static var wornWidths: [WornKey: CGFloat] = [:]

    /// The room a wrapping title leaves for the marks after it, which is what all of them take: a title
    /// with a second line to go to never pushes a mark off its first.
    private static func worn(by model: SessionRowModel, dress: SidebarRowDress) -> CGFloat {
        let marks = model.titleMarks(under: dress.section)
        let master =
            model.entry.session.expertID?.isEmpty == false ? MasterDesk.shared.row(for: model.entry) : nil
        guard !marks.isEmpty || master != nil else { return 0 }
        let pull = PullRequestFace(model.entry.session)
        let key = WornKey(marks: marks, pullRequest: pull, master: master?.master.name, scale: MacTheme.UIScale.factor)
        if let width = wornWidths[key] { return width }
        if wornWidths.count > 256 { wornWidths.removeAll(keepingCapacity: true) }
        let width = drawnWidth(markText(marks, master: master, pullRequest: pull)) + SidebarRowMetrics.marksGap
        wornWidths[key] = width
        return width
    }

    /// How tall this row needs to be at its present width, for a harness that proves the row and
    /// the table agree.
    var neededHeight: CGFloat {
        guard let inked, let dressed else { return 0 }
        return Self.height(for: inked.model, dress: dressed, width: bounds.width)
    }

    /// The lines drawn shorter than their words need or standing outside the row, for a harness
    /// that proves nothing on a row is cut: each named by what it is.
    var clippedWords: [String] {
        var cut: [String] = []
        for (name, field) in [("title", title), ("news", news), ("detail", detail), ("age", age)]
        where !field.isHidden {
            let needs = field === news
                ? SidebarRowMetrics.newsHeight(
                    said ?? ChatRowNews(lead: "", voice: .said), preset: plan?.preset ?? .standard,
                    width: field.frame.width)
                : field === title ? SidebarRowMetrics.lineHeight(title.font ?? MacTheme.Ramp.font(.rowTitle))
                    : Self.drawn(field).height
            if field.frame.height + 0.5 < needs { cut.append("\(name) short") }
            if field.frame.minY < -0.5 || field.frame.maxY > bounds.height + 0.5
                || field.frame.minX < -0.5 || field.frame.maxX > bounds.width + 0.5
            {
                cut.append("\(name) outside")
            }
        }
        if newsStandsByAnotherFace { cut.append("news set high or low") }
        let preset = plan?.preset ?? .standard
        let marksRoom = markCount > 0 ? Self.drawn(marks).width + SidebarRowMetrics.marksGap : 0
        let ageRoom = preset.shape.figureLeads ? age.frame.width + SidebarRowMetrics.ageGap : 0
        let titleRoom = SidebarRowMetrics.columnWidth(in: bounds.width, preset: preset) - marksRoom - ageRoom
        if title.frame.width + 0.5 < min(measured.title, titleRoom) {
            cut.append("title cut with room to spare")
        }
        return cut
    }

    /// A field of one line stands its words on the baseline of its own face, whatever face they are set
    /// in: a news line that was never told its face draws larger type cut at the top and smaller type low.
    private var newsStandsByAnotherFace: Bool {
        guard !news.isHidden, news.cell?.usesSingleLineMode == true, news.attributedStringValue.length > 0,
            let worn = news.attributedStringValue.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        else { return false }
        return news.font?.pointSize != worn.pointSize
    }

    /// What a one-line label needs to draw its words whole, as its own cell measures them: a
    /// label's intrinsic width leaves out the cell's padding, and a frame cut to it truncates.
    static func drawn(_ field: NSTextField) -> NSSize {
        guard let size = field.cell?.cellSize else { return field.intrinsicContentSize }
        return NSSize(width: ceil(size.width), height: ceil(size.height))
    }

    /// The stamp is the last of the marks, so its press stands over their trailing end, a few
    /// points wider and taller than the type so a pointer need not find the digits exactly.
    private func placePullButton(wearing: Bool) {
        pullButton.isHidden = !wearing || plan?.pullRequest == nil
        guard !pullButton.isHidden else { return }
        let width = min(pullWidth, marks.frame.width)
        pullButton.frame = NSRect(
            x: marks.frame.maxX - width - 2, y: marks.frame.minY - 3, width: width + 4,
            height: marks.frame.height + 6)
        window?.invalidateCursorRects(for: pullButton)
    }

    /// The table hands a recycled cell a new size without asking it to lay out again, and words
    /// placed by frame stay where the old size put them unless the cell asks.
    override func setFrameSize(_ newSize: NSSize) {
        let resized = newSize != frame.size
        super.setFrameSize(newSize)
        if resized { needsLayout = true }
    }

    override func layout() {
        super.layout()
        place()
        guard abs(bounds.width - placedWidth) > 0.25 else { return }
        placedWidth = bounds.width
        onPlaced?(bounds.width)
    }

    /// Sets every word down the row from the top, in the order and with the gaps
    /// ``height(for:dress:width:)`` counts, and the state column on the title's line.
    private func place() {
        let width = bounds.width
        guard width > 0, let plan else { return }
        let preset = plan.preset
        let leads = preset.shape.figureLeads
        let columnX = SidebarRowMetrics.columnX(preset)
        let columnWidth = SidebarRowMetrics.columnWidth(in: width, preset: preset)
        let under = Self.lines(news: said, peerLine: peerLine, preset: preset, columnWidth: columnWidth)

        let ageX = width - SidebarRowMetrics.trailing - measured.age.width
        let actionsSize = actions.isHidden ? .zero : actions.fittingSize
        let end = actions.isHidden ? ageX - SidebarRowMetrics.ageGap : width - 2 - actionsSize.width - 4
        let room = max(0, end - columnX)
        guard let fitted = fit(columnWidth: columnWidth, room: room) else { return }
        wearMarks(of: fitted.title)
        let marksSize = markFits[fitted.title]?.size ?? .zero
        let marksRoom = markCount > 0 ? marksSize.width + SidebarRowMetrics.marksGap : 0
        let titleFont = title.font ?? MacTheme.Ramp.font(.rowTitle)
        let titleRoom = max(0, (leads ? room : columnWidth) - marksRoom)
        let titleHeight = SidebarRowMetrics.titleHeight(
            title.stringValue, font: titleFont, lines: preset.shape.titleLines, width: titleRoom)
        let line = SidebarRowMetrics.lineHeight(titleFont)

        let inset = SidebarRowMetrics.inset(preset)
        let words = titleHeight + under.height
        var y = max(inset, ((bounds.height - words) / 2).rounded(.down))
        if words + inset * 2 >= Self.leastHeight(preset) { y = inset }
        title.frame = NSRect(x: columnX, y: y, width: min(measured.title, titleRoom), height: titleHeight)
        marks.frame = NSRect(
            x: title.frame.maxX + SidebarRowMetrics.marksGap, y: y + ((line - marksSize.height) / 2).rounded(),
            width: marksSize.width, height: marksSize.height)
        placePullButton(wearing: markCount > 0 && fitted.title.marks.contains(.pullRequest))
        placeState(preset, middle: y + line / 2, inset: inset, alone: under.height == 0)
        let titleBaseline = y + SidebarRowMetrics.baseline(title: titleFont)
        let titleMiddle = y + line / 2
        y += titleHeight + SidebarRowMetrics.gap

        if let newsHeight = under.news {
            news.frame = NSRect(x: columnX, y: y, width: columnWidth, height: newsHeight)
            y += newsHeight + SidebarRowMetrics.gap
        }

        let detailHeight = SidebarRowMetrics.detailHeight()
        let fit = drawDetail(fitted.meta)
        detail.isHidden = !fitted.drawsMeta && !fitted.projectBeside
        if fitted.projectBeside {
            let after = markCount > 0 ? marks.frame.maxX : title.frame.maxX
            detail.frame = NSRect(
                x: after + CGFloat(SessionRowPlan.besideGap), y: (titleBaseline - fit.baseline).rounded(),
                width: fit.width, height: detailHeight)
        } else {
            detail.frame = NSRect(
                x: columnX, y: y, width: min(fit.width, leads ? columnWidth : room), height: detailHeight)
        }
        let ageBaseline = leads ? titleBaseline : y + fit.baseline
        age.frame = NSRect(
            x: ageX, y: (ageBaseline - measured.ageBaseline).rounded(), width: measured.age.width,
            height: measured.age.height)
        let verbsMiddle = leads ? titleMiddle : y + detailHeight / 2
        actions.frame = NSRect(
            x: width - 2 - actionsSize.width, y: (verbsMiddle - actionsSize.height / 2).rounded(),
            width: actionsSize.width, height: actionsSize.height)
    }

    /// Draws the marks at the length the title's line was fitted to.
    private func wearMarks(of line: SessionRowPlan.Title) {
        if let fit = markFits[line], fit.count != markCount || marks.attributedStringValue != fit.text {
            marks.attributedStringValue = fit.text
            markCount = fit.count
        }
        marks.isHidden = markCount == 0
    }

    /// Stands the face, or a marked row's check, in the state column: by the title's line, and on the
    /// middle of it where that line is the whole row.
    private func placeState(_ preset: ChatRowPreset, middle: CGFloat, inset: CGFloat, alone: Bool) {
        let size = Self.faceSize(preset)
        glyph.frame = NSRect(
            x: SidebarRowMetrics.leading, y: (middle - measured.glyph / 2).rounded(), width: size.whole,
            height: measured.glyph)
        let top = alone ? middle - size.whole / 2 : inset - size.notch / 2
        face.frame = NSRect(x: SidebarRowMetrics.leading, y: max(0, top).rounded(), width: size.whole, height: size.whole)
    }

    /// The longest saying of each line that fits, asked of the plan with the widths this row
    /// measured when it was dressed: the title keeps its floor before its marks do, and the line the
    /// age stands on has the room up to the age or the verbs.
    private func fit(columnWidth: CGFloat, room: CGFloat) -> SessionRowPlan.Fitted? {
        guard let plan else { return nil }
        let ladder = metaLadder
        let widths = measured.details.map(\.width)
        let markFits = markFits
        let measure = SessionRowPlan.Measure(
            title: Double(measured.title),
            marks: { line in
                Double(markFits[line].map { $0.count > 0 ? $0.size.width + SidebarRowMetrics.marksGap : 0 } ?? 0)
            },
            meta: { meta in
                guard let index = ladder.firstIndex(of: meta), index < widths.count else { return .infinity }
                return Double(widths[index])
            },
            figure: Double(columnWidth - room), projectFloor: Double(measured.projectFloor))
        return plan.fitted(contentWidth: Double(columnWidth), largeType: false, measure: measure)
    }

    /// The project a chat turned out to be about fades in once, when its row first names one.
    private func fadeDetailIn() {
        guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.24
        detail.wantsLayer = true
        detail.layer?.add(fade, forKey: "project")
    }

    /// The help over the last line: the whole of it when a fact was given up, and where a project
    /// nobody chose came from. The project's icon is a picture in the line and no letter of the help.
    private func detailHelp(isCut: Bool) -> String? {
        let whole = isCut ? detailFits.first?.string : nil
        let words = whole?.replacing("\u{FFFC}\u{2009}\u{2009}", with: "")
        let lines = [words, plan?.project == nil ? nil : inked?.model.entry.session.projectOrigin].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Draws one saying of the last line, or nothing when there is no room for even the project,
    /// and tells the whole line in a tooltip whenever a fact was given up.
    @discardableResult
    private func drawDetail(_ meta: SessionRowPlan.Meta) -> (width: CGFloat, baseline: CGFloat) {
        guard let longest = detailFits.first, detailFits.count == measured.details.count,
            let index = metaLadder.firstIndex(of: meta), index < detailFits.count
        else {
            if detail.attributedStringValue.length > 0 { detail.attributedStringValue = NSAttributedString() }
            detail.toolTip = detailHelp(isCut: true)
            return (0, SidebarRowMetrics.detailBaseline())
        }
        let pick = detailFits[index]
        if detail.attributedStringValue != pick {
            detail.attributedStringValue = pick
        }
        detail.toolTip = detailHelp(isCut: pick != longest)
        return measured.details[index]
    }

    /// One saying of the last line: the project, the machine and the agent, then the model.
    static func detailLine(
        _ meta: SessionRowPlan.Meta, mark: ProjectMark? = nil, strength: Double, facts: Double = 1
    ) -> NSAttributedString {
        let whole = NSMutableAttributedString(attributedString: detailText(SessionRowFacets(project: meta.project, server: meta.server, agent: meta.agent, moved: meta.moved, figure: ""), strength: facts))
        let gap = NSAttributedString(string: "  ", attributes: [.font: MacTheme.Ramp.font(.panelFootnote)])
        let text = NSMutableAttributedString()
        if meta.project != nil, let mark = mark.flatMap({ ProjectMarkText.run($0, strength: strength) }) {
            whole.insert(mark, at: 0)
        }
        let chip = meta.chip.map { chipText($0, strength: strength, effort: meta.saysEffort) }
        for part in [whole, chip].compactMap({ $0 }) where part.length > 0 {
            if text.length > 0 { text.append(gap) }
            text.append(part)
        }
        text.addAttribute(.paragraphStyle, value: oneLine, range: NSRange(location: 0, length: text.length))
        return text
    }

    /// The title's ink on the three rungs: the chosen row and anything waiting, unread or busy at
    /// full strength, a settled row that has been read one step back.
    static func titleColor(_ model: SessionRowModel, chosen: Bool) -> NSColor {
        MacTheme.Color.label(at: chosen ? 1 : ChatRowInk.titleOpacity(model.emphasis))
    }

    /// The last line never wraps: what does not fit is cut at its end, the model first.
    private static let oneLine: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    /// The marks after a title as one run of symbols. Glyphs rather than words: the heading says
    /// PINNED once, and a row that wears it elsewhere has only to be recognised, not read.
    static func markText(
        _ marks: [ChatRowInk.TitleMark], master: MasterRow? = nil, pullRequest: PullRequestFace? = nil
    ) -> NSAttributedString {
        let text = NSMutableAttributedString()
        if let master {
            let side = (12 * MacTheme.UIScale.factor).rounded()
            let attachment = NSTextAttachment()
            attachment.image = MasterMarkView.image(master, side: side)
            attachment.bounds = NSRect(x: 0, y: -2, width: side, height: side)
            text.append(NSAttributedString(attachment: attachment))
        }
        let face = NSImage.SymbolConfiguration(
            pointSize: (9 * MacTheme.UIScale.factor).rounded(), weight: .semibold
        ).applying(.init(paletteColors: [MacTheme.Color.tertiaryLabel]))
        for mark in marks {
            if mark == .pullRequest, let pullRequest {
                if text.length > 0 { text.append(NSAttributedString(string: "\u{2009}")) }
                text.append(Self.pullRequestStamp(pullRequest))
                continue
            }
            guard
                let image = NSImage(systemSymbolName: mark.symbol, accessibilityDescription: mark.spoken)?
                    .withSymbolConfiguration(face)
            else { continue }
            let attachment = NSTextAttachment()
            attachment.image = image
            if text.length > 0 { text.append(NSAttributedString(string: "\u{2009}")) }
            text.append(NSAttributedString(attachment: attachment))
        }
        return text
    }

    /// The pull request's glyph and number in the ink of where it stands.
    static func pullRequestStamp(_ face: PullRequestFace) -> NSAttributedString {
        let size = (9 * MacTheme.UIScale.factor).rounded()
        let ink = face.tone.color
        let stamp = NSMutableAttributedString()
        let glyph = NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
            .applying(.init(paletteColors: [ink]))
        if let image = NSImage(systemSymbolName: face.tone.symbol, accessibilityDescription: face.spoken)?
            .withSymbolConfiguration(glyph)
        {
            let attachment = NSTextAttachment()
            attachment.image = image
            stamp.append(NSAttributedString(attachment: attachment))
        }
        stamp.append(
            NSAttributedString(
                string: "\u{2009}\(face.glyph)",
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: size + 1, weight: .bold), .foregroundColor: ink,
                ]))
        return stamp
    }

    /// One mark as a view of its own, for a row that is laid out as a stack.
    static func markView(_ mark: ChatRowInk.TitleMark) -> NSView {
        let view = NSImageView(
            image: NSImage(systemSymbolName: mark.symbol, accessibilityDescription: mark.spoken)
                ?? NSImage())
        view.symbolConfiguration = NSImage.SymbolConfiguration(
            pointSize: (9 * MacTheme.UIScale.factor).rounded(), weight: .semibold)
        view.contentTintColor = MacTheme.Color.tertiaryLabel
        view.toolTip = mark.spoken
        view.setAccessibilityLabel(mark.spoken)
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        view.setContentHuggingPriority(.required, for: .horizontal)
        return view
    }

    /// The news in the tone of what it is. A failure is said in the failure colour and a quoted
    /// answer in the reader's own ink a step under the title; the thing a waiting turn wants is
    /// set in the machine's face, because it is a command or a path.
    ///
    /// - Parameter lines: how many lines the news may take. One line is cut at its end; two wrap
    ///   by the word and the field cuts the last one, which a truncating paragraph cannot do.
    static func newsText(_ news: ChatRowNews, lines: Int = 1) -> NSAttributedString {
        let color: NSColor
        switch news.voice {
        case .asking: color = MacTheme.Color.label
        case .working: color = MacTheme.Color.accent
        case .failed: color = MacTheme.Color.danger
        case .said: color = MacTheme.Color.label.withAlphaComponent(ChatRowInk.quotedNews)
        case .away: color = MacTheme.Color.secondaryLabel
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
        let text = NSMutableAttributedString(
            string: news.lead,
            attributes: [
                .font: MacTheme.Ramp.font(.panelDetail), .foregroundColor: color,
                .paragraphStyle: style,
            ])
        if let object = news.object, !object.isEmpty {
            text.append(
                NSAttributedString(
                    string: " " + object,
                    attributes: [
                        .font: MacTheme.Ramp.font(.rowDetail),
                        .foregroundColor: MacTheme.Color.label, .paragraphStyle: style,
                    ]))
        }
        return text
    }

    /// The model wearing its family's hue and the effort wearing its heat, leading the detail
    /// line the same way the Linux chips do. Ultracode is not a heat, so its word is set letter
    /// by letter from the shared rainbow, each held to the canvas's own contrast floor.
    ///
    /// - Parameter strength: how much of its own colour the chip keeps. A read row's chip steps
    ///   back with the row, so the hues are still there to recognise and never the brightest
    ///   thing on a line nobody needs to look at.
    /// - Parameter effort: whether the effort is said after the model, which a line short of room
    ///   gives up first.
    static func chipText(
        _ chip: ModelChip, strength: Double = 1, effort saysEffort: Bool = true
    ) -> NSAttributedString {
        let font = MacTheme.Ramp.font(.panelFootnote)
        func inked(_ color: NSColor) -> NSColor {
            strength == 1 ? color : color.withAlphaComponent(color.alphaComponent * strength)
        }
        let text = NSMutableAttributedString(
            string: chip.name,
            attributes: [.font: font, .foregroundColor: inked(MacTheme.Color.modelIdentity(chip))])
        guard saysEffort, let effort = chip.effort else { return text }
        text.append(NSAttributedString(string: " ", attributes: [.font: font]))
        if chip.isUltracode {
            for (index, letter) in effort.enumerated() {
                text.append(
                    NSAttributedString(
                        string: String(letter),
                        attributes: [
                            .font: font,
                            .foregroundColor: inked(
                                MacTheme.Color.modelRainbowLetter(index, of: effort.count)),
                        ]))
            }
        } else {
            text.append(
                NSAttributedString(
                    string: effort,
                    attributes: [
                        .font: font,
                        .foregroundColor: inked(
                            MacTheme.Color.modelEffort(effort) ?? MacTheme.Color.secondaryLabel),
                    ]))
        }
        return text
    }

    /// Two weights on one line: the project a person recognises the chat by, then the machine it
    /// lives on a step quieter behind it. One colour for both is a line that has to be read word
    /// by word to find the only part that identifies anything.
    private static func detailText(_ facets: SessionRowFacets, strength: Double) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let font = MacTheme.Ramp.font(.panelFootnote)
        if let project = facets.project {
            text.append(
                NSAttributedString(
                    string: project,
                    attributes: [.font: font, .foregroundColor: MacTheme.Color.secondaryLabel(at: strength)]))
        }
        if let origin = facets.origin {
            text.append(
                NSAttributedString(
                    string: text.length == 0 ? origin : " · \(origin)",
                    attributes: [.font: font, .foregroundColor: MacTheme.Color.tertiaryLabel]))
        }
        if let moved = facets.moved {
            text.append(
                NSAttributedString(
                    string: text.length == 0 ? moved : " · \(moved)",
                    attributes: [.font: font, .foregroundColor: MacTheme.Color.tertiaryLabel]))
        }
        return text
    }
}

private extension String {
    var nilIfBlank: String? { isEmpty ? nil : self }
}

extension PullRequestFace.Tone {
    /// The ink a pull request's mark is drawn in: the palette's own warning, danger and accent.
    var color: NSColor {
        switch self {
        case .draft: return MacTheme.Color.tertiaryLabel
        case .open, .ready: return MacTheme.Color.success
        case .pending: return MacTheme.Color.warning
        case .blocked: return MacTheme.Color.danger
        }
    }
}
