import CodingAgentKit
import TailscodeCore
import UIKit

/// One of a lead's peers under it on Home. Its identity is the peer's chat, apart from a card for
/// the same chat, and it never changes once made, for the reason ``ChatRowCard`` is one.
final class HomePeerCard: Hashable, Sendable {
    let row: SessionRowModel
    let facts: HomePeerLine
    let band: SessionSection
    let signature: Int

    init(row: SessionRowModel, facts: HomePeerLine, band: SessionSection) {
        self.row = row
        self.facts = facts
        self.band = band
        var drawn = Hasher()
        drawn.combine(facts)
        drawn.combine(band)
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

/// What stands under one lead's card: its lines, and the foot that counts the rest.
struct HomePeerGroup: Sendable {
    let lines: [HomePeerCard]
    let foot: HomePeerFootCard?

    var items: [HomeItem] { lines.map(HomeItem.peer) + (foot.map { [.peerFoot($0)] } ?? []) }
}

/// What a line under a lead draws, a peer's or the foot's.
struct HomePeerLineConfiguration: UIContentConfiguration, Equatable {
    enum Line: Equatable {
        case peer(HomePeerLine)
        case foot(PeerFoot)
    }

    let line: Line

    func makeContentView() -> any UIView & UIContentView { HomePeerLineView(configuration: self) }

    func updated(for state: any UIConfigurationState) -> HomePeerLineConfiguration { self }
}

extension HomeItem {
    /// What it draws as a line under a lead, nil for a card.
    var peerLine: HomePeerLineConfiguration.Line? {
        switch self {
        case .peer(let card): return .peer(card.facts)
        case .peerFoot(let card): return .foot(card.foot)
        default: return nil
        }
    }
}

/// A line under a lead's card: the peer's orb where the lead's words begin, its title, and at the end
/// its state in a word, with its machine before it while the title has room to be whole. It is as
/// short as its words and its least height allow, and one line at every size but the accessibility
/// ones, where the end moves under the title and both wrap.
@MainActor
final class HomePeerLineView: UIView, UIContentView {
    var configuration: any UIContentConfiguration {
        didSet { apply() }
    }

    private let orbs = PeerOrbsView()
    private let titleLabel = UILabel()
    private let machineLabel = UILabel()
    private let stateLabel = UILabel()
    private let ending = UIStackView()
    private let words = UIStackView()
    private let chevron = UIImageView()
    private var applied: HomePeerLineConfiguration.Line?
    private var orbSide = HomePeerLineView.side
    private var leastHeight: NSLayoutConstraint?
    private var lead: NSLayoutConstraint?
    private var wordsEnd: NSLayoutConstraint?
    private var wordsTop: NSLayoutConstraint?
    private var orbsWidth: NSLayoutConstraint?
    private var orbsCenter: NSLayoutConstraint?

    private static let least: CGFloat = 28
    private static let side: CGFloat = 17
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
        [orbs, words, chevron].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }

        let lead = orbs.leadingAnchor.constraint(equalTo: leadingAnchor)
        let least = heightAnchor.constraint(greaterThanOrEqualToConstant: Self.least)
        let wordsEnd = words.trailingAnchor.constraint(equalTo: trailingAnchor)
        let wordsTop = words.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: Theme.Spacing.xs)
        let orbsWidth = orbs.widthAnchor.constraint(equalToConstant: Self.side)
        let orbsCenter = orbs.centerYAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor)
        self.lead = lead
        self.wordsEnd = wordsEnd
        self.wordsTop = wordsTop
        self.orbsWidth = orbsWidth
        self.orbsCenter = orbsCenter
        leastHeight = least
        NSLayoutConstraint.activate([
            lead, least, wordsEnd, wordsTop, orbsWidth, orbsCenter,
            heightAnchor.constraint(equalToConstant: 0).withPriority(.defaultLow),
            words.leadingAnchor.constraint(equalTo: orbs.trailingAnchor, constant: Theme.Spacing.s),
            words.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    /// The type size moved: the orb stands where the lead's own words begin at that size, the line
    /// grows with its words, and at the accessibility sizes the end takes a line of its own and the
    /// first line stands low enough for the flame over it.
    private func fitType() {
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let metrics = UIFontMetrics(forTextStyle: .footnote)
        lead?.constant = ChatRowContentView.textInset(for: traitCollection)
        leastHeight?.constant = metrics.scaledValue(for: Self.least, compatibleWith: traitCollection)
        orbSide = metrics.scaledValue(for: Self.side, compatibleWith: traitCollection).rounded()
        wordsTop?.constant = large ? orbSide * 0.4 : Theme.Spacing.xs
        words.axis = large ? .vertical : .horizontal
        words.alignment = large ? .leading : .firstBaseline
        words.spacing = large ? 0 : Theme.Spacing.s
        titleLabel.numberOfLines = large ? 3 : 1
        machineLabel.font = Theme.Ramp.font(.panelFootnote)
        stateLabel.font = Theme.Ramp.font(.panelFootnote)
    }

    private func apply() {
        guard let line = (configuration as? HomePeerLineConfiguration)?.line, line != applied else { return }
        applied = line
        switch line {
        case .peer(let facts): draw(facts)
        case .foot(let foot): draw(foot)
        }
        orbsCenter?.constant = -titleLabel.font.capHeight / 2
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
        let standing = facts.orb.standing
        let isOver = standing == .done || standing == .offline
        orbs.show([facts.orb], side: orbSide)
        orbsWidth?.constant = orbSide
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
        let stand = foot.open ? [] : foot.orbs
        orbs.show(stand, side: orbSide)
        orbsWidth?.constant = PeerOrbsView.width(of: stand.count, side: orbSide)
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
