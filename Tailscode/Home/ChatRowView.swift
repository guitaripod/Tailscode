import CodingAgentKit
import TailscodeCore
import UIKit

/// Everything one chat row says, decided once from Core's reading of the conversation.
///
/// Home's bands, the chat list beside a conversation and a bookmark all draw the same row, because
/// a chat is one thing whatever place it is shown in: its state is the glyph, what happened is the
/// news line, and who and where is always the last line. Nothing here is a second opinion about
/// the conversation — it is `SessionRowModel`, `ChatRowNews` and `SessionRowPlan` spelled for
/// UIKit. The plan holds every fact the list's preset lets the row say; which of them fit is
/// decided by the view, on each layout pass, because a width is not a fact about a chat.
struct ChatRowFacts: Equatable {
    var icon: ActivityIcon
    /// Whose chat it is: the agent's face the row wears in its state column.
    var crest: AgentCrest
    var title: String
    var unread: Bool
    /// What the tile draws: the state, the unread dot on a row at rest, or nothing.
    var mark: ChatRowInk.ColumnMark
    var emphasis: ChatRowInk.Emphasis
    var plan: SessionRowPlan
    /// The master a task row is run by, when this device knows it: the mark is drawn only then.
    var master: MasterRow?
    /// Whom a peer chat works for, on a list that lacks its lead: "for Mushroom game on macbook".
    var peerLine: String?
    private var said: SessionRowSpoken

    var news: ChatRowNews? { plan.news }
    var figure: String { plan.figure }
    /// The column's figure as it reads among other words, where a bare length would not say of what.
    var inlineFigure: String { saysWorked ? Localized.text("worked %@", plan.figure) : plan.figure }
    /// Whether the figure is the time worked, and not when the chat last moved.
    private let saysWorked: Bool

    /// What a screen reader is told, put together only when one asks: the relative date in it is
    /// an ICU call, and a row's facts are built for every card on every rebuild.
    var spoken: String {
        said.sentence()
    }

    /// - Parameter section: the heading the row sits under, whose mark it need not wear again.
    /// - Parameter preset: how much the row says; the list's own setting unless a preview forces one.
    @MainActor
    init(
        row: SessionRowModel, vocabulary: ChatListVocabulary, ask: ApprovalAsk? = nil,
        missed: MissedActivity.Reason? = nil, section: SessionSection? = nil,
        preset: ChatRowPreset = ChatListSettingsStore.current.preset
    ) {
        self.init(
            row: row, vocabulary: vocabulary, ask: ask, missed: missed, section: section, preset: preset,
            masters: MasterDesk.shared.board)
    }

    /// The same on any thread, from the masters as they were read: Home words its cards away from
    /// the main thread (``HomeBoardWalk``).
    init(
        row: SessionRowModel, vocabulary: ChatListVocabulary, ask: ApprovalAsk?,
        missed: MissedActivity.Reason?, section: SessionSection?, preset: ChatRowPreset, masters: MasterBoard
    ) {
        let news = ChatRowNews.reading(for: row, ask: ask, missed: missed)
        let plan = SessionRowPlan.eligible(
            row, preset: preset, vocabulary: vocabulary, section: section, news: news,
            chip: ModelBadge.chip(for: row.entry))
        let master =
            plan.master ? masters.master(for: row.entry.session, profileID: row.entry.profileID) : nil
        self.icon = row.state.icon
        self.crest = AgentCrest.read(row.entry)
        self.title = SessionListViewController.displayTitle(row.title)
        self.unread = row.unread
        self.mark = row.columnMark
        self.emphasis = row.emphasis
        self.plan = plan
        self.saysWorked = row.time.worked == plan.figure
        self.master = master
        self.said = SessionRowSpoken(row: row, plan: plan, master: master?.master.name, title: title)
    }

    /// A bookmark kept on this device. It sits under its own heading, so it wears no saved mark,
    /// and says no news: it was not read from a listing, and an unread one is the dot and the
    /// weight, never a word standing in for what the agent said.
    init(saved chat: SavedChat, unread: Bool) {
        self.icon = .idle
        self.crest = AgentCrest.read(chat)
        self.title = chat.displayTitle
        self.unread = unread
        self.mark = unread ? .unread : .none
        self.emphasis = unread ? .strong : .receded
        self.plan = SessionRowPlan(
            preset: ChatListSettingsStore.current.preset, marks: [], master: false, news: nil,
            project: chat.projectName, server: chat.profileName, agent: nil, chip: nil,
            figure: SessionRowTime(movedAt: chat.updatedAt).figure)
        self.saysWorked = false
        self.master = nil
        self.said = SessionRowSpoken(
            title: chat.displayTitle, unread: unread, marks: [.saved], project: chat.projectName,
            server: chat.profileName, updatedAt: chat.updatedAt)
    }

