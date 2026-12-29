import CodingAgentKit
import TailscodeCore
import UIKit

/// A 3D model an agent made, under the words it came with: Blender's picture of it at a picture's
/// width, which turns under a finger, the way to full size, and what it is under that. A model that
/// could not be had is one quiet line instead.
final class Model3DCell: UICollectionViewCell, RowGapCell {
    static let reuseID = "Model3DCell"

    /// The frame a model stands in here, given and taken back by the chat's desk.
    var onFrame: ((FileReference, Model3DShelf.Held, Model3DFrameView?) -> Model3DFrameView)?
    var onLeave: ((Model3DFrameView) -> Void)?
    var onRetry: ((FileReference) -> Void)?
    /// The row's height moved (a file turned out to be missing), so the list measures it again.
    var onResized: (() -> Void)?

    var gapAbove: CGFloat = 0 {
        didSet { top.constant = gapAbove }
    }

    private lazy var top = column.topAnchor.constraint(equalTo: contentView.topAnchor)
    private let holder = UIView()
    private let waiting = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let open = Model3DCell.button("arrow.up.left.and.arrow.down.right", Model3DReading.openTitle)
    private let play = Model3DCell.button("play.fill", Model3DReading.playTitle)
    private let caption = UILabel()
    private let line = UILabel()
    private let column = UIStackView()
    private(set) weak var model: Model3DFrameView?
    private var spare: Model3DFrameView?
    private var file: FileReference?
    private var failed: Model3DFailure?
    private var listening: NSObjectProtocol?

