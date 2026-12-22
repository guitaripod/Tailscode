import PencilKit
import TailscodeCore
import UIKit

enum StudioMarkupWords {
    static let symbol = "pencil.tip.crop.circle"
    static var title: String { String(localized: "Mark up") }
    static var hint: String { String(localized: "Draw on it to show what you mean, then say what to change") }
}

/// Drawing on a picture before it is changed: a ring round the thing to take out says which one better
/// than any sentence. A Pencil draws on an iPad and a finger on a phone, with the system's own tools.
///
/// The drawing is kept as strokes and only laid into the picture at the end, at the picture's own size,
/// so nothing about the photograph is softened by having been looked at on a small screen.
final class StudioMarkupViewController: UIViewController {
    private let picture: UIImage
    private let words: String
    private let onDone: (UIImage) -> Void
    private let canvas = PKCanvasView()
    private let paper = UIImageView()
    private let tools = PKToolPicker()
    private let hint = Theme.Glass.view()
    private lazy var undoItem = UIBarButtonItem(
        image: UIImage(systemName: "arrow.uturn.backward"),
        primaryAction: UIAction { [weak self] _ in self?.canvas.undoManager?.undo() })
    private lazy var redoItem = UIBarButtonItem(
        image: UIImage(systemName: "arrow.uturn.forward"),
        primaryAction: UIAction { [weak self] _ in self?.canvas.undoManager?.redo() })
    private lazy var doneItem = UIBarButtonItem(
        systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.finish() })
    private lazy var leaveItem = UIBarButtonItem(
        systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.leave() })
    private var fitted = CGSize.zero

    /// How long the longest side of the picture is to the pen, whatever it is in pixels, so one stroke
    /// is as heavy on a small picture as on a large one.
    private static let penSide: CGFloat = 640

    /// `words` are what the picture is called, for somebody who hears it rather than sees it.
    init(_ picture: UIImage, words: String, onDone: @escaping (UIImage) -> Void) {
        self.picture = picture
        self.words = words
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The picture in the pen's own units.
    private var page: CGSize {
        let scale = Self.penSide / max(picture.size.width, picture.size.height, 1)
        return CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = StudioMarkupWords.title
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.leftBarButtonItem = leaveItem
        undoItem.accessibilityLabel = String(localized: "Undo")
        redoItem.accessibilityLabel = String(localized: "Redo")
        paper.image = picture
        paper.contentMode = .scaleToFill
        paper.isAccessibilityElement = true
        paper.accessibilityTraits = .image
        paper.accessibilityLabel = words
        paper.accessibilityHint = StudioMarkupWords.hint
        canvas.delegate = self
        canvas.isOpaque = false
        canvas.backgroundColor = .clear
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = .default
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.translatesAutoresizingMaskIntoConstraints = false
        canvas.insertSubview(paper, at: 0)
        view.addSubview(canvas)
        addHint()
        NSLayoutConstraint.activate([
            canvas.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            canvas.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        tools.colorUserInterfaceStyle = .light
        tools.selectedTool = PKInkingTool(.marker, color: .systemRed, width: 14)
        tools.addObserver(canvas)
        tools.addObserver(self)
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (self: Self, _) in self.fillBar() }
        fillBar()
        updateItems()
    }

    /// Undo and redo stand in the bar wherever the palette has no room for its own, which is everywhere
    /// but a wide window on an iPad.
    private func fillBar() {
        let isRoomy =
            traitCollection.userInterfaceIdiom == .pad && traitCollection.horizontalSizeClass == .regular
        navigationItem.rightBarButtonItems = isRoomy ? [doneItem] : [doneItem, redoItem, undoItem]
    }

    /// Says what the drawing is for until the first stroke, which has then understood it.
    private func addHint() {
        let words = UILabel()
        words.text = StudioMarkupWords.hint
        words.font = Theme.Ramp.font(.panelDetail)
        words.textColor = Theme.Color.label
        words.textAlignment = .center
        words.numberOfLines = 0
        words.isAccessibilityElement = false
        words.translatesAutoresizingMaskIntoConstraints = false
        hint.isUserInteractionEnabled = false
        hint.layer.cornerRadius = Theme.Radius.card
        hint.layer.cornerCurve = .continuous
        hint.clipsToBounds = true
        hint.translatesAutoresizingMaskIntoConstraints = false
        hint.contentView.addSubview(words)
        view.addSubview(hint)
        NSLayoutConstraint.activate([
            hint.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            hint.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hint.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Theme.Spacing.s),
            hint.leadingAnchor.constraint(
                greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
            words.topAnchor.constraint(equalTo: hint.contentView.topAnchor, constant: Theme.Spacing.s),
            words.bottomAnchor.constraint(equalTo: hint.contentView.bottomAnchor, constant: -Theme.Spacing.s),
            words.leadingAnchor.constraint(equalTo: hint.contentView.leadingAnchor, constant: Theme.Spacing.m),
            words.trailingAnchor.constraint(
                equalTo: hint.contentView.trailingAnchor, constant: -Theme.Spacing.m),
        ])
    }

    private func dropHint() {
        guard hint.alpha > 0 else { return }
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2) { self.hint.alpha = 0 }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        tools.setVisible(true, forFirstResponder: canvas)
        canvas.becomeFirstResponder()
        fit(force: true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        tools.setVisible(false, forFirstResponder: canvas)
        canvas.resignFirstResponder()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fit(force: false)
    }

    /// Shows the whole picture in what the bar and the tools leave, and lets it be zoomed from there.
    private func fit(force: Bool) {
        let covered = tools.frameObscured(in: view)
        let foot = covered.isNull ? view.safeAreaInsets.bottom : max(0, view.bounds.maxY - covered.minY)
        let room = CGSize(
            width: canvas.bounds.width - 2 * Theme.Spacing.m,
            height: canvas.bounds.height - foot - 2 * Theme.Spacing.m)
        guard room.width > 0, room.height > 0, force || room != fitted else { return }
        fitted = room
        let scale = min(room.width / page.width, room.height / page.height)
        canvas.minimumZoomScale = scale
        canvas.maximumZoomScale = scale * 8
        canvas.zoomScale = scale
        settle(above: foot)
    }

    /// Keeps the picture under its strokes and in the middle of the room it has.
    private func settle(above foot: CGFloat? = nil) {
        let size = CGSize(width: page.width * canvas.zoomScale, height: page.height * canvas.zoomScale)
        paper.frame = CGRect(origin: .zero, size: size)
        canvas.contentSize = size
        let bottom = foot ?? canvas.contentInset.bottom - max(canvas.contentInset.top, 0)
        let across = max(Theme.Spacing.m, (canvas.bounds.width - size.width) / 2)
        let down = max(Theme.Spacing.m, (canvas.bounds.height - max(bottom, 0) - size.height) / 2)
        canvas.contentInset = UIEdgeInsets(
            top: down, left: across, bottom: down + max(bottom, 0), right: across)
        if foot != nil { canvas.contentOffset = CGPoint(x: -across, y: -down) }
    }

    private var hasDrawn: Bool { !canvas.drawing.strokes.isEmpty }

    /// Escape leaves the way the bar does, and ⌘↩ hands the drawing over.
    override var keyCommands: [UIKeyCommand]? {
        guard presentedViewController == nil else { return nil }
        let leave = UIKeyCommand(
            title: String(localized: "Cancel"), action: #selector(leave), input: UIKeyCommand.inputEscape)
        guard hasDrawn else { return [leave] }
        return [
            leave,
            UIKeyCommand(
                title: String(localized: "Done"), action: #selector(finish), input: "\r",
                modifierFlags: .command),
        ]
    }

    /// Goes without the drawing, asking first when there is one: nothing else has a copy of it.
    @objc private func leave() {
        guard hasDrawn else { return dismiss(animated: true) }
        let sheet = UIAlertController(
            title: String(localized: "Discard the drawing?"), message: nil, preferredStyle: .actionSheet)
        sheet.addAction(
            UIAlertAction(title: String(localized: "Discard"), style: .destructive) { [weak self] _ in
                self?.dismiss(animated: true)
            })
        sheet.addAction(UIAlertAction(title: String(localized: "Keep"), style: .cancel))
        sheet.popoverPresentationController?.sourceItem = leaveItem
        present(sheet, animated: true)
    }

    private func updateItems() {
        doneItem.isEnabled = hasDrawn
        undoItem.isEnabled = canvas.undoManager?.canUndo ?? false
        redoItem.isEnabled = canvas.undoManager?.canRedo ?? false
    }

    /// Lays the strokes in while the screen goes, because a picture of sixteen megapixels takes longer
    /// than a finger waits for.
    @objc private func finish() {
        let picture = picture
        let drawing = canvas.drawing
        let page = CGRect(origin: .zero, size: page)
        let flat = Task.detached(priority: .userInitiated) {
            Self.flattened(picture, under: drawing, on: page)
        }
        dismiss(animated: true) { [onDone] in
            Task { onDone(await flat.value) }
        }
    }

    /// The picture with the strokes laid in, at its own size.
    private nonisolated static func flattened(
        _ picture: UIImage, under drawing: PKDrawing, on page: CGRect
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let full = CGRect(origin: .zero, size: picture.size)
        var strokes: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            strokes = drawing.image(from: page, scale: picture.size.width / max(page.width, 1))
        }
        return UIGraphicsImageRenderer(size: picture.size, format: format).image { _ in
            picture.draw(in: full)
            strokes?.draw(in: full)
        }
    }
}

extension StudioMarkupViewController: PKCanvasViewDelegate {
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { updateItems() }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { dropHint() }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { settle() }
}

extension StudioMarkupViewController: PKToolPickerObserver {
    func toolPickerFramesObscuredDidChange(_ toolPicker: PKToolPicker) { fit(force: true) }

    func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) { fit(force: true) }
}

