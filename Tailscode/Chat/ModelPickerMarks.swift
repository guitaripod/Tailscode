import TailscodeCore
import UIKit

/// What a pick would run at, as the pill draws it: the same five bars, and the level's word in the
/// model's own spelling beside them when there is room.
private final class LevelMark: UIView {
    init(reading: ModelRowLevel, withWord: Bool) {
        let meter = EffortMeterView(reading: EffortMeterView.Reading(reading))
        let size = EffortMeterView.size
        meter.frame = CGRect(x: 0, y: (28 - size.height) / 2, width: size.width, height: size.height)
        var width = size.width
        var label: UILabel?
        if withWord, let word = reading.word {
            let text = UILabel()
            text.attributedText = ModelDialPill.effortWord(
                word, isPower: reading.isPower, font: Theme.Ramp.font(.rowMeta))
            if !reading.isPower {
                text.textColor = Theme.Color.secondaryLabel
            }
            let fitted = text.intrinsicContentSize
            text.frame = CGRect(
                x: size.width + 5, y: (28 - fitted.height) / 2, width: fitted.width, height: fitted.height)
            width += 5 + fitted.width
            label = text
        }
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: 28))
        addSubview(meter)
        if let label { addSubview(label) }
        isAccessibilityElement = false
        translatesAutoresizingMaskIntoConstraints = true
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width),
            heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

extension EffortMeterView.Reading {
    fileprivate init(_ level: ModelRowLevel) {
        self.init(
            heat: level.heat, level: level.level, isPower: level.isPower, isServer: level.isServer,
            isEmber: level.isEmber)
    }
}

/// How much a model holds over what it costs, one column down the list so the rows can be compared
/// without opening any of them.
private final class FiguresMark: UIView {
    /// `level` puts the bars of a level on the figures' first line, where a phone has no room for them
    /// beside the figures without taking it from the row's own words.
    init(_ figures: ModelRowFigures, level: ModelRowLevel? = nil) {
        let lines = [(figures.window, Theme.Color.secondaryLabel), (figures.price, Theme.Color.secondaryLabel)]
            .compactMap { text, color in text.map { ($0, color) } }
        let labels = lines.map { text, color in
            let label = UILabel()
            label.text = text
            label.textColor = color
            label.font = Theme.Ramp.font(.rowStamp)
            label.textAlignment = .right
            label.sizeToFit()
            return label
        }
        let meter = level.map { EffortMeterView(reading: EffortMeterView.Reading($0)) }
        let bars = meter == nil ? CGSize.zero : EffortMeterView.size
        let lead = labels[0].bounds.width + (meter == nil ? 0 : bars.width + 6)
        let width = ceil(max(Self.column, lead, labels.map(\.bounds.width).max() ?? 0))
        let height = labels.reduce(0) { $0 + ceil($1.bounds.height) }
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: height))
        var y: CGFloat = 0
        for label in labels {
            label.frame = CGRect(x: 0, y: y, width: width, height: ceil(label.bounds.height))
            addSubview(label)
            y = label.frame.maxY
        }
        if let meter {
            meter.frame = CGRect(
                x: width - lead, y: (labels[0].frame.height - bars.height) / 2, width: bars.width, height: bars.height)
            addSubview(meter)
        }
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The least a column is, so a short price does not pull the figures over it to another edge.
    private static let column: CGFloat = 34
}

/// The right-hand end of a row: what ran out or what it reads, where it runs, the star, and the
/// chevron —
/// laid out once, inside a width it was told about, so nothing is ever drawn on top of anything.
/// The figures stand last before the star, whatever else a row has, so they read down as one column.
/// Marks are dropped from the least decisive end rather than shrunk, and the row's own name keeps
/// whatever is left; a screen reader still hears all of them from the cell's label.
final class RowMarksView: UIView {
    private static let gap: CGFloat = 5
    private static let slotWidth: CGFloat = 15
    /// As tall as a finger needs: a press that misses the star picks the model and closes the list.
    static let height: CGFloat = 44

