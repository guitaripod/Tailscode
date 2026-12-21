import AppKit
import CodingAgentKit
import TailscodeCore

/// A todo list's progress as a small bar: how many of an agent's steps are done, drawn from the
/// two numbers and never from a colour alone, since the count sits beside it.
@MainActor
final class AgentsTodoBar: NSView {
    var fraction: Double = 0 {
        didSet { if fraction != oldValue { needsDisplay = true } }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 40, height: 4) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2)
        MacTheme.Color.tertiaryLabel.withAlphaComponent(0.35).setFill()
        track.fill()
        var done = bounds
        done.size.width = bounds.width * CGFloat(min(max(fraction, 0), 1))
        guard done.width > 0 else { return }
        MacTheme.Color.success.setFill()
        NSBezierPath(roundedRect: done, xRadius: 2, yRadius: 2).fill()
    }
}

/// One agent a session has out, hanging under it: a subagent with what it is doing and how far
/// through its todos it is, or the background task with its age.
@MainActor
final class AgentsChildLineView: NSView {
    private let icon = NSImageView()
    private let words = NSTextField(wrappingLabelWithString: "")
    private let bar = AgentsTodoBar()
    private let count = NSTextField(labelWithString: "")
    private let age = NSTextField(labelWithString: "")
    private var startedAt: Date?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        icon.contentTintColor = MacTheme.Color.secondaryLabel
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.translatesAutoresizingMaskIntoConstraints = false
        words.maximumNumberOfLines = 2
        words.lineBreakMode = .byTruncatingTail
        words.translatesAutoresizingMaskIntoConstraints = false
        words.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        words.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        bar.setContentHuggingPriority(.required, for: .horizontal)
        for label in [count, age] {
            label.font = .monospacedDigitSystemFont(
                ofSize: MacTheme.Ramp.font(.rowStamp).pointSize, weight: .regular)
            label.textColor = MacTheme.Color.tertiaryLabel
            label.translatesAutoresizingMaskIntoConstraints = false
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        let row = NSStackView(views: [icon, words, bar, count, age])
        row.orientation = .horizontal
        row.distribution = .fill
        row.alignment = .firstBaseline
        row.spacing = MacTheme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ child: AgentChild, now: Date) {
        let background = child.kind == .background
        icon.image = NSImage(
            systemSymbolName: background ? "clock" : (child.isActive ? "circle.dotted" : "circle"),
            accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .medium))
        let text = NSMutableAttributedString(
            string: child.title,
            attributes: [
                .font: MacTheme.Ramp.font(.rowTitleStrong), .foregroundColor: MacTheme.Color.label,
            ])
        if !child.line.isEmpty {
            text.append(
                NSAttributedString(
                    string: " " + child.line,
                    attributes: [
                        .font: MacTheme.Ramp.font(.rowDetail),
                        .foregroundColor: MacTheme.Color.secondaryLabel,
                    ]))
        }
        words.attributedStringValue = text
        if let todos = child.todos {
            bar.isHidden = false
            bar.fraction = Double(todos.done) / Double(max(todos.total, 1))
            count.stringValue = AgentsWords.todos(todos)
            count.isHidden = child.line.contains(count.stringValue)
        } else {
            bar.isHidden = true
            count.isHidden = true
        }
        startedAt = child.kind == .agent ? nil : child.startedAt
        tick(now: now)
        setAccessibilityLabel(
            [child.title, child.line, child.todos.map(AgentsWords.todos), age.stringValue]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
    }

    func tick(now: Date) {
        let text = startedAt.map { AgentsWords.elapsed(now.timeIntervalSince($0)) } ?? ""
        if age.stringValue != text { age.stringValue = text }
    }
}