/// Marking up what the next render starts from.
extension ImageStudioViewController {
    /// Draws on a picture that is held, which stays in its place among the others: the words address
    /// them by it.
    func markUp(_ reference: ImageGenReference) {
        let studio = self.studio
        let library = self.library
        present(
            named: reference.name, words: ImageGenWords.referenceHint(reference),
            reading: {
                if let data = await Self.contents(of: reference.path) { return data }
                guard let kept = reference.kept else { return nil }
                return await library.original(of: kept)
            },
            taking: { path in
                studio.replace(reference, with: ImageGenReference(path: path))
            })
    }

    /// Draws on a picture from the shelf, which stays as it is: what is drawn on is a copy, and the next
    /// render starts from that.
    func markUp(_ exhibit: ImageGenExhibit) {
        let studio = self.studio
        Theme.Haptics.tap()
        present(
            named: studio.fileName(of: exhibit), words: studio.caption(of: exhibit).words,
            reading: {
                guard let file = await studio.file(of: exhibit) else { return nil }
                return await Self.contents(of: file.path)
            },
            taking: { studio.attach(ImageGenReference(path: $0)) })
    }

    private nonisolated static func contents(of path: String) async -> Data? {
        guard !path.isEmpty else { return nil }
        return await Task.detached(priority: .userInitiated) { FileManager.default.contents(atPath: path) }
            .value
    }

