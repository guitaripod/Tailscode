import CodingAgentKit
import TailscodeCore
import UIKit

/// Draws the blocks of a `FirstRunPlan` and invents no sentence. A block that did not change keeps
/// its view, so a diagnosis is not announced again and a keystroke never rebuilds the field being
/// typed in; the two views a person types into outlive every plan.
@MainActor
final class SetupBlockRenderer {
    struct Actions {
        var way: (FirstRunPlan.Way.Kind) -> Void
        var paste: (String) -> Void
        var type: (String) -> Void
        var useClipboard: () -> Void
        var send: (UIView) -> Void
        var lookAhead: () -> Void
        var remind: (SetupReminder?) -> Void
        var password: (String) -> Void
        var submit: () -> Void
        var fix: (ConnectDiagnosis.Fix) -> Void
        var signIn: () -> Void
        var connectAnyway: () -> Void
        var openTailscale: () -> Void
        var openLink: (String) -> Void
        var reveal: (UIView) -> Void
    }

    private struct Entry {
        let block: FirstRunPlan.Block
        let view: UIView
    }

    let pasteBlock = PasteBlockView()
    let passwordBlock = PasswordBlockView()
    let remedyBlock = TailscaleRemedyView()
    private let actions: Actions
    private var cache: [String: [Entry]] = [:]

    init(actions: Actions) {
        self.actions = actions
        pasteBlock.onPaste = actions.paste
        pasteBlock.onType = actions.type
        pasteBlock.onOffer = actions.useClipboard
        pasteBlock.onSubmit = actions.submit
        passwordBlock.onChange = actions.password
        passwordBlock.onSubmit = actions.submit
        remedyBlock.onOpen = actions.openTailscale
        remedyBlock.onAbout = { [actions] in actions.openLink(SetupHandoff.tailscaleDownloadURL) }
    }

    func views(for blocks: [FirstRunPlan.Block], slot: String) -> [UIView] {
        var previous = cache[slot] ?? []
        var next: [Entry] = []
        for block in blocks {
            if let index = previous.firstIndex(where: { $0.block == block }) {
                next.append(previous.remove(at: index))
                continue
            }
            switch block {
            case .paste(let paste):
                pasteBlock.apply(paste)
                previous.removeAll { $0.view === pasteBlock }
                next.append(Entry(block: block, view: pasteBlock))
            case .password(let password):
                passwordBlock.apply(password)
                previous.removeAll { $0.view === passwordBlock }
                next.append(Entry(block: block, view: passwordBlock))
            case .remedy:
                previous.removeAll { $0.view === remedyBlock }
                next.append(Entry(block: block, view: remedyBlock))
            default:
                next.append(Entry(block: block, view: make(block)))
            }
        }
        cache[slot] = next
        return next.map(\.view)
    }

    private func make(_ block: FirstRunPlan.Block) -> UIView {
        switch block {
        case .note(let text): return SetupLink.label(text)
        case .ways(let ways): return waysView(ways)
        case .paste, .password, .remedy: return UIView()
        case .agents(let rows): return HostedAgentsView(rows: rows)
        case .command(let card): return commandView(card)
        case .waiting(let text): return WaitingLineView(text: text)
        case .listening(let listening): return SetupListeningView(listening)
        case .arrival(let arrival): return SetupArrivalView(arrival)
        case .shortcuts(let ways): return SetupShortcutsView(ways, onPress: actions.way)
        case .reminder(let reminder): return SetupReminderButton.make(reminder, onChoose: actions.remind)
        case .ahead(let title): return aheadView(title)
        case .diagnosis(let diagnosis): return diagnosisView(diagnosis)
        case .link(let card):
            return LinkCardView(card: card, onConnectAnyway: actions.connectAnyway)
        case .signIn(let card): return signInView(card)
        }
    }

