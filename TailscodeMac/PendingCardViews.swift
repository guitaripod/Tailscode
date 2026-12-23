import AppKit
import CodingAgentKit
import TailscodeCore

/// The cards a turn stops on, docked at the end of the transcript where the CLI would be sitting
/// at a prompt: an approval with its three answers on keys, and a question as a form. Both are
/// states of the conversation, not messages in it — content in the canvas, never glass.
@MainActor
enum PendingCards {
    /// - Parameter keys: the key each answer is on in the live shortcut set, by the registry's id, so
    ///   a button names the key the person bound and not the one the app shipped with.
    static func permission(
        _ request: PermissionRequest, keys: (String) -> String? = { _ in nil },
        respond: @escaping (PermissionDecision) -> Void
    ) -> NSView {
        let card = cardColumn()

        let heading = NSStackView()
        heading.orientation = .horizontal
        heading.alignment = .firstBaseline
        heading.spacing = MacTheme.Spacing.s
        heading.setHuggingPriority(.defaultHigh, for: .horizontal)
        heading.addArrangedSubview(
            RowKit.label("⏸", font: MacTheme.Ramp.font(.code), color: MacTheme.Color.warning))
        let what = request.title ?? request.toolName ?? Localized.text("a tool")
        let title = RowKit.wrapping(
            Localized.text("Allow %@?", what), font: MacTheme.Ramp.font(.cardTitle),
            color: MacTheme.Color.label)
        title.setAccessibilityRole(Self.heading)
        heading.addArrangedSubview(title)
        card.addArrangedSubview(heading)

        if let tool = request.toolName, request.title != nil, tool != request.title {
            card.addArrangedSubview(
                RowKit.label(
                    tool, font: MacTheme.Ramp.font(.toolOutput), color: MacTheme.Color.secondaryLabel))
        }

        let once = Self.answerChip(Localized.text("Allow once"), key: keys("approve.once"), accented: true) {
            respond(.once)
        }
        let always = Self.answerChip(Localized.text("Always allow"), key: keys("approve.always")) { respond(.always) }
        let deny = Self.answerChip(Localized.text("Deny"), key: keys("approve.deny")) { respond(.reject) }

        for allows in [once, always] { allows.padGround = .held }
        card.padRefusal = { respond(.reject) }

        let buttons = StarterFlow()
        buttons.centered = false
        buttons.set([once, always, deny])
        card.addArrangedSubview(buttons)
        let width = buttons.widthAnchor.constraint(
            equalTo: card.widthAnchor, constant: -(card.edgeInsets.left + card.edgeInsets.right))
        width.priority = .init(900)
        width.isActive = true
        let spoken = "\(ActivityKind.needsApproval.spoken). \(Localized.text("Allow %@?", what))"
        return Self.group(grounded(card), spoken: spoken)
    }

    /// One of the answers a card asks for, as a chip: it is as tall as its words need at any type
    /// size, and the flow it stands in breaks to a second line before it clips a word.
    private static func answerChip(
        _ title: String, key: String?, accented: Bool = false, run: @escaping () -> Void
    ) -> NSView {
        let chip = SymbolChip()
        chip.accented = accented
        chip.text = title
        chip.keyNote = key
        chip.setAccessibilityLabel(title)
        if let key { chip.setAccessibilityHelp(Localized.text("Key: %@", key)) }
        chip.onTap = run
        return chip
    }

    private static let heading = NSAccessibility.Role(rawValue: "AXHeading")

    /// A card is one stop for a screen reader that says what the turn is waiting for before it
    /// says what is on the card.
    private static func group(_ card: NSView, spoken: String) -> NSView {
        card.setAccessibilityElement(true)
        card.setAccessibilityRole(.group)
        card.setAccessibilityLabel(spoken)
        return card
    }

    /// Where the words typed for one part of a question are kept, by the ask and which part it is.
    private static func draftScope(
        of request: QuestionRequest, question: Int, in chat: SessionEntry
    ) -> DraftScope {
        .answer(
            profileID: chat.profileID, sessionID: chat.session.id, questionID: "\(request.id):\(question)")
    }

    /// The answer went out, so nothing typed for it is a draft any more.
    static func forgetDrafts(of request: QuestionRequest, in chat: SessionEntry?) {
        guard let chat else { return }
        for index in request.questions.indices {
            DraftStore.clear(draftScope(of: request, question: index, in: chat))
        }
    }

