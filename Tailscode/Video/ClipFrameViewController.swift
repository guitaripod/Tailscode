import AVFoundation
import TailscodeCore
import UIKit

/// A clip standing still so a frame of it can be chosen: the frame large, the whole clip as a strip under
/// it to slide along, a step either way for the last bit, and what the frame is for.
///
/// Seeking is always to the exact frame. The player is asked for one at a time and for wherever the
/// finger is by the time it has answered, so a fast slide never leaves a queue of frames behind it. What
/// is taken is read out of the clip at its own size, never off the screen.
@MainActor
final class ClipFrameViewController: UIViewController {
    /// The frame has a file of the Studio's own and is on its way there.
    var onTake: ((ClipFrameViewController, StudioParcel) -> Void)?

    private let source: URL
    private let name: String
    private let player: AVPlayer
    private let screen = PlayerScreen()
    private let strip = ClipFilmstrip()
    private let place = UILabel()
    private let hint = UILabel()
    private let earlier = UIButton(configuration: .gray())
    private let later = UIButton(configuration: .gray())
    private let takes = UIStackView()
    private let foot = UIStackView()
    private var frames: ClipFrames?
    private var wanted: Double
    private var shown: Double?
    private var isSeeking = false
    private var isTaking = false {
        didSet { if isTaking != oldValue { restate() } }
    }

    init(source: URL, name: String, at seconds: Double?) {
        self.source = source
        self.name = name
        wanted = max(0, seconds ?? 0)
        player = AVPlayer(url: source)
        player.isMuted = true
        player.actionAtItemEnd = .pause
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        title = StudioParcelWords.chooseFrame
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        screen.playerLayer.player = player
        screen.playerLayer.videoGravity = .resizeAspect
        screen.isAccessibilityElement = true
        screen.accessibilityTraits = .image
        strip.onSlide = { [weak self] seconds in self?.go(to: seconds) }
        strip.onStep = { [weak self] step in self?.step(step) }
        dressPlace()
        dressTakes()
        arrange()
        restate()
        read()
    }