    /// Everything the row draws, folded to one value. The enums are folded by their cases rather
    /// than by `String(describing:)`, which reads them by reflection: four of those were most of
    /// what a one-second tick cost a working card.
    var signature: Int {
        var hasher = Hasher()
        hasher.combine(icon.symbol)
        hasher.combine(icon.tone.rawValue)
        hasher.combine(crest)
        hasher.combine(title)
        hasher.combine(unread)
        hasher.combine(Self.code(mark))
        hasher.combine(emphasis)
        hasher.combine(plan)
        hasher.combine(master)
        hasher.combine(peerLine)
        return hasher.finalize()
    }

    /// The row as far as its height goes. On one line a title, a meta line and a time take the
    /// same room whatever they say (only whether they say anything), so a clock that only moved
    /// the time leaves a card the height it was measured at; at the accessibility sizes every line
    /// wraps, so every word counts, and so do the marks that share the title's line.
    func layoutKey(large: Bool) -> LayoutKey {
        func room(_ words: String) -> String { large || words.isEmpty ? words : " " }
        return LayoutKey(
            large: large, title: room(title), emphasis: emphasis, news: news, preset: plan.preset,
            words: large ? [plan.project, plan.server, plan.agent, plan.moved, plan.figure].map { $0 ?? "" } : [],
            marks: large ? plan.marks : [], master: large && master != nil, peerLine: news == nil && peerLine != nil)
    }

    struct LayoutKey: Hashable {
        let large: Bool
        let title: String
        let emphasis: ChatRowInk.Emphasis
        let news: ChatRowNews?
        let preset: ChatRowPreset
        let words: [String]
        let marks: [ChatRowInk.TitleMark]
        let master: Bool
        let peerLine: Bool
    }

    private static func code(_ mark: ChatRowInk.ColumnMark) -> Int {
        switch mark {
        case .activity: return 0
        case .unread: return 1
        case .none: return 2
        }
    }

    /// The dim register at the share a read row's facts keep, asked again on each side of the
    /// appearance because the system's own dim ink is translucent already.
    private static let readFacts = UIColor { traits in
        let ink = Theme.Color.secondaryLabel.resolvedColor(with: traits)
        return ink.withAlphaComponent(ink.cgColor.alpha * ChatRowInk.recededFacts)
    }

    /// The last line's words at one length of the ladder: the project a step up from the machine
    /// and the agent, and the model after them in its own tint.
    ///
    /// - Parameter mark: the icon or the sign drawn before the project's name.
    /// - Parameter figure: the time worked said among the words, at the sizes where it gives up its
    ///   column.
    @MainActor static func metaText(
        _ meta: SessionRowPlan.Meta, mark: ProjectMark? = nil, figure: String? = nil, chipTrails: Bool = true,
        strength: Double = 1, facts: Double = 1
    ) -> NSAttributedString {
        var pieces: [(text: String, color: UIColor)] = []
        if let project = meta.project { pieces.append((project, facts == 1 ? Theme.Color.secondaryLabel : Self.readFacts)) }
        if let origin = meta.origin { pieces.append((origin, Theme.Color.tertiaryLabel)) }
        if let figure { pieces.append((figure, Theme.Color.tertiaryLabel)) }
        if let moved = meta.moved { pieces.append((moved, Theme.Color.tertiaryLabel)) }
        let chip = meta.chip.map { chip in
            meta.saysEffort ? chip : ModelChip(name: chip.name, family: chip.family, effort: nil)
        }
        return ModelChipText.line(
            chip: chip, pieces: pieces, size: Theme.Ramp.font(.panelFootnote).pointSize,
            chipTrails: chipTrails, strength: strength,
            mark: meta.project == nil ? nil : mark.flatMap { ProjectMarkText.run($0, strength: strength) })
    }
}

struct ChatRowConfiguration: UIContentConfiguration, Equatable {
    var facts: ChatRowFacts

