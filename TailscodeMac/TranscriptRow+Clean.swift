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

    /// The questions a tidied reply asks. The newest settled reply's are a question card like the
    /// one an agent's own question tool raises, one press sending a lone question's answer at
    /// once; an older reply's are read-only lines, so a question is never lost to a shorter stop.
    @MainActor
    static func cleanAsking(_ asking: CleanAsking, context: TranscriptContext) -> NSView {
        guard asking.active else { return CleanAskingCard.askedBefore(asking) }
        return CleanAskingCard.card(asking, send: context.askAgain)
    }
}

/// A tidied reply's questions as a question card: the badge, each question's topic in a capsule
/// and its answers as tiles, then Send under several questions and Your call.
@MainActor
enum CleanAskingCard {
    static func card(_ asking: CleanAsking, send: ((String) -> Void)?) -> NSView {
        let deliver: (String) -> Void = { text in
            send?(text)
            CleanPicks.clear(asking.key)
        }
        let card = PendingCards.cardColumn()
        card.spacing = MacTheme.Spacing.m
        card.addArrangedSubview(PendingCards.questionBadge())
        let picks = asking.picks
        for (index, decision) in asking.decisions.enumerated() {
            let section = Self.section(decision, chosen: picks[index]) { answer in
                MacHaptics.shared.play(.step)
                if asking.sendsOnPick {
                    deliver(CleanDecisions.answer([index: answer], to: asking.decisions))
                } else {
                    CleanPicks.pick(answer, question: index, in: asking.key)
                }
            }
            card.addArrangedSubview(section)
            let wide = section.widthAnchor.constraint(
                equalTo: card.widthAnchor, constant: -(card.edgeInsets.left + card.edgeInsets.right))
            wide.priority = .init(900)
            wide.isActive = true
        }
        card.addArrangedSubview(Self.actions(asking, deliver: deliver))
        let grounded = PendingCards.grounded(card)
        grounded.setAccessibilityElement(true)
        grounded.setAccessibilityRole(.group)
        grounded.setAccessibilityLabel(
            ([ActivityKind.needsAnswer.spoken] + asking.decisions.map(\.question)).joined(separator: ". "))
        return grounded
    }

    /// One question: its topic, the question itself and its answers as tiles, side by side when
    /// they are a few short words each and stacked otherwise, the one picked marked.
    private static func section(
        _ decision: CleanDecision, chosen: String?, pick: @escaping (String) -> Void
    ) -> NSStackView {
        let section = NSStackView()
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 8
        section.translatesAutoresizingMaskIntoConstraints = false
        if let topic = decision.topic {
            let words = RowKit.label(
                topic.uppercased(), font: MacTheme.Ramp.font(.sectionLabel), color: MacTheme.Color.accent)
            section.addArrangedSubview(
                TintedPill(content: words, insets: NSEdgeInsets(top: 3, left: 9, bottom: 3, right: 9)))
        }
        let asked = RowKit.wrapping(decision.asked, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label)
        section.addArrangedSubview(asked)
        section.setCustomSpacing(10, after: asked)
        guard !decision.options.isEmpty else { return section }
        let rows = decision.options.map { option in
            let row = QuestionOptionRow(title: option.label, detail: "", multiple: false) { pick(option.answer) }
            row.isOn = option.answer == chosen
            row.toolTip = CleanAsking.accessibilityHint
            return row
        }
        let short = decision.options.count <= 3 && decision.options.allSatisfy { $0.label.count <= 16 }
        let holder = NSStackView(views: rows)
        holder.orientation = short ? .horizontal : .vertical
        holder.distribution = short ? .fillEqually : .fill
        holder.alignment = short ? .centerY : .leading
        holder.spacing = 8
        holder.translatesAutoresizingMaskIntoConstraints = false
        section.addArrangedSubview(holder)
        holder.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        if !short { rows.forEach { $0.widthAnchor.constraint(equalTo: holder.widthAnchor).isActive = true } }
        return section
    }

    /// Send under several questions, lit once one has an answer, and Your call, which hands every
    /// question back to the agent.
    private static func actions(_ asking: CleanAsking, deliver: @escaping (String) -> Void) -> NSView {
        let actions = NSStackView()
        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = MacTheme.Spacing.m
        actions.addArrangedSubview(
            RowKit.linkButton(CleanDecisions.yourCall) { deliver(CleanDecisions.yourCallAnswer) })
        guard !asking.sendsOnPick else { return actions }
        let send = RowKit.ActionButton(title: asking.sendTitle) {
            guard let answer = asking.answer else { return }
            deliver(answer)
        }
        send.bezelStyle = .rounded
        send.controlSize = .large
        send.font = MacTheme.Ramp.font(.option)
        send.bezelColor = MacTheme.Color.accent
        send.keyEquivalent = ""
        send.isEnabled = !asking.picks.isEmpty
        actions.insertArrangedSubview(send, at: 0)
        return actions
    }

    /// An older reply's questions, as the lines they were: the conversation has moved past them.
    static func askedBefore(_ asking: CleanAsking) -> NSView {
        let lines = NSStackView()
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = MacTheme.Spacing.s
        lines.translatesAutoresizingMaskIntoConstraints = false
        for decision in asking.decisions {
            lines.addArrangedSubview(
                RowKit.wrapping(
                    CleanAsking.heading(decision), font: MacTheme.Ramp.font(.rowTitleStrong),
                    color: MacTheme.Color.secondaryLabel))
        }
        return lines
    }
}