    /// Brings the picture at its own size, up to what the machine is ever sent, and gives what comes of
    /// it a file.
    private func present(
        named name: String, words: String, reading: @escaping @MainActor () async -> Data?,
        taking: @escaping @MainActor (String) -> Void
    ) {
        Task { [weak self] in
            let data = await reading()
            let image = await Task.detached(priority: .userInitiated) {
                data.flatMap { ImageLibrary.downsample($0, longestSide: 4096) }
            }.value
            guard let self else { return }
            guard let image else { return self.notice(ImageGenWords.unreadable) }
            guard self.isUp else { return }
            let markup = StudioMarkupViewController(UIImage(cgImage: image), words: words) { [weak self] drawn in
                Task { [weak self] in
                    let path = await Task.detached(priority: .userInitiated) {
                        Self.keep(drawn, named: name)
                    }.value
                    guard let self, let path else { return }
                    taking(path)
                    self.promptView.becomeFirstResponder()
                }
            }
            let nav = UINavigationController(rootViewController: markup)
            nav.modalPresentationStyle = .fullScreen
            self.raise(nav)
        }
    }

    /// Written as what suits it: a photograph of many megapixels as a JPEG, and anything smaller whole.
    private nonisolated static func keep(_ drawn: UIImage, named name: String) -> String? {
        let isLarge = drawn.size.width * drawn.size.height > 5_000_000
        guard let data = isLarge ? drawn.jpegData(compressionQuality: 0.94) : drawn.pngData() else { return nil }
        let stem = (name as NSString).deletingPathExtension
        let plain = stem.replacing(/-[0-9a-f]{10}$/, with: "")
        return ImageGenFiles.stage(data, named: plain + "." + ImageBytes.kind(of: data).ext)
    }
}