    override init(frame: CGRect) {
        super.init(frame: frame)
        holder.backgroundColor = Theme.Color.assistantBubble
        holder.layer.cornerRadius = Theme.Radius.bubble
        holder.layer.cornerCurve = .continuous
        holder.clipsToBounds = true
        waiting.font = Theme.Ramp.font(.panelFootnote)
        waiting.textColor = Theme.Color.secondaryLabel
        waiting.textAlignment = .center
        waiting.numberOfLines = 2
        waiting.text = Model3DReading.preparing
        caption.font = Theme.Ramp.font(.panelFootnote)
        caption.textColor = Theme.Color.secondaryLabel
        caption.lineBreakMode = .byTruncatingMiddle
        line.font = Theme.Ramp.font(.panelFootnote)
        line.textColor = Theme.Color.tertiaryLabel
        line.numberOfLines = 3
        line.isUserInteractionEnabled = true
        spinner.hidesWhenStopped = true
        let pause = UIStackView(arrangedSubviews: [spinner, waiting])
        pause.axis = .vertical
        pause.spacing = Theme.Spacing.s
        for view in [holder, pause, open, play, column] { view.translatesAutoresizingMaskIntoConstraints = false }
        [holder, caption, line].forEach(column.addArrangedSubview)
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = Theme.Spacing.xs
        contentView.addSubview(column)
        [pause, open, play].forEach(holder.addSubview)
        let width = holder.widthAnchor.constraint(
            equalTo: contentView.widthAnchor, multiplier: CGFloat(ImagePreview.share(0.9, mine: false)))
        width.priority = UILayoutPriority(999)
        let height = holder.heightAnchor.constraint(equalTo: holder.widthAnchor, multiplier: 1 / Model3DOrbit.frame)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            top,
            column.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            column.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l),
            column.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -Theme.Spacing.l),
            holder.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            width, height,
            pause.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
            pause.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: Theme.Spacing.l),
            pause.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -Theme.Spacing.l),
            open.topAnchor.constraint(equalTo: holder.topAnchor),
            open.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            play.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            play.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
        ])
        open.addAction(UIAction { [weak self] _ in
            Theme.Haptics.tap()
            self?.model?.onOpen?()
        }, for: .primaryActionTriggered)
        play.addAction(UIAction { [weak self] _ in
            guard let surface = self?.model?.surface else { return }
            Theme.Haptics.tap()
            surface.play(!surface.isPlaying)
        }, for: .primaryActionTriggered)
        line.addGestureRecognizer(PressGesture(target: self, action: #selector(retry)))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A round button that stays readable on any picture and costs no blur.
    private static func button(_ symbol: String, _ title: String) -> UIButton {
        var look = UIButton.Configuration.plain()
        look.image = UIImage(
            systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        look.baseForegroundColor = Theme.Color.label
        look.background.backgroundColor = Theme.Color.background.withAlphaComponent(0.78)
        look.background.cornerRadius = 15
        look.background.backgroundInsets = NSDirectionalEdgeInsets(top: 7, leading: 7, bottom: 7, trailing: 7)
        look.contentInsets = .zero
        let button = UIButton(configuration: look)
        button.accessibilityLabel = title
        button.isPointerInteractionEnabled = true
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 44), button.heightAnchor.constraint(equalToConstant: 44),
        ])
        return button
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        if let listening { NotificationCenter.default.removeObserver(listening) }
        listening = nil
        letGo()
        file = nil
        failed = nil
        onFrame = nil
        onLeave = nil
        onRetry = nil
        onResized = nil
    }

    /// Gives the frame back. One that is only a picture is kept for the next model this cell shows.
    private func letGo() {
        guard let model else { return }
        model.onChange = nil
        spare = model.surface.isLive || model.surface.isWaking ? nil : model
        self.model = nil
        model.removeFromSuperview()
        onLeave?(model)
    }

    func configure(file: FileReference, backend: (any CodingAgentBackend)?) {
        let key = Model3DShelf.key(file)
        if self.file.map(Model3DShelf.key) != key { letGo() }
        self.file = file
        if let listening { NotificationCenter.default.removeObserver(listening) }
        listening = NotificationCenter.default.addObserver(
            forName: Model3DShelf.didChange, object: nil, queue: .main
        ) { [weak self] note in
            guard (note.userInfo?[Model3DShelf.keyInfo] as? String) == key else { return }
            MainActor.assumeIsolated { self?.render() }
        }
        Model3DShelf.shared.read(file, backend: backend)
        render(remeasuring: false)
    }

    /// Draws what the shelf knows of the model, asking for the row to be measured again only for a
    /// change that arrives after the cell was handed to the list, as `VideoTileCell` does.
    private func render(remeasuring: Bool = true) {
        guard let file else { return }
        let name = MediaTileReading.name(of: file)
        let state = Model3DShelf.shared.state(for: file)
        let wasFailed = failed != nil
        if case .failed(let failure)? = state {
            failed = failure
            line.text = Model3DReading.words(failure, name: name)
            line.accessibilityTraits = failure.isRetryable ? .button : .staticText
            line.isHidden = false
            holder.isHidden = true
            caption.isHidden = true
            if !wasFailed, remeasuring { onResized?() }
            return
        }
        failed = nil
        line.isHidden = true
        holder.isHidden = false
        caption.isHidden = false
        defer { if wasFailed, remeasuring { onResized?() } }
        guard case .ready(let held)? = state else {
            caption.text = Model3DReading.caption(name: name, facts: nil)
            spinner.startAnimating()
            waiting.isHidden = false
            open.isHidden = true
            play.isHidden = true
            return
        }
        spinner.stopAnimating()
        waiting.isHidden = true
        open.isHidden = false
        caption.text = Model3DReading.caption(name: name, facts: held.facts)
        guard let frame = onFrame?(file, held, model ?? spare) else { return }
        spare = nil
        seat(frame)
        syncPlay()
    }

    private func seat(_ frame: Model3DFrameView) {
        if model !== frame { model?.removeFromSuperview() }
        model = frame
        frame.onChange = { [weak self] in self?.syncPlay() }
        guard frame.superview !== holder else { return }
        frame.translatesAutoresizingMaskIntoConstraints = false
        holder.insertSubview(frame, at: 0)
        NSLayoutConstraint.activate([
            frame.topAnchor.constraint(equalTo: holder.topAnchor),
            frame.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            frame.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            frame.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
        ])
    }

    private func syncPlay() {
        guard let surface = model?.surface else { return }
        play.isHidden = !surface.canPlay
        play.configuration?.image = UIImage(
            systemName: surface.isPlaying ? "pause.fill" : "play.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        play.accessibilityLabel = surface.isPlaying ? Model3DReading.pauseTitle : Model3DReading.playTitle
    }

    @objc private func retry() {
        guard let file, failed?.isRetryable == true else { return }
        Theme.Haptics.tap()
        onRetry?(file)
    }
}
