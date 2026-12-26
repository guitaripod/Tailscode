import TailscodeCore
import UIKit
import UniformTypeIdentifiers

/// The picture a drag from the studio carries, by the name of its tile, for a drop that never leaves
/// the app: it is then the machine's own file that is started from, and nothing is written or sent.
final class StudioTileToken: NSObject {
    let id: String

    init(_ id: String) { self.id = id }
}

/// Pictures dragged out: from the shelf or off the stage, to Files, to Photos or into a message.
extension ImageStudioViewController: UIDragInteractionDelegate {
    func dragItems(for id: String) -> [UIDragItem] {
        guard let exhibit = studio.entry(id)?.exhibit else { return [] }
        return [dragItem(for: exhibit)]
    }

    /// The file as the machine wrote it, under a name made of its words. One only the machine has is
    /// brought when somebody takes it, so lifting a picture and putting it back costs nothing.
    private func dragItem(for exhibit: ImageGenExhibit) -> UIDragItem {
        let name = studio.fileName(of: exhibit)
        let provider = NSItemProvider()
        provider.suggestedName = name
        let studio = self.studio
        provider.registerFileRepresentation(
            for: UTType(filenameExtension: (name as NSString).pathExtension) ?? .png
        ) { deliver in
            nonisolated(unsafe) let deliver = deliver
            Task { @MainActor in
                let file = await studio.file(of: exhibit)
                deliver(file, false, file == nil ? CocoaError(.fileNoSuchFile) : nil)
            }
            return nil
        }
        let item = UIDragItem(itemProvider: provider)
        item.localObject = StudioTileToken(exhibit.id)
        return item
    }

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession)
        -> [UIDragItem]
    { stood.map { [dragItem(for: $0)] } ?? [] }

    func dragInteraction(
        _ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: any UIDragSession
    ) -> UITargetedDragPreview? {
        guard stage.pictureView.window != nil else { return nil }
        let parameters = UIDragPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.visiblePath = UIBezierPath(
            roundedRect: stage.pictureView.bounds, cornerRadius: stage.pictureCorner)
        return UITargetedDragPreview(view: stage.pictureView, parameters: parameters)
    }
}

/// Pictures dropped in: the next render starts from them.
extension ImageStudioViewController: UIDropInteractionDelegate {
    func configureDrop() {
        view.addInteraction(UIDropInteraction(delegate: self))
        dropVeil.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dropVeil)
        NSLayoutConstraint.activate([
            dropVeil.topAnchor.constraint(equalTo: room.opening.topAnchor),
            dropVeil.leadingAnchor.constraint(equalTo: room.opening.leadingAnchor, constant: Theme.Spacing.m),
            dropVeil.trailingAnchor.constraint(equalTo: room.opening.trailingAnchor, constant: -Theme.Spacing.m),
            dropVeil.bottomAnchor.constraint(equalTo: verbs.bottomAnchor),
        ])
    }

    private func tiles(in session: any UIDropSession) -> [String] {
        session.localDragSession?.items.compactMap { ($0.localObject as? StudioTileToken)?.id } ?? []
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        !tiles(in: session).isEmpty || session.items.contains { ImageReferenceIntake.isPicture($0.itemProvider) }
    }

    /// A tile let go of over the shelf it was lifted from goes back where it was.
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession)
        -> UIDropProposal
    {
        let isHome = !tiles(in: session).isEmpty && shelf.rack.frame.contains(session.location(in: view))
        dropVeil.show(!isHome)
        return UIDropProposal(operation: isHome ? .cancel : .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) {
        dropVeil.show(false)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) {
        dropVeil.show(false)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        dropVeil.show(false)
        let tiles = tiles(in: session)
        if tiles.isEmpty {
            intake.take(session.items.map(\.itemProvider))
        } else {
            Theme.Haptics.selection()
            for exhibit in tiles.compactMap({ studio.entry($0)?.exhibit }) { studio.start(from: exhibit) }
        }
        promptView.becomeFirstResponder()
    }
}

/// What lies over the stage while a picture is held above it: what letting go would do.
final class StudioDropVeil: UIView {
    private let ring = CAShapeLayer()
    private let words = UILabel()
    private var isShown = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        alpha = 0
        backgroundColor = Theme.Color.background.withAlphaComponent(0.86)
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous
        clipsToBounds = true
        ring.fillColor = nil
        ring.lineWidth = 2
        ring.lineDashPattern = [7, 5]
        layer.addSublayer(ring)
        let symbol = UIImageView(
            image: UIImage(
                systemName: ImageGenAction.reference.symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .regular)))
        symbol.tintColor = Theme.Color.accent
        words.numberOfLines = 0
        words.attributedText = NSAttributedString(
            string: ImageGenAction.reference.hint,
            attributes: Theme.Ramp.attributes(.cardTitle, color: Theme.Color.label, alignment: .center))
        let column = UIStackView(arrangedSubviews: [symbol, words])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = Theme.Spacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.centerXAnchor.constraint(equalTo: centerXAnchor),
            column.centerYAnchor.constraint(equalTo: centerYAnchor),
            column.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Theme.Spacing.xl),
        ])
        repaintsLayers()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        ring.frame = bounds
        ring.strokeColor = Theme.Color.accent.cgColor
        ring.path = UIBezierPath(
            roundedRect: bounds.insetBy(dx: 5, dy: 5), cornerRadius: Theme.Radius.card - 4
        ).cgPath
    }

    func show(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        if shown { Theme.Haptics.selection() }
        superview?.bringSubviewToFront(self)
        UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState]) {
            self.alpha = shown ? 1 : 0
        }
    }
}
