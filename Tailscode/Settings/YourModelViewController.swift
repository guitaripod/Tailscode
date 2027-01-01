import CodingAgentKitApple
import MidgarCore
import TailscodeCore
import UIKit

/// Your model, for somebody who has never heard of one: who writes for them now and the one thing to press, what
/// that is worth shown on a real turn, and every choice under that, folded until it is wanted. Every rule and
/// every word is Core's (`YourModelRoom`); this draws a reading and calls back.
@MainActor
final class YourModelViewController: UIViewController {
    private let room = YourModelRoom(device: BuiltInPlace.device, without: BuiltInPlace.withoutSystem)
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let hero = YourModelHeroView()
    private let show = YourModelShowView()
    private let uses = UIStackView()
    private let writers = YourModelFold(title: YourModelPageWords.chooseTitle, detail: YourModelPageWords.chooseBody)
    private let places = UIStackView()
    private let curious = YourModelFold(title: YourModelPageWords.curiousTitle, detail: YourModelPageWords.curiousBody)
    private var switches: [YourModelUse: UISwitch] = [:]
    private var opened: Set<String> = []
    private var drawn: YourModelRoom.Reading?
    private var laying: FrameStepper?
    private var laidPlaces: [YourModelPage.Place] = []

    /// The page on its own, over whatever is in front: a surface that uses the model opens it
    /// without leaving where the person is.
    static func presentModally() {
        let root = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?
            .rootViewController
        guard let root else { return }
        let page = YourModelViewController()
        let navigation = UINavigationController(rootViewController: page)
        page.navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak navigation] _ in navigation?.dismiss(animated: true) })
        root.frontmostPresented.present(navigation, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = YourModelWords.title
        explain(.yourModel)
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.Color.groupedBackground
        build()
        room.onChange = { [weak self] reading in
            DispatchQueue.main.async { [weak self] in self?.draw(reading, animated: true) }
        }
        draw(room.reading, animated: false)
        layTheRest()
        look()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        room.again()
        drawSwitches()
    }

    private func look() {
        room.look(StudioPlatform.modelPlaces(), profiles: ConnectionController.shared.profiles)
    }

    private func build() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 28
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        let column = scroll.paddedReadableGuide(padding: 20, within: scroll.frameLayoutGuide)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -40),
            stack.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: column.trailingAnchor),
        ])
        hero.onPress = { [weak self] in self?.press($0) }
        show.onAgain = { [weak self] in self?.room.tellAgain() }
        for list in [uses, places] { list.axis = .vertical }
        writers.onToggle = { [weak self] in
            guard let self, let drawn else { return }
            drawWriters(drawn)
            settle()
        }
        curious.onToggle = { [weak self] in
            guard let self, let drawn else { return }
            drawCurious(drawn)
            settle()
        }
        stack.addArrangedSubview(hero)
        stack.addArrangedSubview(YourModelParts.section(YourModelPageWords.showTitle, show))
    }

    /// Everything under the first screen, one piece a frame: laid at once it costs the page its opening.
    private func layTheRest() {
        var pieces: [() -> Void] = [
            { [weak self] in self?.lay(YourModelPageWords.usesTitle, self?.uses) }
        ]
        for use in YourModelUse.allCases { pieces.append { [weak self] in self?.layUse(use) } }
        pieces.append { [weak self] in
            self?.drawSwitches()
            self?.lay(YourModelPageWords.placesTitle, self?.places)
        }
        for place in drawn?.page.places ?? [] { pieces.append { [weak self] in self?.layPlace(place) } }
        pieces.append { [weak self] in self?.layFold(self?.writers) }
        pieces.append { [weak self] in self?.layFold(self?.curious) }
        pieces.reverse()
        laying = FrameStepper { [weak self] _ in
            guard let self, let piece = pieces.popLast() else { return false }
            UIView.performWithoutAnimation(piece)
            if pieces.isEmpty { laid() }
            return !pieces.isEmpty
        }
    }

    /// The page is whole: what changed while it was being laid is drawn into it.
    private func laid() {
        laying = nil
        guard let drawn else { return }
        drawSwitches()
        drawPlaces(drawn.page.places)
        drawCurious(drawn)
    }

    private func lay(_ title: String, _ list: UIView?) {
        guard let list else { return }
        stack.addArrangedSubview(YourModelParts.section(title, YourModelParts.card(list)))
    }

    private func layFold(_ fold: UIView?) {
        guard let fold else { return }
        let card = YourModelParts.card(fold)
        stack.addArrangedSubview(card)
        if fold === writers { stack.setCustomSpacing(12, after: card) }
    }

    private func layUse(_ use: YourModelUse) {
        let toggle = UISwitch()
        toggle.accessibilityLabel = use.title
        toggle.accessibilityHint = use.body
        toggle.addAction(
            UIAction { [weak self, weak toggle] _ in
                Theme.Haptics.tap()
                self?.room.set(use, toggle?.isOn ?? true)
            }, for: .valueChanged)
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        toggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        switches[use] = toggle
        let row = YourModelParts.row(symbol: Self.symbol(use), title: use.title, detail: use.body, trailing: toggle)
        row.isHidden = !(drawn?.uses ?? YourModelUse.allCases).contains(use)
        uses.addArrangedSubview(row)
    }

    private func press(_ action: YourModelPage.Action) {
        Theme.Haptics.tap()
        guard !room.press(action) else { return }
        switch action {
        case .openSettings:
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        default: YourModelSetupViewController.present()
        }
    }

    private func draw(_ next: YourModelRoom.Reading, animated: Bool) {
        let last = drawn
        drawn = next
        if last?.page != next.page { hero.draw(next.page) }
        if last?.show != next.show { show.draw(next.show, animated: animated) }
        guard last != nil, laying == nil else { return }
        if last?.page.places != next.page.places { drawPlaces(next.page.places) }
        if last?.uses != next.uses || last?.filed != next.filed { drawSwitches() }
        if last?.groups != next.groups || last?.isLooking != next.isLooking || last?.suggestion != next.suggestion {
            drawWriters(next)
        }
        if last?.about != next.about || last?.speed != next.speed || last?.carry != next.carry || last?.filed != next.filed {
            drawCurious(next)
        }
        if animated { settle() }
    }

    /// Lets what changed its height take its new place in one glide, laid out once.
    private func settle() {
        guard view.window != nil, !UIAccessibility.isReduceMotionEnabled else { return view.layoutIfNeeded() }
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: .allowUserInteraction) {
            self.view.layoutIfNeeded()
        }
    }

    private func drawSwitches() {
        let offered = drawn?.uses ?? YourModelUse.allCases
        for (use, row) in zip(YourModelUse.allCases, uses.arrangedSubviews) {
            switches[use]?.setOn(use.isOn, animated: false)
            row.isHidden = !offered.contains(use)
        }
    }

    private func drawPlaces(_ next: [YourModelPage.Place]) {
        guard next != laidPlaces else { return }
        laidPlaces = []
        places.arrangedSubviews.forEach { $0.removeFromSuperview() }
        next.forEach(layPlace)
    }

    private func layPlace(_ place: YourModelPage.Place) {
        laidPlaces.append(place)
        let here = UILabel()
        here.text = place.isThis ? YourModelPageWords.thisOne : nil
        here.font = Theme.Ramp.font(.panelFootnote)
        here.adjustsFontForContentSizeCategory = true
        here.textColor = Theme.Color.accent
        here.numberOfLines = 2
        here.textAlignment = .right
        here.setContentHuggingPriority(.required, for: .horizontal)
        places.addArrangedSubview(
            YourModelParts.row(
                symbol: Self.symbol(place.kind), title: place.title, detail: place.detail, isLit: place.isThis,
                trailing: place.isThis ? here : nil))
    }

    private func drawWriters(_ next: YourModelRoom.Reading) {
        guard writers.isOpen else { return }
        var views: [UIView] = []
        if let suggestion = next.suggestion {
            views.append(
                YourModelParts.offer(
                    YourModelWords.suggestTitle(suggestion), YourModelWords.suggestBody, YourModelWords.suggestAction(suggestion)
                ) { [weak self] in self?.room.useSuggestion() })
        }
        for group in next.groups {
            let shown = opened.contains(group.id) ? group.writers : Array(group.writers.prefix(5))
            let heading = YourModelParts.label(group.title, .panelLabel)
            let column = UIStackView(arrangedSubviews: [heading])
            column.axis = .vertical
            for writer in shown {
                let row = YourModelRow(title: writer.title, detail: writer.detail, chosen: writer.isChosen)
                row.addAction(
                    UIAction { [weak self] _ in
                        Theme.Haptics.selection()
                        self?.room.choose(writer.id)
                    }, for: .touchUpInside)
                column.addArrangedSubview(row)
            }
            if group.writers.count > shown.count {
                column.addArrangedSubview(
                    YourModelParts.button(Localized.text("Show all %d", group.writers.count)) { [weak self] in
                        guard let self, let drawn else { return }
                        opened.insert(group.id)
                        drawWriters(drawn)
                        settle()
                    })
            }
            views.append(column)
        }
        views.append(YourModelParts.label(next.isLooking ? YourModelWords.looking : next.found, .panelDetail, isQuiet: true))
        views.append(YourModelParts.button(YourModelWords.lookAgain) { [weak self] in _ = self?.room.press(.look) })
        views.append(YourModelParts.button(YourModelPageWords.openSetup) { [weak self] in self?.press(.openSetup) })
        writers.fill(views)
    }

    private func drawCurious(_ next: YourModelRoom.Reading) {
        curious.superview?.isHidden = next.filed == nil
        guard let filed = next.filed, curious.isOpen else { return }
        var views: [UIView] = [
            YourModelParts.label(filed.label ?? filed.model, .cardTitle),
            YourModelParts.label(
                [next.about, YourModelWords.privacy(filed)].compactMap(\.self).joined(separator: "\n"), .panelDetail, isQuiet: true),
        ]
        var isAsking = false
        switch next.speed {
        case .idle: break
        case .asking(let text):
            isAsking = true
            views.append(YourModelParts.label(text.isEmpty ? "…" : "“\(text)”", .panelDetail, isQuiet: true))
        case .told(let line, let text):
            views.append(YourModelParts.label(line, .panelLabel))
            views.append(YourModelParts.label("“\(text)”", .panelDetail, isQuiet: true))
        case .failed(let reason): views.append(YourModelParts.label(YourModelWords.provingFailed(reason), .panelDetail))
        }
        let time = YourModelParts.button(YourModelPageWords.speedAction) { [weak self] in self?.room.measure() }
        time.isEnabled = !isAsking
        views.append(time)
        if let carry = next.carry {
            let words = YourModelParts.label(carry.body, .panelDetail, isQuiet: true)
            views.append(words)
            if !carry.isCarried {
                views.append(
                    YourModelParts.button(YourModelWords.carry) { [weak self, weak words] in
                        Theme.Haptics.tap()
                        if let why = self?.room.carry() { words?.text = why }
                    })
            }
        }
        curious.fill(views)
    }

    private static func symbol(_ use: YourModelUse) -> String {
        switch use {
        case .inShort: "text.line.first.and.arrowtriangle.forward"
        case .clean: "sparkles"
        case .shipped: "magnifyingglass"
        case .studio: "paintbrush.pointed"
        }
    }

    private static func symbol(_ kind: YourModelPage.Place.Kind) -> String {
        switch kind {
        case .iPhone: "iphone"
        case .iPad: "ipad"
        case .mac: "laptopcomputer"
        case .linux: "desktopcomputer"
        case .older: "iphone.gen1"
        }
    }
}

/// What this device is to the page, and whether it could have a model inside where its system is too old to say.
@MainActor
enum BuiltInPlace {
    static var device: ModelDevice { UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone }

    static var withoutSystem: BuiltInModel {
        if #available(iOS 26.0, *) { return .none }
        return BuiltInModel.canRun(BetaEnvironment.hardware) ? .needsUpdate : .none
    }
}