    private func waysView(_ ways: [FirstRunPlan.Way]) -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.s
        for way in ways {
            let row = SetupWayRow(way: way)
            row.addAction(
                UIAction { [actions] _ in
                    Theme.Haptics.tap()
                    actions.way(way.kind)
                }, for: .touchUpInside)
            stack.addArrangedSubview(row)
        }
        return stack
    }

    private func commandView(_ card: FirstRunPlan.CommandCard) -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.s
        stack.addArrangedSubview(
            SetupLink.label(card.title, role: .panelLabel, color: Theme.Color.label))
        if let place = card.place {
            let plate = SetupPlaceView(place: place, copyTitle: card.copyTitle)
            plate.onCopy = { TailscodeFunnel.commandCopied() }
            [plate, SetupLink.label(card.detail)].forEach(stack.addArrangedSubview)
        } else {
            stack.addArrangedSubview(SetupLink.label(card.detail))
        }
        if !card.agents.isEmpty {
            let marks = AgentMarksRow(marks: card.agents)
            stack.addArrangedSubview(marks)
            stack.setCustomSpacing(Theme.Spacing.m, after: marks)
        }
        let command = CommandBlockView(command: card.command, copyLabel: card.copyTitle, offersShare: false)
        command.onCopy = { TailscodeFunnel.commandCopied() }
        if let place = card.place {
            fold(command, behind: place.otherwise, in: stack)
        } else {
            stack.addArrangedSubview(command)
        }
        if let sendTitle = card.sendTitle {
            let send = Self.sendButton(title: sendTitle)
            send.addAction(
                UIAction { [actions, weak send] _ in
                    guard let send else { return }
                    Theme.Haptics.tap()
                    actions.send(send)
                }, for: .touchUpInside)
            stack.addArrangedSubview(send)
        }
        if let note = card.note {
            stack.addArrangedSubview(
                SetupLink.label(note, role: .panelFootnote, color: Theme.Color.secondaryLabel))
        }
        return stack
    }

    /// The line itself waits behind a press on a phone: the address over it is the way most people take, and what the
    /// phone is listening for has to be on the same screen.
    private func fold(_ command: UIView, behind title: String, in stack: UIStackView) {
        let button = SetupLink.button(title: title, symbol: "chevron.down")
        button.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0)
        command.isHidden = true
        button.addAction(
            UIAction { [weak button, weak command] _ in
                Theme.Haptics.tap()
                button?.isHidden = true
                command?.isHidden = false
                UIAccessibility.post(notification: .layoutChanged, argument: command)
            }, for: .touchUpInside)
        stack.addArrangedSubview(button)
        stack.addArrangedSubview(command)
    }

    private func aheadView(_ title: String) -> UIView {
        let button = SetupLink.button(title: title, symbol: "chevron.down")
        button.addAction(
            UIAction { [actions] _ in
                Theme.Haptics.tap()
                actions.lookAhead()
            }, for: .touchUpInside)
        return button
    }

    /// The command is run on another computer, so on a phone the press that matters is the one that
    /// carries it there. It is a button the width of the card, not a line of blue text under it.
    private static func sendButton(title: String) -> UIButton {
        var config = Theme.Glass.buttonConfiguration()
        config.title = title
        config.image = UIImage(
            systemName: "square.and.arrow.up",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        config.imagePadding = Theme.Spacing.s
        config.baseForegroundColor = Theme.Color.label
        config.cornerStyle = .large
        config.contentInsets = NSDirectionalEdgeInsets(top: 13, leading: 14, bottom: 13, trailing: 14)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var out = $0
            out.font = Theme.Ramp.font(.panelLabel)
            return out
        }
        return UIButton(configuration: config)
    }

    private func diagnosisView(_ diagnosis: ConnectDiagnosis) -> UIView {
        let card = DiagnosisCardView()
        card.onAction = { [actions] in actions.fix(diagnosis.fix) }
        card.show(
            diagnosis,
            tint: diagnosis.fix == .revealPassword ? Theme.Color.warning : Theme.Color.danger)
        actions.reveal(card)
        return card
    }

    private func signInView(_ sign: FirstRunPlan.SignInCard) -> UIView {
        let card = DiagnosisCardView()
        card.onAction = { [actions] in actions.signIn() }
        card.show(
            ConnectDiagnosis(
                symbol: "person.crop.circle.badge.exclamationmark", title: sign.title,
                detail: sign.detail, fix: .none, actionTitle: sign.action),
            tint: Theme.Color.warning)
        actions.reveal(card)
        return card
    }
}
