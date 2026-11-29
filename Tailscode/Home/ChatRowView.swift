import CodingAgentKit
import TailscodeCore
import UIKit

/// Everything one chat row says, decided once from Core's reading of the conversation.
///
/// Home's bands, the chat list beside a conversation and a bookmark all draw the same row, because
/// a chat is one thing whatever place it is shown in: its state is the glyph, what happened is the
/// news line, and who and where is always the last line. Nothing here is a second opinion about
/// the conversation — it is `SessionRowModel` and `ChatRowNews` spelled for UIKit.
struct ChatRowFacts: Equatable {
    struct Piece: Hashable {
        let text: String
        let isQuiet: Bool
    }

    var icon: ActivityIcon
    var title: String
    var unread: Bool
    /// What the tile draws: the state, the unread dot on a row at rest, or nothing.
    var mark: ChatRowInk.ColumnMark
    var emphasis: ChatRowInk.Emphasis
    var news: ChatRowNews?
    var chip: ModelChip?
    var pieces: [Piece]
    var age: String
    var pinned: Bool
    var dimmed: Bool
    private var said: Said

    /// What a screen reader is told, put together only when one asks: the relative date in it is
    /// an ICU call, and a row's facts are built for every card on every rebuild.
    var spoken: String {
        Self.spoken(
            title: said.title, state: said.state, news: said.news, unread: said.unread,
            pinned: said.pinned, updatedAt: said.updatedAt)
    }

    private struct Said: Equatable {
        let title: String
        let state: String?
        let news: String?
        let unread: Bool
        let pinned: Bool
        let updatedAt: Date
    }

    /// - Parameter section: the heading the row sits under, whose mark it need not wear again.
    @MainActor
    init(
        row: SessionRowModel, vocabulary: ChatListVocabulary, ask: ApprovalAsk? = nil,
        missed: MissedActivity.Reason? = nil, section: SessionSection? = nil
    ) {
        let facets = row.facets(vocabulary)
        let news = ChatRowNews.reading(for: row, ask: ask, missed: missed)
        self.icon = row.state.icon
        self.title = SessionListViewController.displayTitle(row.title)
        self.unread = row.unread
        self.mark = row.columnMark
        self.emphasis = row.emphasis
        self.news = news
        self.chip = ModelBadge.chip(for: row.entry)
        var pieces = Self.pieces(of: facets)
        if row.entry.session.isScheduled == true {
            pieces.insert(Piece(text: "\u{25F7} " + ScheduleWords.title.lowercased(with: .current), isQuiet: false), at: 0)
        }
        if let master = MasterDesk.shared.row(for: row.entry.session, profileID: row.entry.profileID) {
            pieces.insert(Piece(text: "\u{25C6} " + master.master.name, isQuiet: false), at: 0)
        }
        self.pieces = pieces
        self.age = facets.age
        self.pinned = row.titleMarks(under: section).contains(.pinned)
        self.dimmed = row.state == .offline
        self.said = Said(
            title: title, state: row.state.activity?.spoken, news: news?.spoken,
            unread: row.unread, pinned: row.pinned, updatedAt: row.entry.session.updatedAt)
    }

    init(saved chat: SavedChat, unread: Bool) {
        self.icon = .idle
        self.title = chat.displayTitle
        self.unread = unread
        self.mark = unread ? .unread : .none
        self.emphasis = unread ? .strong : .receded
        self.news = unread ? ChatRowNews(lead: String(localized: "Finished")) : nil
        self.chip = nil
        var pieces: [Piece] = []
        if let project = chat.projectName { pieces.append(Piece(text: project, isQuiet: false)) }
        pieces.append(Piece(text: chat.profileName, isQuiet: true))
        self.pieces = pieces
        self.age = SessionRowModel.age(of: chat.updatedAt)
        self.pinned = false
        self.dimmed = false
        self.said = Said(
            title: chat.displayTitle, state: nil, news: news?.spoken, unread: unread,
            pinned: false, updatedAt: chat.updatedAt)
    }

    /// Everything the row draws, folded to one value. The enums are folded by their cases rather
    /// than by `String(describing:)`, which reads them by reflection: four of those were most of
    /// what a one-second tick cost a working card.
    var signature: Int {
        var hasher = Hasher()
        hasher.combine(icon.symbol)
        hasher.combine(icon.tone.rawValue)
        hasher.combine(title)
        hasher.combine(unread)
        hasher.combine(Self.code(mark))
        hasher.combine(emphasis)
        hasher.combine(news?.lead)
        hasher.combine(news?.object)
        hasher.combine(news?.voice)
        hasher.combine(chip)
        for piece in pieces {
            hasher.combine(piece.text)
            hasher.combine(piece.isQuiet)
        }
        hasher.combine(age)
        hasher.combine(pinned)
        hasher.combine(dimmed)
        return hasher.finalize()
    }

