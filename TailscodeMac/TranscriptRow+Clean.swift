import AppKit
import CodingAgentKit
import TailscodeCore

extension TranscriptRow {
    /// The line under a reply Clean tidied, in the dimmest ink the transcript has unless a model
    /// wrote the short version, with Show all and, once the person keeps opening this chat's
    /// replies whole, the offer of the fuller stop.
    @MainActor
    static func cleanBar(_ bar: CleanBar, context: TranscriptContext) -> NSView {
        let strip = NSStackView()
        strip.orientation = .horizontal
        strip.alignment = .firstBaseline
        strip.spacing = MacTheme.Spacing.s
        strip.translatesAutoresizingMaskIntoConstraints = false
        let words = bar.writing ? "\(bar.line) · " + Localized.text("tidying…") : bar.line
        let line = RowKit.label(
            words, font: MacTheme.Ramp.font(.rowMeta),
            color: bar.writer == nil ? MacTheme.Color.tertiaryLabel : MacTheme.Color.mark)
        line.toolTip = bar.credit
        line.lineBreakMode = .byTruncatingTail
        line.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        strip.addArrangedSubview(line)
        strip.addArrangedSubview(
            RowKit.linkButton(bar.toggleTitle) {
                CleanUnfold.toggle(bar.key, chat: bar.chat, level: bar.level)
            })
        if let offer = bar.suggestionTitle, let chat = bar.chat {
            strip.addArrangedSubview(
                RowKit.linkButton(offer) {
                    CleanUnfold.accept(chat, surface: .regular)
                    if let level = CleanChatLevels.level(for: chat) {
                        context.toast?("\(CleanSetting.current.name(of: level)) · \(level.caption)")
                    }
                })
            strip.addArrangedSubview(RowKit.linkButton(Localized.text("Not here")) { CleanUnfold.decline(chat) })
        }
        strip.setAccessibilityElement(true)
        strip.setAccessibilityRole(.group)
        strip.setAccessibilityLabel(bar.credit)
        return strip
    }

    /// The questions a tidied reply asks. The newest settled reply's are answers to press, one
    /// press sending a lone question's answer at once; an older reply's are read-only lines, so a
    /// question is never lost to a shorter stop.
    @MainActor
    static func cleanAsking(_ asking: CleanAsking, context: TranscriptContext) -> NSView {
        CleanAskingView(asking, send: context.askAgain)
    }
}

/// The buttons of a tidied reply's questions.
@MainActor
final class CleanAskingView: NSStackView {
    private let asking: CleanAsking
    private let send: ((String) -> Void)?
    private var answers: [ObjectIdentifier: (question: Int, answer: String)] = [:]

    init(_ asking: CleanAsking, send: ((String) -> Void)?) {
        self.asking = asking
        self.send = send
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = MacTheme.Spacing.s
        translatesAutoresizingMaskIntoConstraints = false
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        let picks = asking.picks
        for (index, decision) in asking.decisions.enumerated() {
            let question = RowKit.wrapping(
                CleanAsking.heading(decision), font: MacTheme.Ramp.font(.rowTitleStrong),
                color: asking.active ? MacTheme.Color.label : MacTheme.Color.secondaryLabel)
            addArrangedSubview(question)
            guard asking.active, !decision.options.isEmpty else { continue }
            let row = NSStackView()
            row.orientation = Self.fitsOnOneLine(decision) ? .horizontal : .vertical
            row.alignment = .leading
            row.spacing = MacTheme.Spacing.xs
            for option in decision.options {
                let button = AgentsOptionButton(title: option.label)
                button.chosen = picks[index] == option.answer
                button.target = self
                button.action = #selector(optionPressed(_:))
                button.toolTip = CleanAsking.accessibilityHint
                answers[ObjectIdentifier(button)] = (index, option.answer)
                row.addArrangedSubview(button)
            }
            addArrangedSubview(row)
            if row.orientation == .vertical {
                row.widthAnchor.constraint(lessThanOrEqualToConstant: 520).isActive = true
            }
        }
        guard asking.active else { return }
        let actions = NSStackView()
        actions.orientation = .horizontal
        actions.spacing = MacTheme.Spacing.m
        if !asking.sendsOnPick {
            let title = asking.sendTitle
            let button = RowKit.remedyButton(title) { [weak self] in self?.sendPicks() }
            button.isEnabled = asking.answer != nil
            actions.addArrangedSubview(button)
        }
        actions.addArrangedSubview(
            RowKit.linkButton(CleanDecisions.yourCall) { [weak self] in
                guard let self else { return }
                self.deliver(CleanDecisions.yourCallAnswer)
            })
        addArrangedSubview(actions)
    }

    private static func fitsOnOneLine(_ decision: CleanDecision) -> Bool {
        decision.options.count <= 3 && decision.options.allSatisfy { $0.label.count <= 16 }
    }

    @objc private func optionPressed(_ sender: AgentsOptionButton) {
        guard let (question, answer) = answers[ObjectIdentifier(sender)] else { return }
        MacHaptics.shared.play(.step)
        if asking.sendsOnPick {
            deliver(CleanDecisions.answer([question: answer], to: asking.decisions))
            return
        }
        CleanPicks.pick(answer, question: question, in: asking.key)
    }

    private func sendPicks() {
        guard let answer = asking.answer else { return }
        deliver(answer)
    }

    private func deliver(_ text: String) {
        send?(text)
        CleanPicks.clear(asking.key)
    }
}
