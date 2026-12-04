import CodingAgentKit
import TailscodeCore
import UIKit

/// One agent the machine's server runs, named beside its mark in its own colour.
@MainActor
final class AgentMarkChip: UIView {
    private let tint: UIColor

    init(mark: FirstRunPlan.AgentMark) {
        tint = mark.agent.brandColor
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerCurve = .continuous
        layer.borderWidth = 1

        let glyph = UIImageView(
            image: UIImage(
                systemName: mark.agent.symbolName,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        glyph.tintColor = tint
        glyph.contentMode = .center
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        glyph.setContentCompressionResistancePriority(.required, for: .horizontal)

        let name = SetupLink.label(mark.name, role: .panelFootnote, color: Theme.Color.label)
        name.numberOfLines = 1
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.75
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.setContentHuggingPriority(.required, for: .horizontal)

        let line = UIStackView(arrangedSubviews: [glyph, name])
        line.spacing = Theme.Spacing.xs
        line.alignment = .center
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        ])
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (chip: AgentMarkChip, _) in chip.applyColors()
        }
        applyColors()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    private func applyColors() {
        layer.borderColor = tint.withAlphaComponent(0.4).resolvedColor(with: traitCollection).cgColor
        backgroundColor = tint.withAlphaComponent(0.12).blended(
            over: Theme.Color.groupedSurface, traits: traitCollection)
    }
}

/// The agents one server runs, named side by side so a person sees theirs before they run
/// anything and is never asked which. The marks wrap onto another line where three do not fit
/// (an iPhone XS, a large type size) instead of running off the card.
@MainActor
final class AgentMarksRow: UIView {
    private let chips: [AgentMarkChip]
    private let centered: Bool
    private let gap = Theme.Spacing.s
    private var measured = CGSize.zero

    init(marks: [FirstRunPlan.AgentMark], centered: Bool = false) {
        chips = marks.map(AgentMarkChip.init)
        self.centered = centered
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        for chip in chips {
            chip.translatesAutoresizingMaskIntoConstraints = true
            addSubview(chip)
        }
        isAccessibilityElement = true
        accessibilityLabel = marks.map(\.name).formatted(.list(type: .and))
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (row: AgentMarksRow, _) in row.setNeedsLayout()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: measured.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        guard width > 0 else { return }
        var y: CGFloat = 0
        for line in lines(within: width) {
            let lineWidth = line.reduce(-gap) { $0 + $1.size.width + gap }
            var x = centered ? ((width - lineWidth) / 2).rounded() : 0
            for item in line {
                item.chip.frame = CGRect(
                    origin: CGPoint(x: leading(x, item.size.width, width), y: y), size: item.size)
                x += item.size.width + gap
            }
            y += (line.map(\.size.height).max() ?? 0) + gap
        }
        let height = max(0, y - gap)
        guard abs(height - measured.height) > 0.5 || width != measured.width else { return }
        measured = CGSize(width: width, height: height)
        invalidateIntrinsicContentSize()
    }

    private func lines(within width: CGFloat) -> [[(chip: AgentMarkChip, size: CGSize)]] {
        var lines: [[(chip: AgentMarkChip, size: CGSize)]] = [[]]
        var used: CGFloat = 0
        for chip in chips {
            var size = chip.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
            size.width = min(size.width.rounded(.up), width)
            size.height = size.height.rounded(.up)
            if used > 0, used + size.width > width {
                lines.append([])
                used = 0
            }
            lines[lines.count - 1].append((chip, size))
            used += size.width + gap
        }
        return lines
    }

    private func leading(_ x: CGFloat, _ itemWidth: CGFloat, _ width: CGFloat) -> CGFloat {
        effectiveUserInterfaceLayoutDirection == .rightToLeft ? width - x - itemWidth : x
    }
}

/// The agents a connected machine runs beside Claude Code, each with where it stands, in the
/// marks the machine's own Agents section draws them with.
@MainActor
final class HostedAgentsView: UIView {
    init(rows: [AgentRowReading]) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = Theme.Color.groupedBackground
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous

        let column = UIStackView(arrangedSubviews: rows.map(Self.line))
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.m),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static func line(_ row: AgentRowReading) -> UIView {
        let mark = UIImageView(image: AgentMark.image(for: row))
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.setContentCompressionResistancePriority(.required, for: .horizontal)

        let words = UIStackView(arrangedSubviews: [
            SetupLink.label(row.title, role: .panelLabel, color: Theme.Color.label),
            SetupLink.label(row.subtitle, role: .panelFootnote, color: AgentMark.tone(row.tone)),
        ])
        words.axis = .vertical
        words.spacing = 2

        let line = UIStackView(arrangedSubviews: [mark, words])
        line.spacing = Theme.Spacing.m
        line.alignment = .center
        if row.tone == .working {
            let spinner = ActivityBadgeView(pointSize: 16)
            spinner.working(true)
            spinner.setContentHuggingPriority(.required, for: .horizontal)
            words.setContentHuggingPriority(.defaultLow, for: .horizontal)
            line.addArrangedSubview(spinner)
        }
        line.isAccessibilityElement = true
        line.accessibilityLabel = "\(row.title). \(row.subtitle)"
        return line
    }
}