    private func dressPlace() {
        place.font = UIFontMetrics(forTextStyle: .title3).scaledFont(
            for: .monospacedDigitSystemFont(ofSize: 20, weight: .semibold), maximumPointSize: 30)
        place.adjustsFontForContentSizeCategory = true
        place.textColor = Theme.Color.label
        place.textAlignment = .center
        hint.font = Theme.Ramp.font(.panelFootnote)
        hint.adjustsFontForContentSizeCategory = true
        hint.textColor = Theme.Color.secondaryLabel
        hint.textAlignment = .center
        hint.numberOfLines = 0
        for (button, symbol, words, step) in [
            (earlier, "backward.frame", StudioParcelWords.earlier, -1),
            (later, "forward.frame", StudioParcelWords.later, 1),
        ] {
            button.configuration?.image = UIImage(
                systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(weight: .semibold))
            button.configuration?.cornerStyle = .capsule
            button.accessibilityLabel = words
            button.addAction(UIAction { [weak self] _ in self?.step(step) }, for: .touchUpInside)
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 56),
                button.heightAnchor.constraint(equalToConstant: 44),
            ])
        }
    }

    private func dressTakes() {
        takes.axis = .horizontal
        takes.distribution = .fillEqually
        takes.spacing = Theme.Spacing.m
        for errand in StudioErrand.picture {
            var look = errand == .edit ? UIButton.Configuration.filled() : .tinted()
            look.title = errand.frameTitle
            look.image = UIImage(systemName: errand.symbol)
            look.imagePlacement = .top
            look.imagePadding = Theme.Spacing.xs
            look.cornerStyle = .large
            look.contentInsets = NSDirectionalEdgeInsets(
                top: Theme.Spacing.m, leading: Theme.Spacing.s, bottom: Theme.Spacing.m, trailing: Theme.Spacing.s)
            look.titleLineBreakMode = .byWordWrapping
            look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { words in
                var words = words
                words.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(
                    for: .systemFont(ofSize: 15, weight: .semibold), maximumPointSize: 22)
                return words
            }
            let button = UIButton(configuration: look)
            button.accessibilityHint = errand.hint
            button.addAction(UIAction { [weak self] _ in self?.take(errand) }, for: .touchUpInside)
            takes.addArrangedSubview(button)
        }
    }

    private func arrange() {
        let steps = UIStackView(arrangedSubviews: [earlier, place, later])
        steps.axis = .horizontal
        steps.alignment = .center
        steps.distribution = .equalCentering
        for part in [steps, strip, hint, takes] { foot.addArrangedSubview(part) }
        foot.axis = .vertical
        foot.spacing = Theme.Spacing.m
        foot.setCustomSpacing(Theme.Spacing.l, after: hint)
        for part in [screen, foot] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let safe = view.safeAreaLayoutGuide
        let width = foot.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -2 * Theme.Spacing.l)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            screen.topAnchor.constraint(equalTo: safe.topAnchor, constant: Theme.Spacing.s),
            screen.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            screen.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            screen.bottomAnchor.constraint(equalTo: foot.topAnchor, constant: -Theme.Spacing.m),
            foot.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            foot.widthAnchor.constraint(lessThanOrEqualToConstant: 640),
            foot.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -Theme.Spacing.m),
            strip.heightAnchor.constraint(equalToConstant: 52),
            width,
        ])
        foot.setContentCompressionResistancePriority(.required, for: .vertical)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let isShort = view.bounds.height < 440
        hint.isHidden = isShort && !isTaking
        foot.spacing = isShort ? Theme.Spacing.s : Theme.Spacing.m
    }

    /// Learns how long the clip is before anything can be chosen in it.
    private func read() {
        Task { [weak self, source] in
            let frames = await ClipStills.frames(of: source)
            guard let self else { return }
            guard let frames else { return self.say(StudioParcelWords.noFrame, tone: Theme.Color.danger) }
            self.frames = frames
            self.strip.show(source, frames: frames)
            self.go(to: self.wanted)
            self.restate()
        }
    }

    private func step(_ count: Int) {
        guard let frames, !isTaking else { return }
        Theme.Haptics.selection()
        go(to: frames.step(from: wanted, by: count))
    }

    private func go(to seconds: Double) {
        guard let frames, !isTaking else { return }
        wanted = frames.moment(frames.index(at: seconds))
        place.text = mark
        strip.stand(at: wanted)
        screen.accessibilityLabel = mark
        restateSteps()
        chase()
    }

    private func chase() {
        guard !isSeeking, shown != wanted else { return }
        isSeeking = true
        let aim = wanted
        player.seek(
            to: CMTime(seconds: aim, preferredTimescale: 60_000), toleranceBefore: .zero, toleranceAfter: .zero
        ) { [weak self] arrived in
            DispatchQueue.main.async {
                MainThread.call {
                    guard let self else { return }
                    self.isSeeking = false
                    if arrived { self.shown = aim }
                    if self.wanted != aim { self.chase() }
                }
            }
        }
    }

    private var mark: String { frames?.mark(at: wanted) ?? ClipFrames.label(wanted) }

    private func restateSteps() {
        guard let frames else { return }
        let index = frames.index(at: wanted)
        earlier.isEnabled = !isTaking && index > 0
        later.isEnabled = !isTaking && index < frames.count - 1
    }

    private func restate() {
        let isReady = frames != nil && !isTaking
        for case let button as UIButton in takes.arrangedSubviews { button.isEnabled = isReady }
        strip.isUserInteractionEnabled = isReady
        for button in [earlier, later] { button.isEnabled = isReady }
        restateSteps()
        if place.text == nil { place.text = mark }
        say(isTaking ? StudioParcelWords.fetching : StudioParcelWords.frameHint, tone: Theme.Color.secondaryLabel)
    }

    private func say(_ words: String, tone: UIColor) {
        hint.text = words
        hint.textColor = tone
        view.setNeedsLayout()
    }

    private func take(_ errand: StudioErrand) {
        guard frames != nil, !isTaking else { return }
        Theme.Haptics.tap()
        isTaking = true
        let moment = wanted
        Task { [weak self, source, name] in
            let parcel = await StudioCourier.parcel(clip: source, named: name, at: moment, for: errand)
            guard let self else { return }
            guard let parcel else {
                self.isTaking = false
                Theme.Haptics.error()
                self.say(StudioParcelWords.noFrame, tone: Theme.Color.danger)
                return UIAccessibility.post(notification: .announcement, argument: StudioParcelWords.noFrame)
            }
            self.onTake?(self, parcel)
        }
    }

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    override var keyCommands: [UIKeyCommand]? {
        let close = UIKeyCommand(
            title: ImageGenSurface.dismissTitle, action: #selector(closeFromKeyboard), input: UIKeyCommand.inputEscape)
        let steps = [
            UIKeyCommand(
                title: StudioParcelWords.earlier, action: #selector(stepBack), input: UIKeyCommand.inputLeftArrow),
            UIKeyCommand(
                title: StudioParcelWords.later, action: #selector(stepOn), input: UIKeyCommand.inputRightArrow),
        ]
        let uses = [
            UIKeyCommand(title: StudioErrand.edit.frameTitle, action: #selector(edit), input: "e"),
            UIKeyCommand(title: StudioErrand.animate.frameTitle, action: #selector(animate), input: "a"),
        ]
        return [close] + steps + uses
    }

    @objc private func closeFromKeyboard() { dismiss(animated: true) }
    @objc private func stepBack() { step(-1) }
    @objc private func stepOn() { step(1) }
    @objc private func edit() { take(.edit) }
    @objc private func animate() { take(.animate) }
}

/// The view a player draws into.
private final class PlayerScreen: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// A clip end to end as a row of its frames with a mark where it stands. A finger anywhere on it takes
/// the mark there and along.
@MainActor
final class ClipFilmstrip: UIControl {
    var onSlide: ((Double) -> Void)?
    var onStep: ((Int) -> Void)?

    private let row = UIStackView()
    private let mark = UIView()
    private var source: URL?
    private var frames: ClipFrames?
    private var seconds = 0.0
    private var drawing: Task<Void, Never>?
    private var drawnWidth: CGFloat = 0

    private static let corner: CGFloat = 10
    private static let markWidth: CGFloat = 5

    override init(frame: CGRect) {
        super.init(frame: frame)
        row.distribution = .fillEqually
        row.isUserInteractionEnabled = false
        row.clipsToBounds = true
        row.layer.cornerRadius = Self.corner
        row.layer.cornerCurve = .continuous
        row.backgroundColor = Theme.Color.secondaryBackground
        mark.isUserInteractionEnabled = false
        mark.backgroundColor = Theme.Color.accent
        mark.layer.cornerRadius = Self.markWidth / 2
        mark.layer.shadowOpacity = 0.35
        mark.layer.shadowRadius = 3
        mark.layer.shadowOffset = .zero
        mark.isHidden = true
        addSubview(row)
        addSubview(mark)
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = StudioParcelWords.chooseFrame
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit { drawing?.cancel() }

    func show(_ source: URL, frames: ClipFrames) {
        self.source = source
        self.frames = frames
        mark.isHidden = false
        drawnWidth = 0
        setNeedsLayout()
    }

    func stand(at seconds: Double) {
        self.seconds = seconds
        accessibilityValue = frames?.mark(at: seconds) ?? ClipFrames.label(seconds)
        placeMark()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        row.frame = bounds.insetBy(dx: 0, dy: 4)
        placeMark()
        guard abs(bounds.width - drawnWidth) > 1, bounds.width > 0, frames != nil else { return }
        drawnWidth = bounds.width
        draw()
    }

    private func placeMark() {
        guard let frames, frames.last > 0 else {
            mark.frame = CGRect(x: 0, y: 0, width: Self.markWidth, height: bounds.height)
            return
        }
        let share = min(max(seconds / frames.last, 0), 1)
        mark.frame = CGRect(
            x: share * (bounds.width - Self.markWidth), y: 0, width: Self.markWidth, height: bounds.height)
    }

    /// Fills the row with as many frames as fit it at their own shape. They only say where in the clip a
    /// place is, so each is small and the nearest one that is cheap to read.
    private func draw() {
        guard let source, let frames else { return }
        drawing?.cancel()
        let height = row.bounds.height
        let width = row.bounds.width
        let scale = traitCollection.displayScale
        drawing = Task { [weak self] in
            let reader = AVAssetImageGenerator(asset: AVURLAsset(url: source))
            reader.appliesPreferredTrackTransform = true
            reader.maximumSize = CGSize(width: 0, height: height * scale)
            guard let first = try? await reader.image(at: .zero).image, first.height > 0 else { return }
            let shape = CGFloat(first.width) / CGFloat(first.height)
            let count = min(24, max(1, Int((width / (height * max(shape, 0.3))).rounded(.up))))
            guard let self, !Task.isCancelled else { return }
            self.lay(count, first: first)
            for index in stride(from: 1, to: count, by: 1) {
                let moment = frames.last * (Double(index) + 0.5) / Double(count)
                guard !Task.isCancelled,
                    let image = try? await reader.image(at: CMTime(seconds: moment, preferredTimescale: 600)).image
                else { continue }
                self.fill(index, with: image)
            }
        }
    }

    /// The first frame stands in for each of them until it has its own.
    private func lay(_ count: Int, first: CGImage) {
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for _ in 0..<count {
            let tile = UIImageView(image: UIImage(cgImage: first))
            tile.contentMode = .scaleAspectFill
            tile.clipsToBounds = true
            row.addArrangedSubview(tile)
        }
    }

    private func fill(_ index: Int, with image: CGImage) {
        guard row.arrangedSubviews.indices.contains(index) else { return }
        (row.arrangedSubviews[index] as? UIImageView)?.image = UIImage(cgImage: image)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        slide(touch)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        slide(touch)
        return true
    }

    private func slide(_ touch: UITouch) {
        guard let frames, bounds.width > Self.markWidth else { return }
        let share = (touch.location(in: self).x - Self.markWidth / 2) / (bounds.width - Self.markWidth)
        onSlide?(min(max(share, 0), 1) * frames.last)
    }

    override func accessibilityIncrement() { onStep?(1) }
    override func accessibilityDecrement() { onStep?(-1) }
}
