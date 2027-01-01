import CodingAgentKitApple
import MidgarCore
import TailscodeCore
import UIKit

/// The setup Ironwit's offer opens, as a sheet of pages: Find, Try, Use. Every page is
/// `YourModelSetup`'s state drawn again, so the sheet holds no decisions of its own; the way
/// forward sits at the bottom under the thumb, whatever the page grew to.
@MainActor
final class YourModelSetupViewController: UIViewController, UITextFieldDelegate {
    private let setup = YourModelSetup()
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let footer = UIStackView()
    private let addressField = UITextField()
    private let modelField = UITextField()
    private var profiles: [ConnectionProfile] = []
    private var drawn: YourModelSetup.State?

    /// Opens the setup over whatever is in front.
    static func present() {
        let root = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?
            .rootViewController
        guard let root else { return }
        let page = YourModelSetupViewController()
        let navigation = UINavigationController(rootViewController: page)
        navigation.modalPresentationStyle = .pageSheet
        navigation.sheetPresentationController?.detents = [.large()]
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        root.frontmostPresented.present(navigation, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = YourModelSetupWords.windowTitle
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.close() })
        build()
        setup.onChange = { [weak self] state in
            DispatchQueue.main.async { [weak self] in self?.draw(state) }
        }
        draw(setup.state)
        look()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("model_setup", feature: true)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || navigationController?.isBeingDismissed == true else { return }
        setup.cancelFetch()
    }

    private func build() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        footer.axis = .vertical
        footer.spacing = Theme.Spacing.s
        footer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(footer)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -Theme.Spacing.s),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Theme.Spacing.l),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.l),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: Theme.Spacing.l),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -Theme.Spacing.l),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 640),
            footer.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: Theme.Spacing.l),
            footer.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -Theme.Spacing.l),
            footer.bottomAnchor.constraint(equalTo: view.keyboardTopAnchor, constant: -Theme.Spacing.m),
        ])
        for field in [addressField, modelField] {
            field.borderStyle = .roundedRect
            field.font = Theme.Ramp.font(.cardBody)
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.spellCheckingType = .no
            field.clearButtonMode = .whileEditing
            field.delegate = self
            field.addAction(UIAction { [weak self] _ in self?.typed() }, for: .editingChanged)
        }
        addressField.keyboardType = .URL
        addressField.returnKeyType = .search
        addressField.placeholder = YourModelSetupWords.addressPlaceholder
        addressField.accessibilityLabel = YourModelSetupWords.addressLabel
        modelField.returnKeyType = .done
        modelField.placeholder = YourModelSetupWords.modelPlaceholder
        modelField.accessibilityLabel = YourModelSetupWords.modelLabel
    }

    private func look() {
        profiles = ConnectionController.shared.profiles
        setup.look(StudioPlatform.modelPlaces())
    }

    private func close() {
        setup.cancelFetch()
        navigationController?.dismiss(animated: true)
    }

    private func draw(_ state: YourModelSetup.State) {
        if let drawn, drawn.page == .manual, state.page == .manual, drawn.check == state.check {
            self.drawn = state
            return
        }
        drawn = state
        for view in stack.arrangedSubviews + footer.arrangedSubviews { view.removeFromSuperview() }
        stack.addArrangedSubview(stages(state.page))
        switch state.page {
        case .looking: drawLooking(state)
        case .pick: drawPick(state)
        case .getOne: drawGetOne(state)
        case .manual: drawManual(state)
        case .trying: drawTrying(state)
        case .done:
            MidgarSignals.noteScreen("model_setup_done")
            Theme.Haptics.tap()
            close()
        }
    }

    private func stages(_ page: YourModelSetup.Page) -> UIView {
        let current = YourModelSetupWords.stage(page)
        let line = NSMutableAttributedString()
        for (index, name) in YourModelSetupWords.stageNames.enumerated() {
            if index > 0 {
                line.append(NSAttributedString(
                    string: "  ›  ", attributes: Theme.Ramp.attributes(.panelFootnote, color: Theme.Color.tertiaryLabel)))
            }
            let role: TypeRole = index == current ? .panelLabel : .panelFootnote
            let color = index == current ? Theme.Color.label : Theme.Color.tertiaryLabel
            line.append(NSAttributedString(string: "\(index + 1)  \(name)", attributes: Theme.Ramp.attributes(role, color: color)))
        }
        let label = UILabel()
        label.attributedText = line
        label.adjustsFontForContentSizeCategory = true
        label.accessibilityLabel = YourModelSetupWords.stageNames[current]
        return label
    }

    private func heading(_ title: String, _ body: String?) {
        let label = UILabel()
        label.text = title
        label.font = Theme.Font.display(.title2, weight: .semibold)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.accessibilityTraits = .header
        stack.addArrangedSubview(label)
        stack.setCustomSpacing(Theme.Spacing.xs, after: label)
        if let body, !body.isEmpty { note(body) }
    }

    @discardableResult
    private func note(_ text: String, color: UIColor = Theme.Color.secondaryLabel, into target: UIStackView? = nil) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(.panelDetail)
        label.textColor = color
        label.numberOfLines = 0
        (target ?? stack).addArrangedSubview(label)
        return label
    }

    private func button(_ title: String, primary: Bool = false, _ action: @escaping () -> Void) -> UIButton {
        let button = UIButton(configuration: Theme.Glass.buttonConfiguration(prominent: primary))
        button.configuration?.title = title
        button.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var attributes = $0
            attributes.font = Theme.Ramp.font(primary ? .panelLabel : .panelDetail)
            return attributes
        }
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    /// The way forward first and full width under the thumb, the ways aside beside each other
    /// above it.
    private func setFooter(primary: UIButton?, others: [UIButton]) {
        if !others.isEmpty {
            let row = UIStackView(arrangedSubviews: others)
            row.axis = .horizontal
            row.spacing = Theme.Spacing.s
            row.distribution = .fillEqually
            footer.addArrangedSubview(row)
        }
        if let primary {
            primary.heightAnchor.constraint(greaterThanOrEqualToConstant: 50).isActive = true
            footer.addArrangedSubview(primary)
        }
    }

    @discardableResult
    private func card(_ content: UIView) -> UIView {
        let glass = Theme.Glass.view()
        glass.layer.cornerRadius = Theme.Radius.card
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        glass.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        let container = UIView()
        container.addSubview(glass)
        container.addSubview(content)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: container.topAnchor),
            glass.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: Theme.Spacing.m),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -Theme.Spacing.m),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Theme.Spacing.l),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Theme.Spacing.l),
        ])
        stack.addArrangedSubview(container)
        return container
    }

    private func column(_ views: [UIView], spacing: CGFloat = Theme.Spacing.s) -> UIStackView {
        let column = UIStackView(arrangedSubviews: views)
        column.axis = .vertical
        column.spacing = spacing
        return column
    }

    /// A road out of the page: its title and what it does, with the button that takes it.
    private func road(_ title: String, _ body: String, _ action: UIButton) {
        let name = UILabel()
        name.text = title
        name.font = Theme.Ramp.font(.cardTitle)
        name.numberOfLines = 0
        let words = column([name])
        note(body, into: words)
        words.addArrangedSubview(action)
        card(words)
    }

    private func candidateList(_ candidates: [YourModelCandidate], chosen: (YourModelCandidate) -> Bool, pick: @escaping (YourModelCandidate) -> Void) {
        let rows = column([], spacing: 0)
        for candidate in candidates.prefix(12) {
            let row = YourModelRow(
                title: candidate.label, detail: YourModelWords.detail(candidate) + "\n" + YourModelWords.place(candidate),
                chosen: chosen(candidate))
            row.addAction(UIAction { _ in
                Theme.Haptics.selection()
                pick(candidate)
            }, for: .touchUpInside)
            rows.addArrangedSubview(row)
        }
        card(rows)
    }

    private func drawLooking(_ state: YourModelSetup.State) {
        heading(YourModelSetupWords.lookingTitle, YourModelSetupWords.lookingBody(state.machines))
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.startAnimating()
        stack.addArrangedSubview(spinner)
        setFooter(primary: nil, others: [])
    }

    private func drawPick(_ state: YourModelSetup.State) {
        guard let chosen = state.chosen else { return }
        heading(
            YourModelSetupWords.pickTitle(tookDefault: state.tookDefault),
            state.tookDefault ? YourModelSetupWords.pickBody(chosen) : nil)
        let name = UILabel()
        name.text = chosen.label
        name.font = Theme.Ramp.font(.cardTitle)
        name.numberOfLines = 0
        let about = column([name], spacing: 2)
        note(YourModelWords.detail(chosen) + "\n" + YourModelWords.place(chosen), into: about)
        if let caution = YourModelWords.caution(chosen) { note(caution, into: about) }
        if YourModelSetup.tooSmall(chosen) { note(YourModelSetupWords.tooSmall, color: Theme.Color.warning, into: about) }
        card(about)
        if state.fetchesInto != nil { fetchCard(state) }
        note(YourModelSetupWords.privacy(chosen))
        if state.showsAll {
            candidateList(state.ranked, chosen: { $0 == chosen }) { [weak self] in self?.setup.choose($0) }
        }
        var others = [button(YourModelSetupWords.typeAddress) { [weak self] in self?.setup.openManual() }]
        if state.ranked.count > 1 {
            others.append(button(state.showsAll ? YourModelSetupWords.back : YourModelSetupWords.chooseAnother) { [weak self] in
                self?.setup.showAll(!state.showsAll)
            })
        }
        setFooter(primary: button(YourModelSetupWords.use(chosen), primary: true) { [weak self] in self?.setup.useChosen() }, others: others)
    }

    private func fetchCard(_ state: YourModelSetup.State) {
        let action: UIButton
        var body = YourModelSetupWords.fetchBody
        switch state.fetch {
        case .idle:
            action = button(YourModelSetupWords.fetchAction) { [weak self] in self?.setup.fetchRecommended() }
        case .fetching(_, let status):
            action = button(YourModelSetupWords.cancel) { [weak self] in self?.setup.cancelFetch() }
            body = status
        case .failed(let reason):
            action = button(YourModelSetupWords.tryAgain) { [weak self] in self?.setup.fetchRecommended() }
            body = reason
        }
        let name = UILabel()
        name.text = YourModelSetupWords.fetchTitle
        name.font = Theme.Ramp.font(.cardTitle)
        name.numberOfLines = 0
        let words = column([name])
        note(body, into: words)
        if case .fetching(let fraction, _) = state.fetch {
            let bar = UIProgressView(progressViewStyle: .default)
            bar.progress = Float(fraction ?? 0)
            words.addArrangedSubview(bar)
        }
        words.addArrangedSubview(action)
        card(words)
    }

    private func drawGetOne(_ state: YourModelSetup.State) {
        heading(YourModelSetupWords.noneTitle, YourModelSetupWords.noneBody(state))
        road(
            YourModelSetupWords.borrowTitle, YourModelSetupWords.borrowBody,
            button(YourModelSetupWords.lookAgain) { [weak self] in self?.look() })
        if state.fetchesInto != nil { fetchCard(state) }
        for profile in YourModelGetOne.askable(profiles) {
            road(
                YourModelSetupWords.agentTitle + " · " + profile.name, YourModelSetupWords.agentBody(profile.name),
                button(YourModelSetupWords.agentAction) { [weak self] in self?.askAgent(on: profile) })
        }
        if state.ollamas.isEmpty {
            road(
                YourModelSetupWords.ollamaTitle, YourModelSetupWords.ollamaBody,
                button(YourModelSetupWords.ollamaAction) {
                    guard let url = URL(string: YourModelSetupWords.ollamaPage) else { return }
                    UIApplication.shared.open(url)
                })
        }
        road(
            YourModelSetupWords.manualTitle, YourModelSetupWords.manualBody,
            button(YourModelSetupWords.typeAddress) { [weak self] in self?.setup.openManual() })
        setFooter(primary: button(YourModelSetupWords.lookAgain, primary: true) { [weak self] in self?.look() }, others: [])
    }

    private func drawManual(_ state: YourModelSetup.State) {
        heading(YourModelSetupWords.manualTitle, YourModelSetupWords.manualBody)
        addressField.text = state.address
        modelField.text = state.model
        let check = button(YourModelSetupWords.check) { [weak self] in self?.check() }
        check.setContentHuggingPriority(.required, for: .horizontal)
        let addressRow = UIStackView(arrangedSubviews: [addressField, check])
        addressRow.axis = .horizontal
        addressRow.spacing = Theme.Spacing.s
        addressRow.alignment = .center
        card(column([caption(YourModelSetupWords.addressLabel), addressRow, caption(YourModelSetupWords.modelLabel), modelField]))
        switch state.check {
        case .idle:
            break
        case .checking:
            note(YourModelSetupWords.checking)
        case .refused(let reason):
            note(reason, color: Theme.Color.warning)
        case .listed(let listed):
            note(YourModelSetupWords.listed(listed.count))
            candidateList(listed, chosen: { $0.model == state.model }) { [weak self] candidate in
                guard let self else { return }
                self.setup.setModel(candidate.model)
                self.modelField.text = candidate.model
                self.drawn = nil
                self.draw(self.setup.state)
            }
        }
        setFooter(
            primary: button(YourModelSetupWords.useThis, primary: true) { [weak self] in
                guard let self else { return }
                self.view.endEditing(true)
                self.typed()
                self.setup.useTyped()
            },
            others: [button(YourModelSetupWords.back) { [weak self] in self?.setup.back() }])
    }

    private func caption(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text.uppercased()
        label.font = Theme.Ramp.font(.sectionLabel)
        label.textColor = Theme.Color.secondaryLabel
        return label
    }

    private func drawTrying(_ state: YourModelSetup.State) {
        guard let chosen = state.chosen else { return }
        heading(YourModelSetupWords.tryingTitle, YourModelSetupWords.rulesSay + ": " + NeuralGistSample.rulesWords)
        let told = column([], spacing: Theme.Spacing.xs)
        var ready = false
        switch state.trial {
        case .idle, .asking:
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            let words = UILabel()
            words.text = YourModelSetupWords.asking(chosen.label, steps: NeuralGistSample.stepCount)
            words.font = Theme.Ramp.font(.panelDetail)
            words.textColor = Theme.Color.secondaryLabel
            words.numberOfLines = 0
            let line = UIStackView(arrangedSubviews: [spinner, words])
            line.spacing = Theme.Spacing.s
            told.addArrangedSubview(line)
        case .told(let gist, let seconds):
            ready = true
            let title = UILabel()
            title.text = "\(NeuralGistWords.mark) \(gist.title)".uppercased()
            title.font = Theme.Ramp.font(.sectionLabel)
            title.textColor = Theme.Color.special
            title.numberOfLines = 0
            let now = UILabel()
            now.text = gist.now
            now.font = Theme.Ramp.font(.lead)
            now.numberOfLines = 0
            told.addArrangedSubview(title)
            told.addArrangedSubview(now)
            for stage in gist.stages {
                let says = UILabel()
                says.text = "✓  " + stage.says
                says.font = Theme.Ramp.font(.rowTitle)
                says.numberOfLines = 0
                let range = UILabel()
                range.text = NeuralGistWords.range(stage.from, stage.to)
                range.font = Theme.Ramp.font(.rowStamp)
                range.textColor = Theme.Color.secondaryLabel
                range.setContentHuggingPriority(.required, for: .horizontal)
                range.setContentCompressionResistancePriority(.required, for: .horizontal)
                let line = UIStackView(arrangedSubviews: [says, range])
                line.spacing = Theme.Spacing.s
                line.alignment = .firstBaseline
                told.addArrangedSubview(line)
            }
            note(
                YourModelSetupWords.told(seconds: seconds) + " · " + NeuralGistWords.byline(writer: chosen.label, place: ""),
                into: told)
        case .failed:
            note(YourModelSetupWords.failed(chosen.label), color: Theme.Color.warning, into: told)
            told.addArrangedSubview(button(YourModelSetupWords.tryAgain) { [weak self] in self?.setup.tryAgain() })
        }
        card(told)
        let usesTitle = caption(YourModelSetupWords.usesTitle)
        stack.addArrangedSubview(usesTitle)
        let uses = column([], spacing: Theme.Spacing.m)
        let current = state.uses
        let rows: [(String, String, Bool, (inout YourModelSetup.Uses, Bool) -> Void)] = [
            (YourModelSetupWords.useInShort, YourModelSetupWords.useInShortBody, current.inShort, { $0.inShort = $1 }),
            (
                CleanTellerWords.useTitle, CleanTellerWords.line(.yours(chosen.helper(chosenByHand: true)), recipe: .standard),
                current.clean, { $0.clean = $1 }
            ),
            (YourModelSetupWords.useStudio, YourModelSetupWords.useStudioBody, current.studio, { $0.studio = $1 }),
            (YourModelSetupWords.useShipped, YourModelSetupWords.useShippedBody, current.shipped, { $0.shipped = $1 }),
        ]
        for (title, body, value, apply) in rows {
            let name = UILabel()
            name.text = title
            name.font = Theme.Ramp.font(.rowTitle)
            name.numberOfLines = 0
            let text = column([name], spacing: 2)
            note(body, into: text)
            let toggle = UISwitch()
            toggle.isOn = value
            toggle.accessibilityLabel = title
            toggle.setContentHuggingPriority(.required, for: .horizontal)
            toggle.addAction(UIAction { [weak self, weak toggle] _ in
                guard let self, let toggle else { return }
                var uses = self.setup.state.uses
                apply(&uses, toggle.isOn)
                self.drawn = nil
                self.setup.setUses(uses)
            }, for: .valueChanged)
            let line = UIStackView(arrangedSubviews: [text, toggle])
            line.spacing = Theme.Spacing.m
            line.alignment = .center
            uses.addArrangedSubview(line)
        }
        card(uses)
        note(YourModelSetupWords.privacy(chosen))
        let finish = button(YourModelSetupWords.finish, primary: ready) { [weak self] in self?.finish() }
        if case .asking = state.trial { finish.isEnabled = false }
        setFooter(primary: finish, others: [button(YourModelSetupWords.back) { [weak self] in self?.setup.back() }])
    }

    private func typed() {
        setup.setAddress(addressField.text ?? "")
        setup.setModel(modelField.text ?? "")
    }

    private func check() {
        typed()
        setup.check()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === addressField {
            check()
        } else {
            textField.resignFirstResponder()
        }
        return true
    }

    /// Hands the setup ask to Home's box, aimed at the server, unsent: the person reads it and
    /// sends it, and the agent's every step is theirs to approve.
    private func askAgent(on profile: ConnectionProfile) {
        Theme.Haptics.tap()
        let brief = YourModelGetOne.brief
        navigationController?.dismiss(animated: true) {
            guard let home = MachineRouter.home else {
                UIPasteboard.general.string = brief
                return
            }
            if let workspace = home.workspace {
                workspace.showHome()
            } else {
                home.navigationController?.popToRootViewController(animated: false)
            }
            home.aimCompose(at: profile.id, carry: CarryPlan(brief: nil, draft: brief))
        }
    }

    private func finish() {
        guard let filed = setup.finish() else { return }
        MidgarLog.info("your model: setup filed \(filed.model) default=\(setup.state.tookDefault)", category: .ui)
    }
}
