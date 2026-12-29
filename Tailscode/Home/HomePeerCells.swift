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

/// A line under a lead's card: the peer's mark where the lead's words begin, its title, and at the
/// end what the mark cannot say. It is as short as its words and its least height allow, and one line
/// at every size but the accessibility ones, where the end moves under the title and both wrap.
@MainActor
final class HomePeerLineView: UIView, UIContentView {
    var configuration: any UIContentConfiguration {
        didSet { apply() }
    }

    private let badge = ActivityBadgeView(pointSize: markSize)
    private let titleLabel = UILabel()
    private let trailingLabel = UILabel()
    private let chevron = UIImageView()
    private let words = UIStackView()
    private var applied: HomePeerLineConfiguration.Line?
    private var leastHeight: NSLayoutConstraint?
    private var lead: NSLayoutConstraint?
    private var wordsEnd: NSLayoutConstraint?
    private var markWidth: NSLayoutConstraint?
    private var markCenter: NSLayoutConstraint?
    private var endingWidth: NSLayoutConstraint?

    private static let least: CGFloat = 32
    private static let markSize: CGFloat = 10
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
        badge.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        trailingLabel.lineBreakMode = .byTruncatingTail
        trailingLabel.setContentHuggingPriority(.required, for: .horizontal)
        trailingLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.contentMode = .center
        chevron.translatesAutoresizingMaskIntoConstraints = false
        [titleLabel, trailingLabel].forEach(words.addArrangedSubview)
        words.translatesAutoresizingMaskIntoConstraints = false
        [badge, words, chevron].forEach(addSubview)

        let lead = badge.leadingAnchor.constraint(equalTo: leadingAnchor)
        let least = heightAnchor.constraint(greaterThanOrEqualToConstant: Self.least)
        let wordsEnd = words.trailingAnchor.constraint(equalTo: trailingAnchor)
        self.lead = lead
        self.wordsEnd = wordsEnd
        let markWidth = badge.widthAnchor.constraint(equalToConstant: Self.markSize + 6)
        let markCenter = badge.centerYAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor)
        let endingWidth = trailingLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.45)
            .withPriority(.defaultHigh + 1)
        self.markWidth = markWidth
        self.markCenter = markCenter
        self.endingWidth = endingWidth
        leastHeight = least
        NSLayoutConstraint.activate([
            lead, least, heightAnchor.constraint(equalToConstant: 0).withPriority(.defaultLow),
            markWidth, markCenter,
            words.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: Theme.Spacing.xs + 2),
            words.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: Theme.Spacing.xs),
            words.centerYAnchor.constraint(equalTo: centerYAnchor),
            wordsEnd,
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    /// The type size moved: the mark stands where the lead's own words begin at that size, the line
    /// grows with its words, and at the accessibility sizes the end takes a line of its own.
    private func fitType() {
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        lead?.constant = ChatRowContentView.textInset(for: traitCollection)
        leastHeight?.constant = UIFontMetrics(forTextStyle: .footnote)
            .scaledValue(for: Self.least, compatibleWith: traitCollection)
        let mark = UIFontMetrics(forTextStyle: .footnote)
            .scaledValue(for: Self.markSize, compatibleWith: traitCollection)
        badge.resize(to: mark)
        markWidth?.constant = mark + 6
        endingWidth?.isActive = !large
        words.axis = large ? .vertical : .horizontal
        words.alignment = large ? .leading : .firstBaseline
        words.spacing = large ? 0 : Theme.Spacing.s
        titleLabel.numberOfLines = large ? 3 : 1
        trailingLabel.numberOfLines = large ? 2 : 1
        trailingLabel.font = Theme.Ramp.font(.panelFootnote)
    }

    private func apply() {
        guard let line = (configuration as? HomePeerLineConfiguration)?.line, line != applied else { return }
        applied = line
        switch line {
        case .peer(let facts): draw(facts)
        case .foot(let foot): draw(foot)
        }
        markCenter?.constant = -titleLabel.font.capHeight / 2
    }

    private func draw(_ facts: HomePeerLine) {
        badge.show(facts.icon, spoken: nil)
        titleLabel.font = Theme.Ramp.font(.panelDetail)
        titleLabel.textColor =
            facts.standing == .done || facts.standing == .offline ? Theme.Color.secondaryLabel : Theme.Color.label
        titleLabel.text = facts.title
        let ending = NSMutableAttributedString()
        if let note = facts.note {
            ending.append(NSAttributedString(string: note, attributes: [.foregroundColor: facts.icon.tone.color]))
        }
        if let machine = facts.machine {
            ending.append(
                NSAttributedString(
                    string: (facts.note == nil ? "" : " · ") + machine,
                    attributes: [.foregroundColor: Theme.Color.tertiaryLabel]))
        }
        trailingLabel.attributedText = ending
        trailingLabel.isHidden = ending.length == 0
        chevron.image = nil
        wordsEnd?.constant = -Theme.Spacing.m
        accessibilityLabel = facts.spoken
        accessibilityValue = nil
    }

    private func draw(_ foot: PeerFoot) {
        badge.show(ActivityIcon(symbol: "person.2", glyph: "", tone: .quiet, motion: .still), spoken: nil)
        titleLabel.font = Theme.Ramp.font(.panelFootnote)
        titleLabel.textColor = Theme.Color.secondaryLabel
        titleLabel.text = foot.title
        trailingLabel.attributedText = nil
        trailingLabel.isHidden = true
        chevron.image = UIImage(
            systemName: foot.open ? "chevron.up" : "chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        wordsEnd?.constant = -(Theme.Spacing.m + Self.chevronWidth + Theme.Spacing.xs)
        accessibilityLabel = foot.spoken
        accessibilityValue = foot.open ? String(localized: "Expanded") : String(localized: "Collapsed")
    }
}
