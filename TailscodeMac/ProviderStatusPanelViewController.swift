import AppKit
import MidgarCore
import TailscodeCore

/// What the chat's provider says on its own status page, in a popover off the band's fact: the
/// company's headline in a card toned by how bad it is, the parts of the page this chat runs
/// through with their states, and the company's newest updates in its own words, with the page
/// itself one click away. Trying again is the failed turn's own card in the transcript, so this
/// only tells.
final class ProviderStatusPanelViewController: NSViewController {
    private let outage: ProviderOutage
    private static let width: CGFloat = 400
    private static let shownUpdates = 4

    init(outage: ProviderOutage) {
        self.outage = outage
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidAppear() {
        super.viewDidAppear()
        MidgarSignals.noteScreen("provider-status", feature: true)
    }

    static func color(_ tone: StatusTone) -> NSColor {
        switch tone {
        case .fine: return MacTheme.Color.success
        case .quiet: return MacTheme.Color.info
        case .attention: return MacTheme.Color.warning
        case .danger: return MacTheme.Color.danger
        }
    }

    private var textWidth: CGFloat { Self.width - MacTheme.Spacing.m * 2 - MacTheme.Spacing.s * 2 - 12 }

    override func loadView() {
        let column = FillingStack()
        column.spacing = MacTheme.Spacing.s
        column.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.m, left: MacTheme.Spacing.m, bottom: MacTheme.Spacing.m,
            right: MacTheme.Spacing.m)
        column.translatesAutoresizingMaskIntoConstraints = false

        column.addArrangedSubview(hero())
        if !outage.parts.isEmpty { column.addArrangedSubview(parts()) }
        if let incident = outage.incident, !incident.updates.isEmpty {
            column.addArrangedSubview(timeline(incident))
        }
        column.addArrangedSubview(footer())

        let clip = RowKit.FlippedClip()
        clip.drawsBackground = false
        let scroll = NSScrollView()
        scroll.contentView = clip
        scroll.documentView = column
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(scroll)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            column.topAnchor.constraint(equalTo: clip.topAnchor),
            column.widthAnchor.constraint(equalTo: clip.widthAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            container.widthAnchor.constraint(equalToConstant: Self.width),
            scroll.heightAnchor.constraint(lessThanOrEqualToConstant: 560),
        ])
        let fit = scroll.heightAnchor.constraint(equalTo: column.heightAnchor)
        fit.priority = .defaultHigh
        fit.isActive = true
        view = container
    }

    private func wrapping(_ text: String, style: TypeRole, color: NSColor) -> NSTextField {
        let label = RowKit.wrapping(text, font: MacTheme.Ramp.font(style), color: color)
        label.preferredMaxLayoutWidth = textWidth
        return label
    }

    /// The company, the state as a pill, the headline, and when it began and last moved, on a card
    /// edged in the state's own colour.
    private func hero() -> NSView {
        let tone = Self.color(outage.tone)
        let company = RowKit.label(
            outage.page.company.uppercased(), font: MacTheme.Ramp.font(.sectionLabel),
            color: MacTheme.Color.secondaryLabel)
        let pill = Pill(text: outage.stateWords, color: tone)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let top = NSStackView(views: [company, spacer, pill])
        top.orientation = .horizontal
        top.alignment = .centerY
        top.translatesAutoresizingMaskIntoConstraints = false

        let headline = wrapping(outage.headline, style: .panelTitle, color: MacTheme.Color.label)
        let stage = wrapping(
            [outage.stageLine(), outage.sinceLine()].compactMap { $0 }.joined(separator: " · "),
            style: .panelDetail, color: MacTheme.Color.secondaryLabel)
        let card = card(views: [top, headline, stage])
        card.layer?.backgroundColor = tone.withAlphaComponent(0.08).cgColor
        let edge = NSView()
        edge.wantsLayer = true
        edge.layer?.backgroundColor = tone.cgColor
        edge.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(edge)
        NSLayoutConstraint.activate([
            edge.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            edge.topAnchor.constraint(equalTo: card.topAnchor),
            edge.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            edge.widthAnchor.constraint(equalToConstant: 3),
            top.widthAnchor.constraint(equalToConstant: textWidth),
        ])
        return card
    }

    /// The parts of the page this chat runs through, each with a dot in its own state's colour.
    private func parts() -> NSView {
        var rows: [NSView] = [
            RowKit.label(
                Localized.text("What this chat runs through"), font: MacTheme.Ramp.font(.panelLabel),
                color: MacTheme.Color.label)
        ]
        for part in outage.parts {
            let color = Self.color(part.health.tone)
            let dot = Dot(color: color)
            let name = RowKit.label(part.name, font: MacTheme.Ramp.font(.panelDetail), color: MacTheme.Color.label)
            let state = RowKit.label(part.health.words, font: MacTheme.Ramp.font(.panelDetail), color: color)
            state.setContentCompressionResistancePriority(.required, for: .horizontal)
            let spacer = NSView()
            spacer.setContentHuggingPriority(.init(1), for: .horizontal)
            let row = NSStackView(views: [dot, name, spacer, state])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = MacTheme.Spacing.s
            row.translatesAutoresizingMaskIntoConstraints = false
            row.widthAnchor.constraint(equalToConstant: textWidth).isActive = true
            rows.append(row)
        }
        return card(views: rows)
    }

    /// The company's own words, newest first, each under its stage and age, on a thin rail that is
    /// coloured for the newest and quiet for the rest.
    private func timeline(_ incident: StatusReport.Incident) -> NSView {
        var rows: [NSView] = [
            RowKit.label(
                Localized.text("From %@", outage.page.company), font: MacTheme.Ramp.font(.panelLabel),
                color: MacTheme.Color.label)
        ]
        for (index, update) in incident.updates.prefix(Self.shownUpdates).enumerated() {
            let phase = RowKit.label(
                ProviderOutage.phaseWords(update.phase) ?? Localized.text("Update"),
                font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
            let when = RowKit.label(
                ProviderOutage.ago(update.at), font: MacTheme.Ramp.font(.metricLabel),
                color: MacTheme.Color.secondaryLabel)
            when.setContentCompressionResistancePriority(.required, for: .horizontal)
            let spacer = NSView()
            spacer.setContentHuggingPriority(.init(1), for: .horizontal)
            let head = NSStackView(views: [phase, spacer, when])
            head.orientation = .horizontal
            head.alignment = .firstBaseline
            head.translatesAutoresizingMaskIntoConstraints = false
            let body = wrapping(update.body, style: .panelDetail, color: MacTheme.Color.secondaryLabel)
            body.preferredMaxLayoutWidth = textWidth - 12
            let text = NSStackView(views: [head, body])
            text.orientation = .vertical
            text.alignment = .leading
            text.spacing = 2
            text.translatesAutoresizingMaskIntoConstraints = false
            head.widthAnchor.constraint(equalTo: text.widthAnchor).isActive = true

            let rail = NSView()
            rail.wantsLayer = true
            rail.layer?.cornerRadius = 1
            rail.layer?.backgroundColor =
                (index == 0 ? Self.color(outage.tone) : MacTheme.Color.separator).cgColor
            rail.translatesAutoresizingMaskIntoConstraints = false
            let row = NSStackView(views: [rail, text])
            row.orientation = .horizontal
            row.alignment = .top
            row.spacing = MacTheme.Spacing.s
            row.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                rail.widthAnchor.constraint(equalToConstant: 2),
                rail.heightAnchor.constraint(equalTo: text.heightAnchor),
                row.widthAnchor.constraint(equalToConstant: textWidth),
            ])
            rows.append(row)
        }
        return card(views: rows)
    }

    private func footer() -> NSView {
        let link = NSButton(
            title: Localized.text("Open %@", outage.page.host) + " ↗", target: self, action: #selector(openPage))
        link.isBordered = false
        link.font = MacTheme.Ramp.font(.panelLabel)
        link.contentTintColor = MacTheme.Color.accent
        link.attributedTitle = NSAttributedString(
            string: link.title,
            attributes: [.foregroundColor: MacTheme.Color.accent, .font: MacTheme.Ramp.font(.panelLabel)])
        link.translatesAutoresizingMaskIntoConstraints = false
        return link
    }

    @objc private func openPage() {
        NSWorkspace.shared.open(outage.link)
        view.window?.performClose(nil)
    }

    private func card(views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = MacTheme.Spacing.s
        stack.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.s, left: MacTheme.Spacing.s + 4, bottom: MacTheme.Spacing.s,
            right: MacTheme.Spacing.s)
        stack.wantsLayer = true
        stack.layer?.cornerRadius = MacTheme.Radius.control
        stack.layer?.masksToBounds = true
        stack.layer?.backgroundColor = MacTheme.Color.canvasRaised.cgColor
        return stack
    }

    /// A state's name in a rounded outline of its own colour.
    private final class Pill: NSView {
        init(text: String, color: NSColor) {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.cornerRadius = 9
            layer?.borderWidth = 1
            layer?.borderColor = color.withAlphaComponent(0.5).cgColor
            let label = RowKit.label(text, font: MacTheme.Ramp.font(.metricLabel), color: color)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            addSubview(label)
            translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
                label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
                label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
                label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }
    }

    /// An eight-point disc.
    private final class Dot: NSView {
        init(color: NSColor) {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.cornerRadius = 4
            layer?.backgroundColor = color.cgColor
            translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                widthAnchor.constraint(equalToConstant: 8), heightAnchor.constraint(equalToConstant: 8),
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }
    }
}