    func makeContentView() -> any UIView & UIContentView {
        ChatRowContentView(configuration: self)
    }

    func updated(for state: any UIConfigurationState) -> ChatRowConfiguration { self }
}

/// The row, in the grammar `docs/session-list.md` sets for all three clients: the agent's face,
/// lit and badged only when there is something to know — the state's own mark, or the unread dot
/// on a row at rest — the title on a line of its own with the marks it wears after it, a line of
/// news only when there is some, and who, where and with what beneath it. The face's badge is the
/// one place the activity vocabulary moves — working breathes, a question knocks, everything
/// settled holds still — so a column of rows reads as a column of states before a word of it is
/// read, and a dimmed face with no badge says there is nothing to read.
///
/// A narrow row gives up whole facts in the order `SessionRowPlan` sets, never the ends of words:
/// each layout pass measures the plan's ladders at the row's own width and draws the longest
/// saying that fits.
@MainActor
final class ChatRowContentView: UIView, UIContentView {
    var configuration: any UIContentConfiguration {
        didSet { apply() }
    }

    private var face: AgentFaceView?
    private var facePlace: [NSLayoutConstraint] = []
    private let titleLabel = UILabel()
    private let newsLabel = UILabel()
    private let metaLabel = UILabel()
    private let markViews: [ChatRowInk.TitleMark: UIImageView] = [
        .pinned: UIImageView(), .saved: UIImageView(), .scheduled: UIImageView(), .pullRequest: UIImageView(),
    ]
    private let masterMark = MasterMarkView(side: ChatRowContentView.masterSide)
    private let figureLabel = UILabel()
    private let titleRow = UIStackView()
    private let text = UIStackView()
    private var leastHeight: NSLayoutConstraint?
    private var applied: ChatRowFacts?
    private var fittedFor: (width: CGFloat, fitted: SessionRowPlan.Fitted)?

    /// Heights already measured, shared by every row: a cell the list reuses for a card, or makes
    /// again when a band opens, asks for a height some row already worked out. Kept per layout,
    /// width and type size, and let go of whole once it holds more than a board's worth.
    private struct Measured: Hashable {
        let key: ChatRowFacts.LayoutKey
        let width: CGFloat
        let category: UIContentSizeCategory
        let bold: Bool
    }

    private static var heights: [Measured: CGFloat] = [:]
    private static let mostHeights = 400

    /// The tile's side at the default type size, which the cards that borrow the tile keep.
    static let tileSize: CGFloat = 30
    private static let masterSide: CGFloat = 14
    private static let markOrder: [ChatRowInk.TitleMark] = [.pinned, .saved, .scheduled, .pullRequest]

    /// The face's side at the default type size, its character about as tall as the row's lines.
    private static let faceSide: CGFloat = 44