    /// The row as far as its height goes. On one line a title, a meta line and an age take the
    /// same room whatever they say (only whether they say anything), so a clock that only moved
    /// the age leaves a card the height it was measured at; at the accessibility sizes every line
    /// wraps, so every word counts.
    func layoutKey(large: Bool) -> LayoutKey {
        func room(_ words: String) -> String { large || words.isEmpty ? words : " " }
        return LayoutKey(
            large: large, title: room(title), emphasis: emphasis, news: news, chip: chip,
            pieces: pieces, age: room(age), pinned: pinned)
    }

    struct LayoutKey: Hashable {
        let large: Bool
        let title: String
        let emphasis: ChatRowInk.Emphasis
        let news: ChatRowNews?
        let chip: ModelChip?
        let pieces: [Piece]
        let age: String
        let pinned: Bool
    }

    private static func code(_ mark: ChatRowInk.ColumnMark) -> Int {
        switch mark {
        case .activity: return 0
        case .unread: return 1
        case .none: return 2
        }
    }

    private static func pieces(of facets: SessionRowFacets) -> [Piece] {
        var pieces: [Piece] = []
        if let project = facets.project { pieces.append(Piece(text: project, isQuiet: false)) }
        if let origin = facets.origin { pieces.append(Piece(text: origin, isQuiet: true)) }
        return pieces
    }

    private static func spoken(
        title: String, state: String?, news: String?, unread: Bool, pinned: Bool, updatedAt: Date
    ) -> String {
        var parts = [title]
        if let state { parts.append(state) }
        if let news { parts.append(news) }
        if unread { parts.append(String(localized: "Unread")) }
        if pinned { parts.append(String(localized: "Pinned")) }
        parts.append(RelativeDateFormat.string(for: updatedAt))
        return parts.joined(separator: ", ")
    }
}

struct ChatRowConfiguration: UIContentConfiguration, Equatable {
    var facts: ChatRowFacts

    func makeContentView() -> any UIView & UIContentView {
        ChatRowContentView(configuration: self)
    }

    func updated(for state: any UIConfigurationState) -> ChatRowConfiguration { self }
}

/// The row, in the grammar `docs/session-list.md` sets for all three clients: a tile that is lit
/// only when there is something to know — the state's own mark, or the unread dot on a row at
/// rest — the title on a line of its own, a line of news only when there is some, and who, where
/// and with what beneath it. The tile is the one place the activity vocabulary moves — working
/// breathes, a question knocks, everything settled holds still — so a column of rows reads as a
/// column of states before a word of it is read, and a clear tile says there is nothing to read.
@MainActor
final class ChatRowContentView: UIView, UIContentView {
    var configuration: any UIContentConfiguration {
        didSet { apply() }
    }

    private let tile = UIView()
    private let badge = ActivityBadgeView(pointSize: 16)
    private let titleLabel = UILabel()
    private let unreadDot = UIView()
    private let newsLabel = UILabel()
    private let metaLabel = UILabel()
    private let pinView = UIImageView()
    private let ageLabel = UILabel()
    private let text = UIStackView()
    private var applied: ChatRowFacts?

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

    static let tileSize: CGFloat = 30
    static let dotSize: CGFloat = 9
    static let textInset: CGFloat = Theme.Spacing.m + tileSize + Theme.Spacing.m

