import TailscodeCore
import UIKit

/// The four places two by two on one pane, the quietest thing in the panel.
@MainActor
final class PlaceGrid: UIView {
    static let corner: CGFloat = 28
    private static let edge: CGFloat = 6
    private static let row: CGFloat = 56
    private let keys: [FacePlaceKey]

    init(keys: [FacePlaceKey]) {
        self.keys = keys
        super.init(frame: .zero)
        keys.forEach(addSubview)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static func height(scale: CGFloat) -> CGFloat { 2 * row * scale + 2 * edge }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inner = bounds.insetBy(dx: Self.edge, dy: Self.edge)
        let size = CGSize(width: inner.width / 2, height: inner.height / 2)
        for (index, key) in keys.enumerated() {
            key.frame = CGRect(
                origin: CGPoint(
                    x: inner.minX + CGFloat(index % 2) * size.width, y: inner.minY + CGFloat(index / 2) * size.height),
                size: size)
        }
    }
}

extension FacePanelReading.Place {
    var title: String {
        switch self {
        case .project: String(localized: "This project")
        case .agent: String(localized: "Agent")
        case .goTo: String(localized: "Go to")
        case .chat: String(localized: "This chat")
        }
    }

    var symbol: String {
        switch self {
        case .project: "folder.fill"
        case .agent: "person.2.fill"
        case .goTo: "arrow.up.and.down.text.horizontal"
        case .chat: "bubble.left.and.text.bubble.right.fill"
        }
    }

    /// Each place's own colour, so the eye finds it by hue before it reads the word, as the sidebar marks its places.
    var hue: UIColor {
        switch self {
        case .project: .systemBlue
        case .agent: .systemPurple
        case .goTo: .systemTeal
        case .chat: .systemGreen
        }
    }
}

extension FacePanelReading.Gauge.Tone {
    var color: UIColor {
        switch self {
        case .context, .changed: Theme.Color.info
        case .plan: Theme.Color.accent
        case .added: Theme.Color.success
        case .removed, .full: Theme.Color.danger
        case .close: Theme.Color.warning
        }
    }
}

extension FacePanelReading {
    /// Whether the turn's row ends in a glyph on a pane as round as it is tall.
    var endsInCircle: Bool { turn.contains { $0.count > 1 && $0.last == .regenerate } }
}

extension FacePanelReading.Turn {
    struct Look {
        let title: String
        let symbol: String
        let ink: UIColor
        let tint: UIColor?
    }

    /// What the verb wears: its colour where it leads its row, and plain glass beside the one that does.
    @MainActor
    func look(leads: Bool) -> Look {
        let ink = leads ? Theme.Color.onAccent : Theme.Color.onGlass
        let tint = leads ? Theme.Color.accent : nil
        switch self {
        case .stop: return Look(title: String(localized: "Stop"), symbol: "stop.fill", ink: .white, tint: FaceGlass.halt)
        case .stopWork:
            return Look(title: BackgroundStop.title, symbol: "stop.circle", ink: Theme.Color.warning, tint: Theme.Color.warning.withAlphaComponent(0.2))
        case .nudge(let id):
            let nudge = ChatNudge.all.first { $0.id == id }
            return Look(title: nudge?.title ?? id, symbol: leads ? "play.fill" : nudge?.symbol ?? "play", ink: ink, tint: tint)
        case .regenerate: return Look(title: String(localized: "Regenerate"), symbol: "arrow.clockwise", ink: ink, tint: tint)
        }
    }
}

extension FaceTurnKey {
    /// Shares a row between its keys: the first takes the most, and a last one that is a glyph alone is a circle.
    static func slots(_ count: Int, in row: CGRect, circleLast: Bool) -> [CGRect] {
        guard count > 1 else { return [row] }
        let gap = FacePanelLayout.gap
        let circle = circleLast ? row.height : 0
        let worded = circleLast ? count - 1 : count
        let room = row.width - gap * CGFloat(count - 1) - circle
        let lead = worded > 1 ? (room * 0.56).rounded() : room
        let rest = worded > 1 ? (room - lead) / CGFloat(worded - 1) : 0
        var x = row.minX
        return (0..<count).map { index in
            let width = index == 0 ? lead : index < worded ? rest : circle
            defer { x += width + gap }
            return CGRect(x: x, y: row.minY, width: width, height: row.height)
        }
    }
}

extension UIMenuElement {
    /// The same element, saying so once something in it is chosen. A menu put away without a choice says nothing.
    @MainActor
    func telling(_ chosen: @escaping @MainActor () -> Void) -> UIMenuElement {
        switch self {
        case let menu as UIMenu:
            let copy = menu.replacingChildren(menu.children.map { $0.telling(chosen) })
            copy.preferredElementSize = menu.preferredElementSize
            return copy
        case let action as UIAction:
            let copy = UIAction(
                title: action.title, subtitle: action.subtitle, image: action.image, attributes: action.attributes, state: action.state
            ) { _ in
                chosen()
                action.performWithSender(nil, target: nil)
            }
            copy.accessibilityLabel = action.accessibilityLabel
            return copy
        case let later as UIDeferredMenuElement:
            guard let provider = later.padProvider else { return later }
            return UIDeferredMenuElement.offered { completion in provider { made in completion(made.map { $0.telling(chosen) }) } }
        default: return self
        }
    }
}
