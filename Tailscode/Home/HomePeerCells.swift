import CodingAgentKit
import TailscodeCore
import UIKit

/// One of a lead's peers under it on Home. Its identity is the peer's chat, apart from a card for
/// the same chat, and it never changes once made, for the reason ``ChatRowCard`` is one.
final class HomePeerCard: Hashable, Sendable {
    let row: SessionRowModel
    let facts: HomePeerLine
    let band: SessionSection
    /// Whether nothing stands under it in its lead's group, so it keeps the card's edge at a distance.
    let closes: Bool
    let signature: Int

    init(row: SessionRowModel, facts: HomePeerLine, band: SessionSection, closes: Bool) {
        self.row = row
        self.facts = facts
        self.band = band
        self.closes = closes
        var drawn = Hasher()
        drawn.combine(facts)
        drawn.combine(band)
        drawn.combine(closes)
        signature = drawn.finalize()
    }

    var entry: SessionEntry { row.entry }

    static func == (lhs: HomePeerCard, rhs: HomePeerCard) -> Bool {
        lhs === rhs || lhs.entry.session.id == rhs.entry.session.id && lhs.entry.profileID == rhs.entry.profileID
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(entry.profileID)
        hasher.combine(entry.session.id)
    }
}

/// The count under a lead's peers, by the lead.
struct HomePeerFootCard: Hashable {
    let lead: String
    let foot: PeerFoot
    let band: SessionSection

    static func == (lhs: HomePeerFootCard, rhs: HomePeerFootCard) -> Bool { lhs.lead == rhs.lead }
    func hash(into hasher: inout Hasher) { hasher.combine(lead) }
}

/// What stands under one lead's card: its lines, the foot that counts the live ones there is no room
/// for, and what the card's menu offers about the peers that are not drawn.
struct HomePeerGroup: Sendable {
    let lines: [HomePeerCard]
    let foot: HomePeerFootCard?
    let offer: String?

    var items: [HomeItem] { lines.map(HomeItem.peer) + (foot.map { [.peerFoot($0)] } ?? []) }
}

/// What a line under a lead draws, a peer's or the foot's.
struct HomePeerLineConfiguration: UIContentConfiguration, Equatable {
    enum Line: Equatable {
        case peer(HomePeerLine, closes: Bool)
        case foot(PeerFoot)
    }

    let line: Line

    var closes: Bool {
        switch line {
        case .peer(_, let closes): return closes
        case .foot: return true
        }
    }

    func makeContentView() -> any UIView & UIContentView { HomePeerLineView(configuration: self) }

    func updated(for state: any UIConfigurationState) -> HomePeerLineConfiguration { self }
}

extension HomeItem {
    /// What it draws as a line under a lead, nil for a card.
    var peerLine: HomePeerLineConfiguration.Line? {
        switch self {
        case .peer(let card): return .peer(card.facts, closes: card.closes)
        case .peerFoot(let card): return .foot(card.foot)
        default: return nil
        }
    }
}

/// A line under a lead's card: the peer's avatar where the lead's words begin, its title, and at the end
/// its state in a word, with its machine before it while the title has room to be whole. It is as
/// short as its words and its least height allow, and one line at every size but the accessibility
/// ones, where the end moves under the title and both wrap.
@MainActor
final class HomePeerLineView: UIView, UIContentView {
    var configuration: any UIContentConfiguration {
        didSet { apply() }
    }

    private let faces = PeerFacesView()
    private let titleLabel = UILabel()
    private let machineLabel = UILabel()
    private let stateLabel = UILabel()
    private let ending = UIStackView()
    private let words = UIStackView()
    private let chevron = UIImageView()
    private var applied: HomePeerLineConfiguration.Line?
    private var faceSide = HomePeerLineView.side
    private var leastHeight: NSLayoutConstraint?
    private var middle: NSLayoutConstraint?
    private var lead: NSLayoutConstraint?
    private var bottomRoom: NSLayoutConstraint?
    private var wordsEnd: NSLayoutConstraint?
    private var wordsTop: NSLayoutConstraint?
    private var facesWidth: NSLayoutConstraint?
    private var facesCenter: NSLayoutConstraint?

    private static let least: CGFloat = 28
    /// The room under a group's last line, before the card ends or the next chat begins.
    private static let closing: CGFloat = 8
    private static let side: CGFloat = 22
    private static let chevronWidth: CGFloat = 16