    /// The face grows with the type, from 44 to 60 points, so the agent and its state still read
    /// beside a title set at an accessibility size.
    static func faceSize(for traits: UITraitCollection) -> AgentFaceView.Size {
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: faceSide, compatibleWith: traits)
        return .list(max(faceSide, min(60, scaled.rounded())))
    }

    /// The width the face takes at the row's leading edge, its notch included.
    static func faceWidth(for traits: UITraitCollection) -> CGFloat {
        faceSize(for: traits).whole
    }

    /// Where a row's words begin, which is where a list's dividers and headings line up: the face
    /// close to the card's edge and closer to the words, since the square already holds a margin
    /// round the character.
    static func textInset(for traits: UITraitCollection) -> CGFloat {
        faceLead + faceWidth(for: traits) + Theme.Spacing.xs
    }

    private static let faceLead = Theme.Spacing.s

    /// The least a row stands, the face's square with a little room above and below. A row with no
    /// news is shorter in words than its face, so its two lines keep together at the middle of
    /// this height and are never stretched apart to fill it.
    private static func leastRowHeight(for traits: UITraitCollection) -> CGFloat {
        faceWidth(for: traits) + 2 * Theme.Spacing.s
    }

    init(configuration: ChatRowConfiguration) {
        self.configuration = configuration
        super.init(frame: .zero)
        build()
        apply()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self]) {
            (view: ChatRowContentView, _) in
            view.sizeFace()
            view.drawMarks()
            view.applied = nil
            view.fittedFor = nil
            view.apply()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: Theme.Spacing.m, leading: Theme.Spacing.m, bottom: Theme.Spacing.m,
            trailing: Theme.Spacing.m)
        isAccessibilityElement = true
        accessibilityTraits = .button

        titleLabel.textColor = Theme.Color.label
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        titleRow.addArrangedSubview(titleLabel)
        for mark in Self.markOrder {
            guard let view = markViews[mark] else { continue }
            view.tintColor = Theme.Color.tertiaryLabel
            view.contentMode = .center
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
            view.isHidden = true
            titleRow.addArrangedSubview(view)
        }
        if let pullView = markViews[.pullRequest] {
            pullView.isUserInteractionEnabled = true
            pullView.addGestureRecognizer(PressGesture(target: self, action: #selector(openPullRequest)))
            pullView.addInteraction(UIPointerInteraction(delegate: nil))
        }
        masterMark.isHidden = true
        titleRow.addArrangedSubview(masterMark)
        titleRow.axis = .horizontal
        titleRow.alignment = .center
        titleRow.spacing = Theme.Spacing.xs + 2
        drawMarks()

        newsLabel.lineBreakMode = .byTruncatingTail

        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        figureLabel.font = Self.figureFont
        figureLabel.textColor = Theme.Color.secondaryLabel
        figureLabel.setContentHuggingPriority(.required, for: .horizontal)
        figureLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let metaRow = UIStackView(arrangedSubviews: [metaLabel, figureLabel])
        metaRow.axis = .horizontal
        metaRow.alignment = .firstBaseline
        metaRow.spacing = Self.figureGap

        [titleRow, newsLabel, metaRow].forEach(text.addArrangedSubview)
        text.axis = .vertical
        text.spacing = 3
        text.translatesAutoresizingMaskIntoConstraints = false

        addSubview(text)
        let inset = Self.textInset(for: traitCollection)
        let least = heightAnchor.constraint(greaterThanOrEqualToConstant: Self.leastRowHeight(for: traitCollection))
        leastHeight = least
        let lead = text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset)
        textLead = lead
        NSLayoutConstraint.activate([
            least,
            lead,
            text.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.topAnchor.constraint(greaterThanOrEqualTo: layoutMarginsGuide.topAnchor),
        ])
        placeFace(AgentFaceView(size: Self.faceSize(for: traitCollection)))
    }

    private var textLead: NSLayoutConstraint?

    /// The last line's own face with every digit one width, so the figures stand in a column.
    static var figureFont: UIFont {
        .monospacedDigitSystemFont(ofSize: Theme.Ramp.font(.panelFootnote).pointSize, weight: .regular)
    }
    private static let figureGap: CGFloat = Theme.Spacing.xs + 2

    /// Stands `made` at the row's leading edge, in place of the face that was there, centred on the
    /// row's words: the face has no tile to square up with the title any more, and a character
    /// hung from the title's line sat high beside three lines with its aura breaking the card's top.
    private func placeFace(_ made: AgentFaceView) {
        NSLayoutConstraint.deactivate(facePlace)
        face?.removeFromSuperview()
        face = made
        addSubview(made)
        facePlace = [
            made.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.faceLead),
            made.centerYAnchor.constraint(equalTo: text.centerYAnchor),
        ]
        NSLayoutConstraint.activate(facePlace)
    }

    /// The type size moved: the face is made again at the side the new size asks for, and wears
    /// what the row last said.
    private func sizeFace() {
        placeFace(AgentFaceView(size: Self.faceSize(for: traitCollection)))
        leastHeight?.constant = Self.leastRowHeight(for: traitCollection)
        textLead?.constant = Self.textInset(for: traitCollection)
    }

    /// The marks in the type size the row is read at, a step under the title.
    private func drawMarks() {
        let symbol = UIImage.SymbolConfiguration(font: Theme.Ramp.font(.rowStamp), scale: .small)
        for (mark, view) in markViews {
            if mark == .pullRequest, let face = applied?.plan.pullRequest {
                view.image = face.stamp(font: Theme.Ramp.font(.rowStamp), symbol: symbol)
                continue
            }
            view.image = UIImage(systemName: mark.symbol, withConfiguration: symbol)
        }
    }

    override func systemLayoutSizeFitting(
        _ targetSize: CGSize, withHorizontalFittingPriority horizontalFittingPriority: UILayoutPriority,
        verticalFittingPriority: UILayoutPriority
    ) -> CGSize {
        let category = traitCollection.preferredContentSizeCategory
        let measured = applied.map {
            Measured(
                key: $0.layoutKey(large: category.isAccessibilityCategory), width: targetSize.width,
                category: category, bold: traitCollection.legibilityWeight == .bold)
        }
        if let measured, let height = Self.heights[measured] {
            return CGSize(width: targetSize.width, height: height)
        }
        #if DEBUG
            let began = BoardBench.cpuTime()
            defer { BoardBench.note(measure: BoardBench.cpuTime() - began) }
        #endif
        fit(width: targetSize.width)
        let margins = directionalLayoutMargins
        let fitted = text.systemLayoutSizeFitting(
            CGSize(width: textWidth(in: targetSize.width), height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        let height = max(fitted.height + margins.top + margins.bottom, Self.leastRowHeight(for: traitCollection))
        if let measured {
            if Self.heights.count >= Self.mostHeights { Self.heights.removeAll(keepingCapacity: true) }
            Self.heights[measured] = height
        }
        return CGSize(width: targetSize.width, height: height)
    }

    override func layoutSubviews() {
        fit(width: bounds.width)
        super.layoutSubviews()
    }

    /// The agent's face in the state column: its badge says what the turn is doing, the unread dot
    /// stands there on a row at rest that has news, and a read row at rest dims the face and says
    /// nothing more.
    private func wearFace(_ facts: ChatRowFacts) {
        switch facts.mark {
        case .activity: face?.show(facts.crest, icon: facts.icon, seed: facts.title)
        case .unread: face?.show(facts.crest, icon: nil, unread: true, seed: facts.title)
        case .none: face?.show(facts.crest, icon: nil, settled: true, seed: facts.title)
        }
    }

    private func textWidth(in width: CGFloat) -> CGFloat {
        let margins = directionalLayoutMargins
        return max(0, width - margins.leading - margins.trailing - Self.faceWidth(for: traitCollection) - Theme.Spacing.m)
    }

    private func apply() {
        guard let configuration = configuration as? ChatRowConfiguration else { return }
        let facts = configuration.facts
        guard facts != applied else { return }
        #if DEBUG
            let began = BoardBench.cpuTime()
            defer { BoardBench.note(rowApply: BoardBench.cpuTime() - began) }
        #endif
        let before = applied
        applied = facts
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory

        if before?.mark != facts.mark || before?.icon != facts.icon || before?.crest != facts.crest || before == nil {
            wearFace(facts)
        }

        if before?.title != facts.title || before?.emphasis != facts.emphasis || before == nil {
            titleLabel.font = Theme.Ramp.font(ChatRowInk.titleRole(facts.emphasis))
            titleLabel.textColor = Theme.Color.label.withAlphaComponent(
                ChatRowInk.titleOpacity(facts.emphasis))
            titleLabel.numberOfLines = large ? 0 : 1
            titleLabel.text = facts.title
        }

        if before?.news != facts.news || before?.icon != facts.icon || before?.peerLine != facts.peerLine
            || before == nil
        {
            if let news = facts.news {
                newsLabel.isHidden = false
                let preset = facts.plan.preset
                newsLabel.numberOfLines = ChatRowInk.newsLines(news.voice, preset: preset, largeType: large)
                newsLabel.attributedText = Self.newsText(news, live: facts.icon.tone.color)
            } else if let line = facts.peerLine {
                newsLabel.isHidden = false
                newsLabel.numberOfLines = 1
                newsLabel.attributedText = NSAttributedString(
                    string: line,
                    attributes: [.font: Theme.Ramp.font(.rowMeta), .foregroundColor: Theme.Color.secondaryLabel])
            } else {
                newsLabel.isHidden = true
                newsLabel.attributedText = nil
            }
        }

        if let master = facts.master, before?.master != master { masterMark.show(master) }
        if before?.plan.pullRequest != facts.plan.pullRequest, let pullView = markViews[.pullRequest] {
            pullView.tintColor = facts.plan.pullRequest?.tone.color ?? Theme.Color.tertiaryLabel
            drawMarks()
        }
        metaLabel.numberOfLines = large ? 0 : 1
        figureLabel.text = facts.figure
        figureLabel.alpha = ChatRowInk.factsOpacity(facts.emphasis)
        fittedFor = nil
        if let before, before.plan.project == nil, facts.plan.project != nil, before.title == facts.title {
            nameProject()
        } else {
            fit(width: bounds.width)
        }
    }

    /// The project a chat turned out to be about fades in once, when it is first known.
    private func nameProject() {
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return fit(width: bounds.width) }
        UIView.transition(
            with: metaLabel, duration: 0.24, options: [.transitionCrossDissolve, .allowUserInteraction]
        ) {
            self.fit(width: self.bounds.width)
        }
    }

    /// Says the longest version of the title's marks and of the last line that fits the row's
    /// width. At the accessibility sizes the plan is the same at every width, so a row measured
    /// before it has a width of its own is drawn right the first time.
    private func fit(width: CGFloat) {
        guard let facts = applied else { return }
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        guard width > 0 || large else { return }
        if let fittedFor, fittedFor.width == width { return }
        let room = Double(textWidth(in: width))
        let strength = ChatRowInk.chipOpacity(facts.emphasis)
        var spelled: [SessionRowPlan.Meta: NSAttributedString] = [:]
        func spell(_ meta: SessionRowPlan.Meta) -> NSAttributedString {
            if let known = spelled[meta] { return known }
            let words = ChatRowFacts.metaText(
                meta, mark: facts.plan.projectMark, figure: large ? facts.inlineFigure : nil, strength: strength,
                facts: ChatRowInk.factsOpacity(facts.emphasis))
            spelled[meta] = words
            return words
        }
        let titleFont = titleLabel.font ?? Theme.Ramp.font(.rowTitle)
        let metaFont = Theme.Ramp.font(.panelFootnote)
        let markWidths = Dictionary(
            uniqueKeysWithValues: markViews.map { ($0.key, Double($0.value.image?.size.width ?? 0)) })
        let gap = Double(titleRow.spacing)
        let hasMaster = facts.master != nil
        let measure = SessionRowPlan.Measure(
            title: Double(ceil((facts.title as NSString).size(withAttributes: [.font: titleFont]).width)),
            marks: { line in
                line.marks.reduce(0) { $0 + gap + (markWidths[$1] ?? 0) }
                    + (line.master && hasMaster ? gap + Double(Self.masterSide) : 0)
            },
            meta: { meta in Double(ceil(spell(meta).size().width)) },
            figure: Double(ceil(figureLabel.intrinsicContentSize.width + Self.figureGap)),
            projectFloor: Double(ceil(("Abc\u{2026}" as NSString).size(withAttributes: [.font: metaFont]).width)))
        let fitted = facts.plan.fitted(contentWidth: room, largeType: large, measure: measure)
        let previous = fittedFor?.fitted
        fittedFor = (width, fitted)
        guard previous != fitted || metaLabel.attributedText == nil else { return }
        for (mark, view) in markViews {
            view.isHidden = !fitted.title.marks.contains(mark)
        }
        masterMark.isHidden = !(fitted.title.master && hasMaster)
        metaLabel.attributedText = spell(fitted.meta)
        figureLabel.isHidden = fitted.figureInline
    }

    override var accessibilityLabel: String? {
        get { applied?.spoken }
        set {}
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            guard let face = applied?.plan.pullRequest else { return nil }
            return [
                UIAccessibilityCustomAction(name: face.openTitle) { [weak self] _ in
                    self?.openPullRequest()
                    return true
                }
            ]
        }
        set {}
    }

    /// A touch anywhere in a fingertip's square around the pull request's mark opens it, because
    /// the stamp itself is a word wide and a line tall.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let pullView = markViews[.pullRequest], !pullView.isHidden, pullView.window != nil {
            let frame = pullView.convert(pullView.bounds, to: self)
            let reach = frame.insetBy(
                dx: min(0, (frame.width - Self.fingertip) / 2), dy: min(0, (frame.height - Self.fingertip) / 2))
            if reach.contains(point) { return pullView }
        }
        return super.hitTest(point, with: event)
    }

    private static let fingertip: CGFloat = 44

    /// Opens the pull request the row wears in the app that claims its link, GitHub's when it is
    /// installed.
    @objc private func openPullRequest() {
        guard let link = applied?.plan.pullRequest?.link else { return }
        Theme.Haptics.tap()
        WebLink.open(link, from: self)
    }

    /// The news in the tone of what it is: a failure in the failure colour, work in the live one,
    /// a quoted answer in the reader's own ink a step under the title, and the thing a waiting
    /// turn wants in the machine's face, because it is a command or a path.
    ///
    /// - Parameter live: the tone the row's own tile is lit in, so the words under a working tile
    ///   are the tile's colour and not a second one beside it.
    private static func newsText(_ news: ChatRowNews, live: UIColor) -> NSAttributedString {
        let color: UIColor
        switch news.voice {
        case .asking: color = Theme.Color.label
        case .working: color = live
        case .failed: color = Theme.Color.danger
        case .said: color = Theme.Color.label.withAlphaComponent(ChatRowInk.quotedNews)
        case .away: color = Theme.Color.secondaryLabel
        }
        let lead = NSMutableAttributedString(
            string: news.lead,
            attributes: [.font: Theme.Ramp.font(.panelDetail), .foregroundColor: color])
        if let object = news.object, !object.isEmpty {
            lead.append(NSAttributedString(string: " "))
            lead.append(
                NSAttributedString(
                    string: object,
                    attributes: [
                        .font: Theme.Ramp.font(.rowDetail),
                        .foregroundColor: Theme.Color.label,
                    ]))
        }
        return lead
    }
}

