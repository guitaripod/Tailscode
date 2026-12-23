import AppKit
import TailscodeCore

/// What the next key can be, at the window's foot, for a hand that pressed the first key of a sequence and
/// stopped. One that goes on never sees it.
@MainActor
final class KeyCardView {
    private var token = 0
    private var card: NSView?

    var isUp: Bool { card != nil }

    /// Follows a sequence: a first key brings the card up after a moment, and anything that ends the
    /// sequence takes it away at once.
    func follow(
        _ pending: [KeyChord], in window: NSWindow?, continuations: @escaping @MainActor () -> [KeyContinuation]
    ) {
        token += 1
        guard !pending.isEmpty else { return leave() }
        let mine = token
        let host = window.map(WeakBox.init)
        DispatchQueue.main.asyncAfter(deadline: .now() + KeyPace.continuations) { [weak self] in
            MainThread.call {
                guard let self, self.token == mine, let window = host?.value else { return }
                self.show(pending, continuations(), in: window)
            }
        }
    }

    /// The words on it that do not show whole or stand on its edge, for a check.
    var cut: [String] {
        guard let card else { return [] }
        card.layoutSubtreeIfNeeded()
        func labels(_ view: NSView) -> [NSTextField] { [view as? NSTextField].compactMap { $0 } + view.subviews.flatMap(labels) }
        return labels(card).filter {
            $0.bounds.width < $0.fittingSize.width.rounded(.down) || $0.convert($0.bounds, to: card).maxX > card.bounds.maxX - 8
        }.map(\.stringValue)
    }

    private func leave() {
        guard let card else { return }
        card.removeFromSuperview()
        self.card = nil
        KeyLayer.shared.refresh()
    }

    private func show(_ pending: [KeyChord], _ next: [KeyContinuation], in window: NSWindow) {
        leave()
        guard !next.isEmpty, let host = window.contentView else { return }
        let head = NSStackView(views: [Keycaps.pressed(pending), Self.label(Localized.text("then"), dim: true)])
        head.spacing = MacTheme.Spacing.s
        let lines = Self.columns(of: next, in: host.bounds.width - 72)
        let column = NSStackView(views: [head, lines])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = MacTheme.Spacing.s
        column.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.m, left: MacTheme.Spacing.l, bottom: MacTheme.Spacing.m, right: 0)
        column.translatesAutoresizingMaskIntoConstraints = false
        for part in [head, lines] {
            part.trailingAnchor.constraint(lessThanOrEqualTo: column.trailingAnchor, constant: -MacTheme.Spacing.l).isActive = true
        }
        let glass = MacTheme.glass(around: column)
        host.addSubview(glass, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            glass.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            glass.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -24),
            glass.widthAnchor.constraint(lessThanOrEqualTo: host.widthAnchor, constant: -32),
        ])
        card = glass
        KeyLayer.shared.refresh()
        guard MotionBudget.animationAllowed else { return }
        glass.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.1
            glass.animator().alphaValue = 1
        }
    }

    private static func columns(of next: [KeyContinuation], in room: CGFloat) -> NSView {
        let apart: CGFloat = 28
        let inside: CGFloat = 10
        let lines = next.map { (keys: Keycaps.either(Array($0.chords.prefix(2))), title: label($0.title, dim: false)) }
        let sizes = lines.map { (keys: $0.keys.intrinsicContentSize, title: whole($0.title)) }
        let widths = sizes.map { KeyCardGrid.Line(keys: $0.keys.width, title: $0.title.width) }
        let pitch = (sizes.map { max($0.keys.height, $0.title.height) }.max() ?? 0) + 3
        let page = Page()
        var x: CGFloat = 0
        var rows = 0
        for members in KeyCardGrid.columns(widths, in: room, apart: apart, inside: inside) {
            let keys = members.map { widths[$0].keys }.max() ?? 0
            for (row, index) in members.enumerated() {
                let middle = (CGFloat(row) + 0.5) * pitch
                lines[index].keys.frame = NSRect(
                    x: x + keys - sizes[index].keys.width, y: round(middle - sizes[index].keys.height / 2),
                    width: sizes[index].keys.width, height: sizes[index].keys.height)
                lines[index].title.frame = NSRect(
                    x: x + keys + inside, y: round(middle - sizes[index].title.height / 2), width: sizes[index].title.width,
                    height: sizes[index].title.height)
                page.addSubview(lines[index].keys)
                page.addSubview(lines[index].title)
            }
            x += keys + inside + (members.map { widths[$0].title }.max() ?? 0) + apart
            rows = max(rows, members.count)
        }
        page.widthAnchor.constraint(equalToConstant: ceil(x - apart)).isActive = true
        page.heightAnchor.constraint(equalToConstant: ceil(CGFloat(rows) * pitch)).isActive = true
        return page
    }

    /// The room a label takes when it is set down by hand. What it calls its own size leaves out the edge
    /// it keeps on either side, and a label a point short of its words shows fewer of them.
    private static func whole(_ label: NSTextField) -> NSSize {
        let size = label.fittingSize
        return NSSize(width: ceil(size.width), height: ceil(size.height))
    }

    /// Rows set down from the top.
    private final class Page: NSView {
        override var isFlipped: Bool { true }
    }

    private static func label(_ words: String, dim: Bool) -> NSTextField {
        let label = NSTextField(labelWithString: words)
        label.font = MacTheme.Ramp.font(.panelLabel)
        label.textColor = dim ? MacTheme.Color.onGlassSecondary : MacTheme.Color.onGlass
        label.lineBreakMode = .byTruncatingTail
        return label
    }
}