    init(configuration: HomePeerLineConfiguration) {
        self.configuration = configuration
        super.init(frame: .zero)
        build()
        fitType()
        apply()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self]) {
            (view: HomePeerLineView, _) in
            view.fitType()
            view.applied = nil
            view.apply()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        isAccessibilityElement = true
        accessibilityTraits = .button
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        [machineLabel, stateLabel].forEach {
            $0.setContentHuggingPriority(.required, for: .horizontal)
            $0.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
            ending.addArrangedSubview($0)
        }
        machineLabel.textColor = Theme.Color.tertiaryLabel
        ending.spacing = Theme.Spacing.s
        ending.alignment = .firstBaseline
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.contentMode = .center
        [titleLabel, ending].forEach(words.addArrangedSubview)
        [faces, words, chevron].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }

        let lead = faces.leadingAnchor.constraint(equalTo: leadingAnchor)
        let middle = words.centerYAnchor.constraint(equalTo: centerYAnchor)
        self.middle = middle
        let least = heightAnchor.constraint(greaterThanOrEqualToConstant: Self.least)
        let bottomRoom = words.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
        let wordsEnd = words.trailingAnchor.constraint(equalTo: trailingAnchor)
        let wordsTop = words.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: Theme.Spacing.xs)
        let facesWidth = faces.widthAnchor.constraint(equalToConstant: Self.side)
        let facesCenter = faces.centerYAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor)
        self.lead = lead
        self.wordsEnd = wordsEnd
        self.wordsTop = wordsTop
        self.facesWidth = facesWidth
        self.facesCenter = facesCenter
        leastHeight = least
        self.bottomRoom = bottomRoom
        NSLayoutConstraint.activate([
            lead, least, bottomRoom, wordsEnd, wordsTop, facesWidth, facesCenter,
            heightAnchor.constraint(equalToConstant: 0).withPriority(.defaultLow),
            words.leadingAnchor.constraint(equalTo: faces.trailingAnchor, constant: Theme.Spacing.s),
            middle,
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            chevron.centerYAnchor.constraint(equalTo: words.centerYAnchor),
        ])
    }

    /// The type size moved: the avatar stands where the lead's own words begin at that size, the line
    /// grows with its words, and at the accessibility sizes the end takes a line of its own and the
    /// first line stands low enough for the avatar beside it.
    private func fitType() {
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let metrics = UIFontMetrics(forTextStyle: .footnote)
        lead?.constant = ChatRowContentView.textInset(for: traitCollection)
        faceSide = metrics.scaledValue(for: Self.side, compatibleWith: traitCollection).rounded()
        wordsTop?.constant = large ? faceSide * 0.4 : Theme.Spacing.xs
        words.axis = large ? .vertical : .horizontal
        words.alignment = large ? .leading : .firstBaseline
        words.spacing = large ? 0 : Theme.Spacing.s
        titleLabel.numberOfLines = large ? 3 : 1
        machineLabel.font = Theme.Ramp.font(.panelFootnote)
        stateLabel.font = Theme.Ramp.font(.panelFootnote)
    }

    private func apply() {
        guard let shown = configuration as? HomePeerLineConfiguration, shown.line != applied else { return }
        applied = shown.line
        let room = shown.closes ? Self.closing : 0
        let least = UIFontMetrics(forTextStyle: .footnote).scaledValue(for: Self.least, compatibleWith: traitCollection)
        leastHeight?.constant = least + room
        middle?.constant = -room / 2
        bottomRoom?.constant = -room
        switch shown.line {
        case .peer(let facts, _): draw(facts)
        case .foot(let foot): draw(foot)
        }
        facesCenter?.constant = -titleLabel.font.capHeight / 2
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let crowded = !hasRoomForMachine
        if machineLabel.isHidden != crowded { machineLabel.isHidden = crowded }
    }

    /// Whether the machine's name fits without costing the title a letter. It is read out either way.
    private var hasRoomForMachine: Bool {
        guard machineLabel.text != nil else { return false }
        let gap = Theme.Spacing.s
        let end = machineLabel.intrinsicContentSize.width + gap + stateLabel.intrinsicContentSize.width
        let title = words.axis == .vertical ? 0 : titleLabel.intrinsicContentSize.width + gap
        return title + end <= words.bounds.width
    }

    private func draw(_ facts: HomePeerLine) {
        let standing = facts.face.standing
        let isOver = standing == .done || standing == .offline
        faces.show([facts.face], side: faceSide)
        facesWidth?.constant = faceSide
        titleLabel.font = Theme.Ramp.font(.panelDetail)
        titleLabel.textColor = isOver ? Theme.Color.secondaryLabel : Theme.Color.label
        titleLabel.text = facts.title
        machineLabel.text = facts.machine
        stateLabel.text = facts.note
        stateLabel.textColor = standing.tone.color
        ending.isHidden = false
        chevron.image = nil
        wordsEnd?.constant = -Theme.Spacing.m
        accessibilityLabel = facts.spoken
        accessibilityValue = nil
    }

    private func draw(_ foot: PeerFoot) {
        let stand = foot.faces
        faces.show(stand, side: faceSide)
        facesWidth?.constant = PeerFacesView.width(of: stand.count, side: faceSide)
        titleLabel.font = Theme.Ramp.font(.panelFootnote)
        titleLabel.textColor = Theme.Color.secondaryLabel
        titleLabel.text = foot.title.replacingOccurrences(of: " · ", with: "\u{00A0}· ")
        machineLabel.text = nil
        stateLabel.text = nil
        ending.isHidden = true
        chevron.image = UIImage(
            systemName: foot.open ? "chevron.up" : "chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        wordsEnd?.constant = -(Theme.Spacing.m + Self.chevronWidth + Theme.Spacing.xs)
        accessibilityLabel = foot.spoken
        accessibilityValue = foot.open ? String(localized: "Expanded") : String(localized: "Collapsed")
    }
}