/// The list cell a chat row sits in. A band that needs the person is washed in the attention
/// tone rather than outlined, because a stroke drawn per cell would box every row in the band and
/// a wash reads as one surface; every other band is the grouped surface, opaque, never glass. A
/// list that owns its own selection colours hands them in through `surfaceTint`, which wins, and a
/// list that paints no surface (`paintsGroupedSurface` off) is transparent, so the screen's own
/// ground — the theme's canvas — is what its rows sit on rather than the platform's white.
@MainActor
final class ChatRowCell: UICollectionViewListCell {
    var wantsAttention = false {
        didSet {
            guard wantsAttention != oldValue else { return }
            setNeedsUpdateConfiguration()
        }
    }

    var paintsGroupedSurface = true {
        didSet {
            guard paintsGroupedSurface != oldValue else { return }
            setNeedsUpdateConfiguration()
        }
    }

    var surfaceTint: ((UICellConfigurationState) -> UIColor?)? {
        didSet { setNeedsUpdateConfiguration() }
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        var background = UIBackgroundConfiguration.listCell().updated(for: state)
        if let tint = surfaceTint?(state) {
            background.backgroundColor = tint
        } else if state.isHighlighted || state.isSelected {
            if traitCollection.palette != nil {
                background.backgroundColor = Theme.Color.accent.withAlphaComponent(0.14)
            }
        } else if wantsAttention {
            background.backgroundColor = Self.attentionSurface
        } else {
            background.backgroundColor = paintsGroupedSurface ? Theme.Color.groupedSurface : .clear
        }
        backgroundConfiguration = background
    }