    init(
        row: ModelChooserRow, figures: ModelRowFigures?, slots: [ModelFact], room: CGFloat, showsLevel: Bool, star: UIView?,
        onExpand: @escaping () -> Void
    ) {
        super.init(frame: .zero)
        var tail: [UIView] = []
        if let star { tail.append(star) }
        if row.isSelected {
            let tick = UIImageView(
                image: UIImage(
                    systemName: "checkmark",
                    withConfiguration: UIImage.SymbolConfiguration(
                        pointSize: 13, weight: .semibold)))
            tick.tintColor = Theme.Color.accent
            tick.accessibilityLabel = String(localized: "Currently chosen")
            tick.frame = CGRect(x: 0, y: 0, width: 20, height: 28)
            tick.contentMode = .center
            tail.append(tick)
        }
        if row.canExpand {
            let chevron = SlopButton(type: .system)
            chevron.setImage(
                UIImage(
                    systemName: row.isExpanded ? "chevron.down" : "chevron.right",
                    withConfiguration: UIImage.SymbolConfiguration(
                        pointSize: 11, weight: .semibold)), for: .normal)
            chevron.tintColor = Theme.Color.secondaryLabel
            chevron.accessibilityLabel = String(localized: "The other providers that run it")
            chevron.frame = CGRect(x: 0, y: 0, width: 34, height: Self.height)
            chevron.addAction(UIAction { _ in onExpand() }, for: .touchUpInside)
            tail.append(chevron)
        }
        let spoken = max(0, room - tail.reduce(0) { $0 + $1.frame.width + Self.gap })

        var pieces: [UIView] = []
        let level = showsLevel ? row.reading.flatMap { $0.takesLevels ? $0 : nil } : nil
        let isTight = spoken < 150
        if let level, !isTight || figures == nil {
            pieces.append(LevelMark(reading: level, withWord: !isTight))
        }
        if let figures { pieces.append(FiguresMark(figures, level: isTight ? level : nil)) }
        if let capabilities = Self.capabilities(row: row, slots: slots) {
            pieces.append(capabilities)
        }

        var width: CGFloat = 0
        var kept: [UIView] = []
        let figure = pieces.first { $0 is FiguresMark }
        for piece in pieces {
            let size = piece.frame.width > 0 ? piece.frame.width : piece.intrinsicContentSize.width
            let next = width + size + (kept.isEmpty ? 0 : Self.gap)
            guard next <= spoken else { continue }
            width = next
            kept.append(piece)
        }

        if let figure, let at = kept.firstIndex(where: { $0 === figure }) { kept.append(kept.remove(at: at)) }

        let height = Self.height
        var x: CGFloat = 0
        for piece in kept + tail {
            let size =
                piece.frame.width > 0
                ? piece.frame.size
                : piece.intrinsicContentSize
            piece.frame = CGRect(
                x: x, y: (height - size.height) / 2, width: size.width, height: size.height)
            addSubview(piece)
            x += size.width + Self.gap
        }
        let total = max(0, x - Self.gap)
        isAccessibilityElement = false
        frame = CGRect(x: 0, y: 0, width: total, height: height)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: total),
            heightAnchor.constraint(equalToConstant: height),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// One slot per capability the catalog can tell models apart by, empty where a model lacks it,
    /// so the symbols read down the list as a column rather than a huddle that shifts per row. A model
    /// that reads nothing but words gives the room back to its own.
    private static func capabilities(row: ModelChooserRow, slots: [ModelFact]) -> UIView? {
        guard !slots.isEmpty, case .candidate = row.kind else { return nil }
        let worn = Set(row.facts.filter(\.isCapability))
        guard slots.contains(where: worn.contains) else { return nil }
        let strip = FixedWidthView(
            width: CGFloat(slots.count) * slotWidth + CGFloat(slots.count - 1) * gap, height: 18)
        var x: CGFloat = 0
        for slot in slots {
            defer { x += slotWidth + gap }
            guard worn.contains(slot) else { continue }
            let icon = UIImageView(
                image: UIImage(
                    systemName: slot.symbol,
                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .regular)))
            icon.tintColor = Theme.Color.tertiaryLabel
            icon.contentMode = .center
            icon.frame = CGRect(x: x, y: 0, width: slotWidth, height: 18)
            strip.addSubview(icon)
        }
        return strip
    }
}
