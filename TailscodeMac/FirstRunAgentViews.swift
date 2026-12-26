import AppKit
import CodingAgentKit
import TailscodeCore

/// The agents one server runs, side by side as marks in their own colours, so a person sees
/// theirs named beside the one command and is never asked which.
@MainActor
final class FirstRunAgentMarks: NSStackView {
    /// - Parameter centered: on the row's axis, as the welcome sets everything; leading otherwise.
    init(marks: [FirstRunPlan.AgentMark], centered: Bool = false) {
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = MacTheme.Spacing.s
        translatesAutoresizingMaskIntoConstraints = false
        let leading = RowKit.spacer()
        let trailing = RowKit.spacer()
        if centered { addArrangedSubview(leading) }
        marks.forEach { addArrangedSubview(Self.chip($0)) }
        addArrangedSubview(trailing)
        if centered { leading.widthAnchor.constraint(equalTo: trailing.widthAnchor).isActive = true }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(marks.map(\.name).formatted(.list(type: .and)))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static func chip(_ mark: FirstRunPlan.AgentMark) -> NSView {
        let scale = MacTheme.UIScale.factor
        let tint = MacTheme.Color.brand(mark.agent)
        let glyph = NSImageView()
        glyph.image = NSImage(
            systemSymbolName: MacTheme.brandSymbol(mark.agent), accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11 * scale, weight: .semibold))
        glyph.contentTintColor = tint
        glyph.translatesAutoresizingMaskIntoConstraints = false
        glyph.setAccessibilityElement(false)
        let name = RowKit.label(
            mark.name, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.label)
        let chip = NSStackView(views: [glyph, name])
        chip.orientation = .horizontal
        chip.spacing = MacTheme.Spacing.xs
        chip.edgeInsets = NSEdgeInsets(top: 4, left: 9, bottom: 4, right: 10)
        chip.translatesAutoresizingMaskIntoConstraints = false
        chip.setHuggingPriority(.required, for: .horizontal)
        RowKit.ground(
            behind: chip, fill: tint.withAlphaComponent(0.14), stroke: tint.withAlphaComponent(0.4),
            radius: (11 * scale).rounded())
        chip.heightAnchor.constraint(equalTo: name.heightAnchor, constant: 8).isActive = true
        return chip
    }
}

/// The agents a connected machine runs beside Claude Code, each as its own Agents section draws
/// it, with nothing to press: an agent that wants something is set up from that section.
@MainActor
enum FirstRunHostedAgents {
    static func card(_ rows: [AgentRowReading]) -> NSView {
        let box = FillingStack(topDown: true)
        box.spacing = MacTheme.Spacing.xs
        box.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        RowKit.ground(
            behind: box, fill: MacTheme.Color.codeBackground, stroke: MacTheme.Color.separator, radius: 8)
        rows.forEach { box.addArrangedSubview(AgentLineView(row: $0, showsPress: false) { _ in }) }
        return box
    }
}
