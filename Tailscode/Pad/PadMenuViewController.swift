import TailscodeCore
import UIKit

/// A menu as a pad opens it. The system draws its own menus where nothing but a finger or a pointer reaches
/// their rows, so this lists the same actions in a card beside what they belong to.
final class PadMenuViewController: UIViewController, PadHost {
    private struct Level {
        let title: String
        let rows: [Row]
    }

    fileprivate enum Row {
        case action(UIAction)
        case menu(UIMenu)
        case heading(String)
        case gap
        case saying(String, [PadPress], PadKind)
        case done
    }

    private let anchor: CGRect
    private weak var sender: UIView?
    private var levels: [Level] = []
    private let card = Theme.Glass.view()
    private let scroll = UIScrollView()
    private let column = UIStackView()
    private var tall: NSLayoutConstraint?

    private static let width: CGFloat = 300

    static func present(_ menu: UIMenu, from front: UIViewController, at anchor: CGRect, sender: UIView) {
        let made = PadMenuViewController(anchor: anchor, sender: sender)
        made.open(menu)
        front.present(made, animated: false)
    }

    /// Lists what every button does where the person is.
    static func presentHelp(
        _ rows: [(title: String, presses: [PadPress])], on kind: PadKind, from front: UIViewController, in window: UIView
    ) {
        let made = PadMenuViewController(anchor: CGRect(x: window.bounds.midX, y: window.bounds.midY, width: 0, height: 0), sender: window)
        let lines = rows.map { Row.saying($0.title, $0.presses, kind) }
        made.levels = [Level(title: PadWords.help, rows: lines + [.gap, .done])]
        front.present(made, animated: false)
    }

    private init(anchor: CGRect, sender: UIView) {
        self.anchor = anchor
        self.sender = sender
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var padContext: PadContext { .sheet }
    var padCan: Set<PadAction> { [.back] }

    func padRun(_ action: PadAction) -> Bool {
        guard action == .back else { return false }
        if levels.count > 1 {
            levels.removeLast()
            fill()
        } else {
            leave()
        }
        return true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let away = UIControl(frame: view.bounds)
        away.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        away.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(leaveByTouch)))
        view.addSubview(away)
        column.axis = .vertical
        column.spacing = 2
        scroll.showsVerticalScrollIndicator = false
        for part in [card, scroll, column] { part.translatesAutoresizingMaskIntoConstraints = false }
        card.clipsToBounds = true
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        view.addSubview(card)
        card.contentView.addSubview(scroll)
        scroll.addSubview(column)
        let tall = scroll.heightAnchor.constraint(equalToConstant: 200)
        self.tall = tall
        let safe = view.safeAreaLayoutGuide
        let wanted = [
            card.topAnchor.constraint(equalTo: view.topAnchor, constant: anchor.maxY + Theme.Spacing.s),
            card.centerXAnchor.constraint(equalTo: view.leadingAnchor, constant: max(1, anchor.midX)),
        ]
        wanted.forEach { $0.priority = .defaultLow }
        tall.priority = .defaultHigh
        NSLayoutConstraint.activate(
            wanted + [
                tall,
                card.widthAnchor.constraint(equalToConstant: Self.width),
                card.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: Theme.Spacing.m),
                card.trailingAnchor.constraint(lessThanOrEqualTo: safe.trailingAnchor, constant: -Theme.Spacing.m),
                card.topAnchor.constraint(greaterThanOrEqualTo: safe.topAnchor, constant: Theme.Spacing.s),
                card.bottomAnchor.constraint(
                    lessThanOrEqualTo: safe.bottomAnchor, constant: -(PadHintBar.height + Theme.Spacing.l)),
                scroll.topAnchor.constraint(equalTo: card.contentView.topAnchor),
                scroll.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor),
                scroll.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor),
                scroll.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor),
                column.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Theme.Spacing.s),
                column.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.s),
                column.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: Theme.Spacing.s),
                column.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -Theme.Spacing.s),
            ])
        fill()
        card.alpha = 0
        card.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        UIView.animate(withDuration: 0.16, delay: 0, options: .curveEaseOut) {
            self.card.alpha = 1
            self.card.transform = .identity
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let wanted = column.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height + Theme.Spacing.s * 2
        if let tall, abs(tall.constant - wanted) > 0.5 { tall.constant = wanted }
    }

    @objc private func leaveByTouch() { leave() }

    private func leave(then next: (() -> Void)? = nil) {
        guard !isBeingDismissed else { return }
        UIView.animate(withDuration: 0.12, animations: { self.card.alpha = 0 }) { _ in
            self.dismiss(animated: false, completion: next)
        }
    }

    /// Lists a menu's actions. What it makes only as it opens is asked for now, and shown as it comes.
    private func open(_ menu: UIMenu) {
        let depth = levels.count
        read(menu.children) { [weak self] rows in
            guard let self, levels.count >= depth else { return }
            let level = Level(title: menu.title, rows: Self.tidied(rows))
            if levels.count > depth { levels[depth] = level } else { levels.append(level) }
            if isViewLoaded, levels.count == depth + 1 { fill() }
        }
    }

    /// Reads elements into rows, calling back once for what is there and once more for each part that comes
    /// later.
    private func read(_ elements: [UIMenuElement], _ tell: @escaping ([Row]) -> Void) {
        var parts: [[Row]] = Array(repeating: [], count: elements.count)
        var isReading = true
        for (index, element) in elements.enumerated() {
            let put: ([Row]) -> Void = { rows in
                parts[index] = rows
                if !isReading { tell(parts.flatMap { $0 }) }
            }
            switch element {
            case let action as UIAction where !action.attributes.contains(.hidden): put([.action(action)])
            case let menu as UIMenu where menu.options.contains(.displayInline):
                read(menu.children) { put([.gap] + (menu.title.isEmpty ? [] : [.heading(menu.title)]) + $0 + [.gap]) }
            case let menu as UIMenu: put([.menu(menu)])
            case let later as UIDeferredMenuElement: later.padProvider? { [weak self] in self?.read($0, put) }
            default: break
            }
        }
        isReading = false
        tell(parts.flatMap { $0 })
    }

    /// One gap where several came together, and none at either end.
    private static func tidied(_ rows: [Row]) -> [Row] {
        var tidy: [Row] = []
        for row in rows {
            if case .gap = row {
                guard let last = tidy.last else { continue }
                if case .gap = last { continue }
            }
            tidy.append(row)
        }
        if case .gap? = tidy.last { tidy.removeLast() }
        return tidy
    }

    private func fill() {
        for view in column.arrangedSubviews { view.removeFromSuperview() }
        guard let level = levels.last else { return }
        if !level.title.isEmpty { column.addArrangedSubview(PadMenuRow.heading(level.title)) }
        for row in level.rows {
            switch row {
            case .gap: column.addArrangedSubview(PadMenuRow.gap())
            case .heading(let title): column.addArrangedSubview(PadMenuRow.heading(title))
            case .saying(let title, let presses, let kind): column.addArrangedSubview(PadMenuRow.saying(title, presses, kind))
            case .action(let action): column.addArrangedSubview(PadMenuRow(action) { [weak self] in self?.choose(action) })
            case .menu(let menu): column.addArrangedSubview(PadMenuRow(menu) { [weak self] in self?.open(menu) })
            case .done: column.addArrangedSubview(PadMenuRow(title: String(localized: "Done")) { [weak self] in self?.leave() })
            }
        }
        view.setNeedsLayout()
    }

    private func choose(_ action: UIAction) {
        let sender = sender
        if action.attributes.contains(.keepsMenuPresented) {
            action.performWithSender(sender, target: nil)
            return fill()
        }
        leave { action.performWithSender(sender, target: nil) }
    }
}

