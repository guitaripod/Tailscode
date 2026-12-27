import AppKit
import TailscodeCore

/// The lines above the box while it holds chips (docs/model-swarm.md §3.3): who leads and where
/// each peer runs, or which chats may be read and asked (docs/chat-links.md §4.2), then what stops or
/// changes the send. At most three, small, the names strong.
@MainActor
final class PeerLinesView: NSView {
    private let column = NSStackView()
    private lazy var beta = BetaBadge(feature: .peers, reportLines: { [weak self] in
        (self?.shown ?? []).map(\.text)
    })

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 0
        column.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private(set) var shown: [PeerLine] = []

    /// Whether the first line wears the beta mark.
    var marked: Bool { !isHidden && beta.superview != nil }

    func show(_ lines: [PeerLine]) {
        guard lines != shown else { return }
        shown = lines
        for view in column.arrangedSubviews {
            column.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for (index, line) in lines.prefix(PeerLine.limit).enumerated() {
            column.addArrangedSubview(index == 0 && line.kind != .asks ? marked(row(line)) : row(line))
        }
        isHidden = lines.isEmpty
        setAccessibilityElement(!lines.isEmpty)
        setAccessibilityLabel(lines.map(\.text).joined(separator: ". "))
    }

    private func row(_ line: PeerLine) -> NSView {
        let glyph = RowKit.label(line.symbol, font: Self.font, color: Self.glyphColor(line.kind))
        glyph.alignment = .center
        glyph.widthAnchor.constraint(equalToConstant: 12).isActive = true
        let words = NSMutableAttributedString()
        for piece in line.pieces {
            words.append(
                NSAttributedString(
                    string: piece.text,
                    attributes: [
                        .font: piece.strong ? Self.strong : Self.font,
                        .foregroundColor: piece.strong ? NSColor.labelColor : NSColor.secondaryLabelColor,
                    ]))
        }
        let text = NSTextField(labelWithAttributedString: words)
        text.lineBreakMode = .byTruncatingTail
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [glyph, text])
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6
        row.heightAnchor.constraint(equalToConstant: 16).isActive = true
        return row
    }

    /// The line that says who a model works for with the beta mark at its end, since this is where a
    /// person meets peers.
    private func marked(_ line: NSView) -> NSView {
        let row = NSStackView(views: [line, beta])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private static let font = NSFont.systemFont(ofSize: 12)
    private static let strong = NSFont.systemFont(ofSize: 12, weight: .semibold)

    /// The glyph is quiet unless the line stops the send or names a machine that is away.
    private static func glyphColor(_ kind: PeerLine.Kind) -> NSColor {
        switch kind {
        case .unready: return MacTheme.Color.danger
        case .noCheckout, .away: return MacTheme.Color.warning
        default: return NSColor.tertiaryLabelColor
        }
    }
}