    /// One question item at a time, which keeps the single-select fast path a single click. The
    /// collected answers go out through the caller, which routes them by message or by API as the
    /// backend demands.
    ///
    /// - Parameter chat: whose conversation is being asked, so a half-typed answer of your own is
    ///   kept: the question outlives a restart because it is derived from the transcript, and the
    ///   words being written towards it have to outlive one too.
    static func question(
        _ request: QuestionRequest, in chat: SessionEntry?,
        submit: @escaping ([[String]]) -> Void
    ) -> NSView {
        let card = cardColumn()
        let collector = AnswerCollector(request: request, submit: submit)

        card.addArrangedSubview(Self.questionBadge())

        for (index, item) in request.questions.enumerated() {
            let section = NSStackView()
            section.orientation = .vertical
            section.alignment = .leading
            section.spacing = 8
            section.translatesAutoresizingMaskIntoConstraints = false
            if !item.header.isEmpty {
                let topic = RowKit.label(
                    item.header.uppercased(), font: MacTheme.Ramp.font(.sectionLabel),
                    color: MacTheme.Color.accent)
                section.addArrangedSubview(
                    TintedPill(
                        content: topic, insets: NSEdgeInsets(top: 3, left: 9, bottom: 3, right: 9)))
            }
            let asked = RowKit.wrapping(
                item.question, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label)
            asked.setAccessibilityRole(Self.heading)
            section.addArrangedSubview(asked)
            section.setCustomSpacing(10, after: asked)

            let single = !item.multiple && request.questions.count == 1
            for option in item.options {
                let row = QuestionOptionRow(
                    title: option.label, detail: option.description, multiple: item.multiple
                ) { [weak collector] in
                    guard let collector else { return }
                    if single {
                        collector.submitSingle(option.label)
                    } else {
                        collector.toggle(question: index, option: option.label)
                    }
                }
                section.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
                collector.register(question: index, option: option.label, row: row)
            }

            if item.custom || item.options.isEmpty {
                let scope = chat.map { draftScope(of: request, question: index, in: $0) }
                let field = AnswerField(
                    single: single, collector: collector, question: index, draft: scope)
                let frame = AnswerFrame(field: field)
                section.addArrangedSubview(frame)
                frame.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
                section.widthAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true
            }
            card.addArrangedSubview(section)
            let wide = section.widthAnchor.constraint(
                equalTo: card.widthAnchor, constant: -(card.edgeInsets.left + card.edgeInsets.right))
            wide.priority = .init(900)
            wide.isActive = true
        }

        if request.questions.count > 1 || request.questions.contains(where: \.multiple) {
            let answer = RowKit.ActionButton(title: Localized.text("Answer")) { [weak collector] in
                collector?.submitAll()
            }
            answer.bezelStyle = .rounded
            answer.controlSize = .large
            answer.font = MacTheme.Ramp.font(.option)
            answer.bezelColor = MacTheme.Color.accent
            answer.keyEquivalent = ""
            collector.attachSubmit(answer)
            let row = NSStackView(views: [RowKit.spacer(), answer])
            row.orientation = .horizontal
            card.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: card.widthAnchor, constant: -(card.edgeInsets.left + card.edgeInsets.right)).isActive = true
        }
        card.retainedCollector = collector
        let spoken = ([ActivityKind.needsAnswer.spoken] + request.questions.map(\.question))
            .joined(separator: ". ")
        return Self.group(grounded(card), spoken: spoken)
    }

    /// The card's own mark: a tinted badge with a question in it and the words that say who is asking.
    static func questionBadge() -> NSView {
        let symbol = NSImageView(
            image: NSImage(systemSymbolName: "questionmark", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 12, weight: .bold)) ?? NSImage())
        symbol.contentTintColor = MacTheme.Color.accent
        symbol.translatesAutoresizingMaskIntoConstraints = false
        let badge = TintedPill(content: symbol, insets: NSEdgeInsets(top: 7, left: 9, bottom: 7, right: 9))
        let title = RowKit.label(
            Localized.text("The agent has a question"), font: MacTheme.Ramp.font(.panelFootnote),
            color: MacTheme.Color.secondaryLabel)
        let row = NSStackView(views: [badge, title])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = MacTheme.Spacing.s
        return row
    }

    /// The minutes-long summarize as a card docked where the turn would be: the symbol says work,
    /// the words say what and for how long. The elapsed line is handed back so the transcript's
    /// own one-second clock can keep it honest without rebuilding the card.
    ///
    /// The bar is indeterminate because compaction reports no progress, and it is this client's
    /// own rather than AppKit's, which draws its sweep at a rate the app has no say in — a step
    /// that runs for two minutes must not keep a second tempo two rows from a badge keeping the
    /// vocabulary's.
    static func compacting(
        startedAt: Date, waiting: Bool, elapsedLabel: (NSTextField) -> Void
    ) -> NSView {
        let story = CompactionStory.running(startedAt: startedAt, waiting: waiting)
        let card = RowKit.compactionCard(story, tint: MacTheme.Color.accent)
        let sweep = ActivitySweepBar(tint: MacTheme.Color.accent)
        sweep.translatesAutoresizingMaskIntoConstraints = false
        card.addArrangedSubview(sweep)
        sweep.widthAnchor.constraint(
            equalTo: card.widthAnchor, constant: -2 * MacTheme.Spacing.m
        ).isActive = true
        if let footnote = story.footnote {
            let elapsed = RowKit.label(
                footnote, font: MacTheme.Ramp.font(.rowStamp), color: MacTheme.Color.secondaryLabel)
            card.addArrangedSubview(elapsed)
            elapsedLabel(elapsed)
        }
        return card
    }

    /// A refused compaction leads with the reason and ends on the one fact that matters: nothing
    /// was lost.
    static func compactionFailure(_ message: String) -> NSView {
        let story = CompactionStory.failed(message)
        let card = RowKit.compactionCard(story, tint: MacTheme.Color.warning)
        if let footnote = story.footnote {
            card.addArrangedSubview(
                RowKit.wrapping(
                    footnote, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel))
        }
        return card
    }

    static func cardColumn() -> CardView {
        let card = CardView()
        card.orientation = .vertical
        card.alignment = .leading
        card.spacing = MacTheme.Spacing.s + 2
        card.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.m, left: MacTheme.Spacing.m, bottom: MacTheme.Spacing.m,
            right: MacTheme.Spacing.m)
        card.translatesAutoresizingMaskIntoConstraints = false
        return card
    }

    /// The card's ground and its rule, in a view that resolves both again when the desk changes
    /// colour — a card docked at the end of a transcript nobody has touched since sunset would
    /// otherwise keep the face it was built under.
    static func grounded(_ card: CardView) -> NSView {
        GroundView(
            around: card, cornerRadius: MacTheme.Radius.card,
            fill: MacTheme.Color.subagentBackground, edge: MacTheme.Color.separator)
    }

    /// The card keeps its collector alive: buttons hold it weakly so the card's subtree owns
    /// exactly one strong reference, released when the card leaves the transcript.
    ///
    /// Every line stays inside the card's padding. A stack aligned to its leading edge only keeps
    /// a line inside its own border, so a question long enough to wrap wrapped at the border and
    /// an option too long to fit held the whole window wider instead of truncating.
    final class CardView: NSStackView, PadAsking {
        var retainedCollector: AnswerCollector?
        /// What a controller's button for no does here.
        var padRefusal: (@MainActor () -> Void)?

        override func addArrangedSubview(_ view: NSView) {
            super.addArrangedSubview(view)
            keepInside(view)
        }

        override func insertArrangedSubview(_ view: NSView, at index: Int) {
            super.insertArrangedSubview(view, at: index)
            keepInside(view)
        }

        private func keepInside(_ view: NSView) {
            view.trailingAnchor.constraint(
                lessThanOrEqualTo: trailingAnchor, constant: -edgeInsets.right
            ).isActive = true
        }
    }

    /// Selections for a multi-question or multi-select ask, kept next to the buttons that show
    /// them. Lives as long as its card does; the card is rebuilt when the ask resolves.
    @MainActor
    final class AnswerCollector {
        private let request: QuestionRequest
        private let submit: ([[String]]) -> Void
        private var chosen: [Int: [String]] = [:]
        private var custom: [Int: String] = [:]
        private var rows: [String: QuestionOptionRow] = [:]
        private weak var submitButton: NSButton?
        private var drafts: [Int: DraftScope] = [:]
        private var fields: [Int: NSTextField] = [:]

        init(request: QuestionRequest, submit: @escaping ([[String]]) -> Void) {
            self.request = request
            self.submit = submit
        }

        func register(question: Int, option: String, row: QuestionOptionRow) {
            rows["\(question):\(option)"] = row
        }

        /// The Answer button waits until there is an answer to give: an option ticked or words
        /// typed. A button that sends "(no answer)" on a bare press is a mistake with a label.
        func attachSubmit(_ button: NSButton) {
            submitButton = button
            refreshSubmit()
        }

        private func refreshSubmit() {
            submitButton?.isEnabled =
                chosen.values.contains { !$0.isEmpty } || custom.values.contains { !$0.isEmpty }
        }

        /// Which box a free-typed answer is being written into, so an option picked beside it lets
        /// its draft go.
        func register(question: Int, draft scope: DraftScope) {
            drafts[question] = scope
        }

        func register(question: Int, field: NSTextField) {
            fields[question] = field
        }

        func submitSingle(_ answer: String) { submit([[answer]]) }

        func toggle(question: Int, option: String) {
            var current = chosen[question] ?? []
            let multiple =
                request.questions.indices.contains(question) && request.questions[question].multiple
            if let index = current.firstIndex(of: option) {
                current.remove(at: index)
            } else {
                if !multiple {
                    current = []
                    discardCustom(question)
                }
                current.append(option)
            }
            chosen[question] = current
            restyle(question)
        }

        /// A single-select ask takes one answer, so choosing an option lets go of the words typed
        /// beside it — otherwise both would go out while the field still showed only one of them.
        private func discardCustom(_ question: Int) {
            custom[question] = nil
            fields[question]?.stringValue = ""
            if let scope = drafts[question] { DraftStore.clear(scope) }
        }

        func setCustom(question: Int, answer: String) {
            custom[question] = answer
            if !request.questions[question].multiple { chosen[question] = [] }
            restyle(question)
        }

        func submitAll() {
            var answers: [[String]] = []
            for index in request.questions.indices {
                var selected = chosen[index] ?? []
                if let extra = custom[index], !extra.isEmpty { selected.append(extra) }
                if selected.isEmpty { selected = [Localized.text("(no answer)")] }
                answers.append(selected)
            }
            submit(answers)
        }

        private func restyle(_ question: Int) {
            guard request.questions.indices.contains(question) else { return }
            let selected = Set(chosen[question] ?? [])
            for option in request.questions[question].options {
                rows["\(question):\(option.label)"]?.isOn = selected.contains(option.label)
            }
            refreshSubmit()
        }
    }

    /// The free-form answer: Enter submits on the single fast path, or records the text for the
    /// Answer button on a multi ask. What is typed here is also written to the draft store as it
    /// is typed, because the card is rebuilt from the transcript on every launch and an answer
    /// half-written when the app closed has nowhere else to live.
    private final class AnswerField: NSTextField, NSTextFieldDelegate {
        private let single: Bool
        private weak var collector: AnswerCollector?
        private let question: Int
        private let draft: DraftScope?

        init(single: Bool, collector: AnswerCollector, question: Int, draft: DraftScope?) {
            self.single = single
            self.collector = collector
            self.question = question
            self.draft = draft
            super.init(frame: .zero)
            placeholderString = Localized.text("Your own answer…")
            font = MacTheme.Font.body()
            translatesAutoresizingMaskIntoConstraints = false
            target = self
            action = #selector(entered)
            delegate = self
            collector.register(question: question, field: self)
            if let draft {
                collector.register(question: question, draft: draft)
                restore(DraftStore.text(for: draft), into: collector)
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        /// A restored answer has to reach the collector as well as the field: on a multi ask the
        /// Answer button reads what was collected, not what a text field happens to be showing.
        private func restore(_ text: String, into collector: AnswerCollector) {
            guard !text.isEmpty else { return }
            stringValue = text
            guard !single else { return }
            collector.setCustom(question: question, answer: text)
        }

        @objc private func entered() {
            let answer = stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !answer.isEmpty else { return }
            if single {
                collector?.submitSingle(answer)
            } else {
                collector?.setCustom(question: question, answer: answer)
            }
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            (superview as? AnswerFrame)?.focused = true
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            (superview as? AnswerFrame)?.focused = false
        }

        func controlTextDidChange(_ obj: Notification) {
            let answer = stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if let draft { DraftStore.record(answer, for: draft) }
            guard !single else { return }
            collector?.setCustom(question: question, answer: answer)
        }
    }
}