/// One line of a menu a pad opened.
private final class PadMenuRow: UIControl {
    convenience init(_ action: UIAction, press: @escaping () -> Void) {
        self.init(
            title: action.title, detail: action.subtitle, image: action.image, isOn: action.state != .off,
            isDangerous: action.attributes.contains(.destructive), press: press)
        isEnabled = !action.attributes.contains(.disabled)
        alpha = isEnabled ? 1 : 0.4
    }

    convenience init(_ menu: UIMenu, press: @escaping () -> Void) {
        self.init(title: menu.title, detail: menu.subtitle, image: menu.image, leads: true, press: press)
    }

    init(
        title: String, detail: String? = nil, image: UIImage? = nil, isOn: Bool = false, isDangerous: Bool = false, leads: Bool = false,
        press: @escaping () -> Void
    ) {
        super.init(frame: .zero)
        let ink = isDangerous ? Theme.Color.danger : Theme.Color.onGlass
        let mark = UIImageView(image: isOn ? UIImage(systemName: "checkmark") : image)
        mark.tintColor = ink
        mark.contentMode = .scaleAspectFit
        let words = UILabel()
        words.font = Theme.Font.body()
        words.textColor = ink
        words.numberOfLines = 2
        words.text = title
        let below = UILabel()
        below.font = Theme.Font.caption()
        below.textColor = Theme.Color.onGlassSecondary
        below.numberOfLines = 2
        below.text = detail
        below.isHidden = detail?.isEmpty ?? true
        let text = UIStackView(arrangedSubviews: [words, below])
        text.axis = .vertical
        let line = UIStackView(arrangedSubviews: [mark, text])
        if leads {
            let on = UIImageView(image: UIImage(systemName: "chevron.forward"))
            on.tintColor = Theme.Color.onGlassSecondary
            on.setContentHuggingPriority(.required, for: .horizontal)
            line.addArrangedSubview(on)
        }
        line.spacing = Theme.Spacing.m
        line.alignment = .center
        line.isUserInteractionEnabled = false
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        layer.cornerRadius = 14
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: 24),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            line.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.xs),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.xs),
        ])
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityTraits = .button
        addAction(UIAction { _ in press() }, for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static func heading(_ title: String) -> UIView {
        let label = UILabel()
        label.font = Theme.Font.footnote()
        label.textColor = Theme.Color.onGlassSecondary
        label.numberOfLines = 2
        label.text = title
        return padded(label, height: 28)
    }

    static func gap() -> UIView {
        let line = UIView()
        line.backgroundColor = Theme.Color.separator
        line.heightAnchor.constraint(equalToConstant: 1 / max(1, UITraitCollection.current.displayScale)).isActive = true
        return padded(line, height: 9)
    }

    static func saying(_ title: String, _ presses: [PadPress], _ kind: PadKind) -> UIView {
        let words = UILabel()
        words.font = Theme.Font.subheadline()
        words.textColor = Theme.Color.onGlass
        words.numberOfLines = 2
        words.text = title
        let line = UIStackView(arrangedSubviews: [words])
        line.spacing = Theme.Spacing.xs
        line.alignment = .center
        line.addArrangedSubview(PadKeysView(Array(presses.prefix(2)), on: kind))
        return padded(line, height: 32)
    }

    private static func padded(_ view: UIView, height: CGFloat) -> UIView {
        let box = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(view)
        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(greaterThanOrEqualToConstant: height),
            view.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: Theme.Spacing.m),
            view.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -Theme.Spacing.m),
            view.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            view.topAnchor.constraint(greaterThanOrEqualTo: box.topAnchor),
        ])
        return box
    }
}