    init(configuration: ChatRowConfiguration) {
        self.configuration = configuration
        super.init(frame: .zero)
        build()
        apply()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self]) {
            (view: ChatRowContentView, _) in
            view.applied = nil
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

        tile.layer.cornerRadius = Theme.Radius.control
        tile.layer.cornerCurve = .continuous
        tile.translatesAutoresizingMaskIntoConstraints = false
        badge.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(badge)

        titleLabel.textColor = Theme.Color.label
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        unreadDot.backgroundColor = Theme.Color.accent
        unreadDot.layer.cornerRadius = Self.dotSize / 2
        unreadDot.translatesAutoresizingMaskIntoConstraints = false
        unreadDot.isHidden = true
        tile.addSubview(unreadDot)

        let titleRow = UIStackView(arrangedSubviews: [titleLabel])
        titleRow.axis = .horizontal
        titleRow.alignment = .center
        titleRow.spacing = Theme.Spacing.s

        newsLabel.lineBreakMode = .byTruncatingTail

        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        pinView.image = UIImage(
            systemName: "pin.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        pinView.tintColor = Theme.Color.tertiaryLabel
        pinView.setContentHuggingPriority(.required, for: .horizontal)

        ageLabel.font = Theme.Ramp.font(.rowStamp)
        ageLabel.textColor = Theme.Color.tertiaryLabel
        ageLabel.setContentHuggingPriority(.required, for: .horizontal)
        ageLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let metaRow = UIStackView(arrangedSubviews: [metaLabel, pinView, ageLabel])
        metaRow.axis = .horizontal
        metaRow.alignment = .firstBaseline
        metaRow.spacing = Theme.Spacing.xs + 2

        [titleRow, newsLabel, metaRow].forEach(text.addArrangedSubview)
        text.axis = .vertical
        text.spacing = 3
        text.translatesAutoresizingMaskIntoConstraints = false

        addSubview(tile)
        addSubview(text)
        NSLayoutConstraint.activate([
            tile.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            tile.topAnchor.constraint(equalTo: layoutMarginsGuide.topAnchor),
            tile.widthAnchor.constraint(equalToConstant: Self.tileSize),
            tile.heightAnchor.constraint(equalToConstant: Self.tileSize),
            badge.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            badge.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            unreadDot.widthAnchor.constraint(equalToConstant: Self.dotSize),
            unreadDot.heightAnchor.constraint(equalToConstant: Self.dotSize),
            unreadDot.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            unreadDot.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            text.leadingAnchor.constraint(
                equalTo: tile.trailingAnchor, constant: Theme.Spacing.m),
            text.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
            text.topAnchor.constraint(equalTo: layoutMarginsGuide.topAnchor),
            text.bottomAnchor.constraint(equalTo: layoutMarginsGuide.bottomAnchor),
            heightAnchor.constraint(
                greaterThanOrEqualToConstant: Self.tileSize + 2 * Theme.Spacing.m),
        ])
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
        let margins = directionalLayoutMargins
        let textWidth = max(
            0, targetSize.width - margins.leading - margins.trailing - Self.tileSize
                - Theme.Spacing.m)
        let fitted = text.systemLayoutSizeFitting(
            CGSize(width: textWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        let height = max(fitted.height + margins.top + margins.bottom, Self.tileSize + margins.top + margins.bottom)
        if let measured {
            if Self.heights.count >= Self.mostHeights { Self.heights.removeAll(keepingCapacity: true) }
            Self.heights[measured] = height
        }
        return CGSize(width: targetSize.width, height: height)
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

        if before?.mark != facts.mark || before?.icon != facts.icon || before == nil {
            switch facts.mark {
            case .activity:
                tile.backgroundColor = facts.icon.tone.color.withAlphaComponent(0.14)
                badge.show(facts.icon, spoken: nil)
                unreadDot.isHidden = true
            case .unread:
                tile.backgroundColor = Theme.Color.accent.withAlphaComponent(0.14)
                badge.show(nil, spoken: nil)
                unreadDot.isHidden = false
            case .none:
                tile.backgroundColor = .clear
                badge.show(nil, spoken: nil)
                unreadDot.isHidden = true
            }
        }

        if before?.title != facts.title || before?.emphasis != facts.emphasis || before == nil {
            titleLabel.font = Theme.Ramp.font(facts.emphasis == .strong ? .rowTitleStrong : .rowTitle)
            titleLabel.textColor = Theme.Color.label.withAlphaComponent(
                ChatRowInk.titleOpacity(facts.emphasis))
            titleLabel.numberOfLines = large ? 0 : 1
            titleLabel.text = facts.title
        }

        if before?.news != facts.news || before?.icon != facts.icon || before == nil {
            if let news = facts.news {
                newsLabel.isHidden = false
                newsLabel.numberOfLines = large ? 0 : ChatRowInk.newsLines(news.voice, roomy: true)
                newsLabel.attributedText = Self.newsText(news, live: facts.icon.tone.color)
            } else {
                newsLabel.isHidden = true
                newsLabel.attributedText = nil
            }
        }

        if before?.chip != facts.chip || before?.pieces != facts.pieces
            || before?.emphasis != facts.emphasis || before == nil
        {
            metaLabel.numberOfLines = large ? 0 : 1
            metaLabel.attributedText = ModelChipText.line(
                chip: facts.chip,
                pieces: facts.pieces.map {
                    ($0.text, $0.isQuiet ? Theme.Color.tertiaryLabel : Theme.Color.secondaryLabel)
                },
                size: Theme.Ramp.font(.panelFootnote).pointSize, chipTrails: true,
                strength: ChatRowInk.chipOpacity(facts.emphasis))
        }

        if before?.pinned != facts.pinned || before == nil { pinView.isHidden = !facts.pinned }
        if before?.age != facts.age || before == nil { ageLabel.text = facts.age }
        if before?.dimmed != facts.dimmed || before == nil {
            alpha = facts.dimmed ? 0.62 : 1
        }
    }

    override var accessibilityLabel: String? {
        get { applied?.spoken }
        set {}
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
        case .away, .settled: color = Theme.Color.secondaryLabel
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