    private static let attentionSurface = UIColor { traits in
        let base = Theme.Color.groupedSurface.resolvedColor(with: traits)
        let wash = Theme.Color.warning.resolvedColor(with: traits)
        return base.mixed(with: wash, fraction: 0.1)
    }
}

extension UIColor {
    func mixed(with other: UIColor, fraction: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
            other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        else { return self }
        let t = min(max(fraction, 0), 1)
        return UIColor(
            red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t,
            alpha: a1 + (a2 - a1) * t)
    }
}

extension PullRequestFace {
    /// The glyph and the number as one template image, so the row fits and tints it as it does
    /// every other mark.
    func stamp(font: UIFont, symbol: UIImage.SymbolConfiguration) -> UIImage? {
        guard let pull = UIImage(systemName: tone.symbol, withConfiguration: symbol) else { return nil }
        let words = NSMutableAttributedString(attachment: NSTextAttachment(image: pull))
        words.append(NSAttributedString(string: "\u{2009}\(glyph)", attributes: [.font: font.withTraits(.traitBold)]))
        let size = words.size()
        let image = UIGraphicsImageRenderer(size: CGSize(width: ceil(size.width), height: ceil(size.height))).image { _ in
            words.draw(at: .zero)
        }
        return image.withRenderingMode(.alwaysTemplate)
    }
}

extension PullRequestFace.Tone {
    /// The ink a pull request's mark is drawn in: the palette's own warning, danger and accent.
    var color: UIColor {
        switch self {
        case .draft: return Theme.Color.tertiaryLabel
        case .open, .ready: return Theme.Color.success
        case .pending: return Theme.Color.warning
        case .blocked: return Theme.Color.danger
        }
    }
}
