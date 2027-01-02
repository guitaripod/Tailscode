import TailscodeCore
import UIKit

/// Chips laid out in as many rows as they need. A decision is its value in full, which is never cut: chips that
/// come close to one row stand a little tighter to make it, else the one there is no room for starts the next
/// row, and a chip wider than the dock wraps its own words rather than losing them. Larger Text only makes the
/// rows taller.
final class StudioChipFlow: UIView {
    static let minimumHeight: CGFloat = 34
    private static let minimumWidth: CGFloat = 38
    /// What a chip has beside its words, and gives up to fit the row it is in.
    fileprivate static let inset: CGFloat = 11
    private static let give: CGFloat = 4

    private var chips: [UIView] = []
    private var fuller: UIView?
    private var measuredWidth: CGFloat = 0
    private var isTight = false

    /// - Parameter fuller: the first of them with more to say, which stands in its place wherever all of them still
    ///   make one row.
    func set(_ next: [UIView], fuller: UIView? = nil) {
        (chips + [self.fuller].compactMap { $0 }).forEach { $0.removeFromSuperview() }
        chips = next
        self.fuller = fuller
        ([fuller].compactMap { $0 } + chips).forEach(addSubview)
        measuredWidth = 0
        isTight = false
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    /// The chips that stand in a row this wide, and how large each is.
    private func standing(within width: CGFloat) -> (chips: [UIView], sizes: [CGSize]) {
        let sizes = chips.map { size(of: $0, within: width, tight: isTight) }
        guard let fuller else { return (chips, sizes) }
        let longer = [size(of: fuller, within: width, tight: false)] + sizes.dropFirst()
        guard rows(of: longer, within: width).height <= (longer.map(\.height).max() ?? 0) else { return (chips, sizes) }
        return ([fuller] + chips.dropFirst(), longer)
    }

    override var intrinsicContentSize: CGSize {
        let width = bounds.width > 0 ? bounds.width : UIScreen.main.bounds.width
        return CGSize(width: UIView.noIntrinsicMetric, height: place(width: width, apply: false))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: place(width: size.width, apply: false))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        _ = place(width: bounds.width, apply: true)
        if abs(measuredWidth - bounds.width) > 0.5 {
            measuredWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
    }

    private func place(width: CGFloat, apply: Bool) -> CGFloat {
        guard width > 0, !chips.isEmpty else { return Self.minimumHeight }
        let (standing, sizes) = standing(within: width)
        var taken = rows(of: sizes, within: width)
        let tighter = sizes.map { CGSize(width: max($0.width - 2 * Self.give, Self.minimumWidth), height: $0.height) }
        let closer = rows(of: tighter, within: width)
        let isTighter = closer.height < taken.height
        if isTighter { taken = closer }
        guard apply else { return taken.height }
        tighten(isTighter)
        let isMirrored = effectiveUserInterfaceLayoutDirection == .rightToLeft
        fuller?.isHidden = standing.first !== fuller
        chips[0].isHidden = fuller != nil && standing.first === fuller
        for (chip, frame) in zip(standing, taken.frames) {
            chip.frame = isMirrored ? frame.offsetBy(dx: width - frame.maxX - frame.minX, dy: 0) : frame
        }
        return taken.height
    }

    private func tighten(_ tightens: Bool) {
        guard tightens != isTight else { return }
        isTight = tightens
        for case let button as UIButton in chips {
            button.configuration?.contentInsets.leading = Self.inset - (tightens ? Self.give : 0)
            button.configuration?.contentInsets.trailing = Self.inset - (tightens ? Self.give : 0)
        }
    }

    /// How large a chip is with all the room beside its words it is meant to have.
    private func size(of chip: UIView, within width: CGFloat, tight: Bool) -> CGSize {
        var size = chip.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        if tight { size.width += 2 * Self.give }
        if size.width > width {
            size = chip.systemLayoutSizeFitting(
                CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        }
        return CGSize(
            width: min(max(size.width, Self.minimumWidth), width), height: max(size.height, Self.minimumHeight))
    }

    private func rows(of sizes: [CGSize], within width: CGFloat) -> (frames: [CGRect], height: CGFloat) {
        let gap = Theme.Spacing.xs + 1
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for size in sizes {
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + gap
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + gap
            rowHeight = max(rowHeight, size.height)
        }
        return (frames, y + rowHeight)
    }
}

/// The words box. It tells its owner when its width is known or changes, because how tall the box
/// must be depends on how wide it is, and the first layout of a dock inside a glass view can come
/// after the screen's own has finished.
final class StudioPromptView: UITextView {
    var onWidth: (() -> Void)?
    /// Pictures pasted into the box, for a studio that starts from them.
    var onPictures: (([NSItemProvider]) -> Void)?
    private var lastWidth: CGFloat = 0

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), onPictures != nil, PhoneClipboard.holdsPicture(.general) {
            return true
        }
        return super.canPerformAction(action, withSender: sender)
    }

    /// A picture on the clipboard is something to start from, not something to write into the words, and
    /// words that came with a picture of themselves are words.
    override func paste(_ sender: Any?) {
        guard let onPictures, PhoneClipboard.holdsPicture(.general) else { return super.paste(sender) }
        let things = UIPasteboard.general.itemProviders
        let pictures = things.filter { PhoneClipboard.shape(of: $0) == .picture }
        if pictures.count < things.count { super.paste(sender) }
        onPictures(pictures)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard abs(bounds.width - lastWidth) > 0.5 else { return }
        lastWidth = bounds.width
        onWidth?()
    }
}

/// A chip as low as a row of text and as easy to hit as any other button: what is just over and under it
/// is its own as well.
private final class StudioChipButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let more = max(0, (44 - bounds.height) / 2)
        return bounds.insetBy(dx: -2, dy: -more).contains(point)
    }
}

/// The decision chips both studios wear: a capsule with the value in full, and a mark before it where the
/// value alone would not say what it is about. The decision's name is what a screen reader says first and
/// what the chip's menu is headed by.
enum StudioChip {
    @MainActor
    static func button(
        label: String, value: String, tint: UIColor? = nil, mark: UIImage? = nil
    ) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.background.backgroundColor = Theme.Color.label.withAlphaComponent(0.08)
        config.cornerStyle = .capsule
        config.titleLineBreakMode = .byWordWrapping
        config.imagePadding = 5
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: StudioChipFlow.inset, bottom: 6, trailing: StudioChipFlow.inset)
        config.image = mark
        config.baseForegroundColor = tint ?? Theme.Color.label
        var body = AttributedString(value)
        body.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
            for: .systemFont(ofSize: 14, weight: .medium), maximumPointSize: 24)
        config.attributedTitle = body
        let button = StudioChipButton(configuration: config)
        button.accessibilityLabel = "\(label), \(value)"
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: StudioChipFlow.minimumHeight)
            .isActive = true
        button.hoverStyle = UIHoverStyle(effect: .highlight, shape: .capsule)
        return button
    }

    /// A symbol at the size a chip wears one.
    @MainActor
    static func symbol(_ name: String) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
    }

    /// The shape a picture will have, drawn: its height over its width.
    @MainActor
    static func shape(_ ratio: CGFloat) -> UIImage {
        let long: CGFloat = 13
        let size = ratio > 1 ? CGSize(width: long / ratio, height: long) : CGSize(width: long, height: long * ratio)
        let box = CGRect(origin: .zero, size: CGSize(width: size.width + 2, height: long + 2))
        return UIGraphicsImageRenderer(bounds: box).image { _ in
            let outline = UIBezierPath(
                roundedRect: CGRect(x: 1, y: (box.height - size.height) / 2, width: size.width, height: size.height),
                cornerRadius: 2.5)
            outline.lineWidth = 1.6
            UIColor.black.setStroke()
            outline.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }

    /// A chip that opens a menu, as a mark alone. Only for one whose words say nothing is in force: a
    /// decision that was made keeps its words, whatever room they take.
    @MainActor
    static func mark(of chip: UIButton) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.background.backgroundColor = Theme.Color.label.withAlphaComponent(0.08)
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: StudioChipFlow.inset, bottom: 0, trailing: StudioChipFlow.inset)
        config.baseForegroundColor = Theme.Color.label
        config.image = UIImage(
            systemName: "ellipsis",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        let button = StudioChipButton(configuration: config)
        button.hoverStyle = UIHoverStyle(effect: .highlight, shape: .capsule)
        button.menu = chip.menu
        button.showsMenuAsPrimaryAction = chip.showsMenuAsPrimaryAction
        button.accessibilityLabel = chip.accessibilityLabel
        return button
    }
}

/// The machine in the bar: a status dot that breathes only while a job runs, whose machine it is,
/// and the one fact worth knowing before pressing Render. It opens the machine sheet, or the list of who
/// paints where it was given one, and wears the failure tone when the machine cannot paint at all. Words are
/// Core's.
final class StudioMachinePill: UIControl {
    private let glass = Theme.Glass.view()
    private let dot = UIView()
    private let badge = ActivityBadgeView(pointSize: 9)
    private let mark = UIImageView()
    private let label = UILabel()
    private var isRefused = false
    /// What a press opens in the place of its action.
    var list: (() -> UIMenu?)? {
        didSet {
            isContextMenuInteractionEnabled = list != nil
            showsMenuAsPrimaryAction = list != nil
        }
    }
    private var told: (reading: StudioMachineReading?, working: Bool, symbol: String?)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        repaintsLayers()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (pill: Self, _) in
            pill.told.map { pill.apply($0.reading, working: $0.working, symbol: $0.symbol) }
        }
        layer.cornerCurve = .continuous
        glass.isUserInteractionEnabled = false
        glass.translatesAutoresizingMaskIntoConstraints = false
        if #available(iOS 26.0, *) {
            glass.cornerConfiguration = .capsule()
        } else {
            glass.clipsToBounds = true
        }
        addSubview(glass)
        hoverStyle = UIHoverStyle(effect: .highlight, shape: .capsule)
        dot.layer.cornerRadius = 4
        dot.translatesAutoresizingMaskIntoConstraints = false
        badge.translatesAutoresizingMaskIntoConstraints = false
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.isUserInteractionEnabled = false
        let row = UIStackView(arrangedSubviews: [dotHolder(), label])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 40),
            widthAnchor.constraint(lessThanOrEqualToConstant: 260),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { showsPress(isHighlighted) }
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let menu = list?() else { return nil }
        let configuration = UIContextMenuConfiguration(actionProvider: { _ in menu })
        configuration.preferredMenuElementOrder = .fixed
        return configuration
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        layer.borderWidth = isRefused ? 1.5 : 0
        layer.borderColor = Theme.Color.danger.cgColor
        if #unavailable(iOS 26.0) { glass.layer.cornerRadius = bounds.height / 2 }
    }

    private func dotHolder() -> UIView {
        let holder = UIView()
        holder.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(dot)
        holder.addSubview(badge)
        mark.translatesAutoresizingMaskIntoConstraints = false
        mark.tintColor = Theme.Color.accent
        mark.contentMode = .center
        holder.addSubview(mark)
        let wide = holder.widthAnchor.constraint(equalToConstant: 12)
        wide.priority = .defaultHigh
        NSLayoutConstraint.activate([
            wide,
            mark.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            mark.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            mark.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
            holder.heightAnchor.constraint(equalToConstant: 12),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
            dot.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            dot.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
            badge.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            badge.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
        ])
        return holder
    }

    /// - Parameter symbol: what stands for one that is no computer, in the place of the computer's light.
    func apply(_ reading: StudioMachineReading?, working: Bool, symbol: String? = nil) {
        told = (reading, working, symbol)
        isHidden = reading == nil
        guard let reading else { return }
        let tone = reading.cannotPaint ? ActivityTone.danger : reading.tone
        dot.backgroundColor = tone.color
        let font = Theme.Font.capped(.footnote, maximum: 17)
        let isMarked = symbol != nil && !working
        mark.image = isMarked
            ? symbol.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(font: font)) } : nil
        dot.isHidden = working || isMarked
        badge.activity = working ? .working : nil
        isRefused = reading.cannotPaint
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        label.numberOfLines = stacked ? 2 : 1
        let boldFont = UIFont.systemFont(ofSize: font.pointSize, weight: .semibold)
        let text = NSMutableAttributedString(
            string: reading.name,
            attributes: [.font: boldFont, .foregroundColor: Theme.Color.label])
        text.append(
            NSAttributedString(
                string: stacked ? "\n\(reading.fact)" : " · \(reading.fact)",
                attributes: [
                    .font: font,
                    .foregroundColor: reading.cannotPaint
                        ? Theme.Color.danger : Theme.Color.secondaryLabel,
                ]))
        label.attributedText = text
        accessibilityLabel = reading.spoken
        accessibilityHint = list == nil ? ImageGenMachineWords.title : PaintWords.title
        setNeedsLayout()
    }
}

extension UIView {
    /// A layer keeps the colour it was handed, where a view's own follow light, dark and the theme: this
    /// has them handed over again, by the layout that did it the first time.
    func repaintsLayers() {
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: Self, _) in view.setNeedsLayout()
        }
    }
}

/// The helper list, which is the same list wherever a brief can be rewritten: every machine that
/// answered the last survey and the models each serves, the current one marked, with looking
/// again and switching the helper off. One helper is filed on the device and offered in the image
/// studio and the video forge alike, so the menu lives here once.
enum StudioHelperMenu {
    @MainActor
    private static var deviceSymbol: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
    }

    @MainActor
    static func make() -> UIMenu {
        let studio = ImageStudio.shared
        let current = studio.helper
        let models = UIDeferredMenuElement.offered { complete in
            let build: @MainActor @Sendable ([YourModelServer]) -> Void = { servers in
                var groups: [UIMenuElement] = servers.map { server in
                    UIMenu(
                        title: server.heading, options: .displayInline,
                        children: server.rows(filed: studio.helper).prefix(24).map { row in
                            UIAction(title: row.title, subtitle: row.detail, state: row.isFiled ? .on : .off) { _ in
                                studio.setHelper(row.candidate)
                            }
                        })
                }
                if groups.isEmpty {
                    groups.append(
                        UIAction(
                            title: ImageGenRewriteWords.noneFoundTitle(besideDevice: BriefDevice.helper != nil),
                            subtitle: ImageGenRewriteWords.noneFoundHint, attributes: .disabled
                        ) { _ in })
                }
                complete(groups)
            }
            Task { @MainActor in
                if studio.helperServers.isEmpty {
                    studio.surveyHelpers(then: build)
                } else {
                    build(studio.helperServers)
                }
            }
        }
        var children: [UIMenuElement] = [models]
        if let device = BriefDevice.helper {
            let row = UIAction(
                title: device.name, subtitle: BriefDeviceWords.staysHere, image: UIImage(systemName: deviceSymbol),
                state: current?.isOnDevice == true ? .on : .off
            ) { _ in studio.writeOnDevice() }
            children.insert(UIMenu(options: .displayInline, children: [row]), at: 0)
        }
        children.append(
            UIAction(
                title: ImageGenRewriteWords.lookAgainTitle,
                subtitle: ImageGenRewriteWords.lookAgainHint,
                image: UIImage(systemName: "arrow.clockwise")
            ) { _ in studio.surveyHelpers() })
        if let current, !current.isOnDevice {
            children.append(
                UIAction(
                    title: current.enabled
                        ? ImageGenRewriteWords.offTitle : ImageGenRewriteWords.onTitle,
                    subtitle: current.enabled ? ImageGenWords.helperOffHint : current.displayHost,
                    image: UIImage(
                        systemName: current.enabled ? "wand.and.stars.inverse" : "wand.and.stars")
                ) { _ in studio.toggleHelper() })
        }
        children.append(
            UIAction(
                title: YourModelWords.menuTitle, subtitle: YourModelWords.menuHint,
                image: UIImage(systemName: "sparkles")
            ) { _ in YourModelViewController.presentModally() })
        return UIMenu(title: ImageGenRewriteWords.chooseTitle, children: children)
    }
}

/// Enhance and the helper beside it, worn at the trailing edge of a words box: one press asks the
/// helper to write the brief out (and, once taken, gives the typed sentence back), the chevron
/// opens the list of who would write. The same two controls sit on the image brief and the video
/// brief, because the question is the same and only the helper's instructions differ.
final class StudioEnhanceControl: UIView {
    var onEnhance: (() -> Void)?

    private let enhance = UIButton(type: .system)
    private let chooser = UIButton(type: .system)
    private var worn: Face?

    /// Everything the control's look is made from: a new button configuration and menu are only made
    /// when one of these moved.
    private struct Face: Equatable {
        let busy, undoing, enabled, stops, isWanted, recalling: Bool
        let helper: ImageGenHelper?
        let textSize: UIContentSizeCategory
        let accent: UIColor
    }

    /// Short enough that the control sits in the foot of a two-line box without covering the
    /// first line, which is what lets the words flow around it instead of under it.
    static let height: CGFloat = 26
    private static let insets = NSDirectionalEdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8)

    override init(frame: CGRect) {
        super.init(frame: frame)
        var config = Theme.Glass.buttonConfiguration()
        config.cornerStyle = .capsule
        config.buttonSize = .small
        config.imagePadding = Theme.Spacing.xs
        config.contentInsets = Self.insets
        enhance.configuration = config
        enhance.addAction(UIAction { [weak self] _ in self?.onEnhance?() }, for: .touchUpInside)
        var drop = Theme.Glass.buttonConfiguration()
        drop.cornerStyle = .capsule
        drop.buttonSize = .small
        drop.contentInsets = Self.insets
        drop.image = UIImage(
            systemName: "chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold))
        chooser.configuration = drop
        chooser.showsMenuAsPrimaryAction = true
        chooser.accessibilityLabel = ImageGenRewriteWords.chooseTitle
        chooser.accessibilityHint = ImageGenRewriteWords.chooseHint
        let row = UIStackView(arrangedSubviews: [enhance, chooser])
        row.axis = .horizontal
        row.spacing = 2
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// What the control says for the state the brief is in. `undoing` is the paragraph just taken,
    /// which one press gives the typed sentence back for. A press while the paragraph is still being
    /// written is the owner's to answer, where it can be. `isWanted` is a brief so short that the model
    /// would invent most of the frame, which this is the cure for. `recalling` is an empty box beside a
    /// picture with words: there is nothing to write out, so the control offers those words instead.
    func apply(
        busy: Bool, undoing: Bool, enabled: Bool, helper: ImageGenHelper?, stops: Bool = false,
        isWanted: Bool = false, recalling: Bool = false
    ) {
        let face = Face(
            busy: busy, undoing: undoing, enabled: enabled, stops: stops, isWanted: isWanted,
            recalling: recalling, helper: helper, textSize: traitCollection.preferredContentSizeCategory,
            accent: Theme.Color.accent.resolvedColor(with: traitCollection))
        guard face != worn else { return }
        worn = face
        let title = recalling
            ? ImageGenAction.recall.title
            : (busy
                ? ImageGenWords.enhancingTitle
                : (undoing ? ImageGenWords.undoTitle : ImageGenWords.enhanceTitle))
        var config = enhance.configuration ?? Theme.Glass.buttonConfiguration()
        let mark = UIImage(
            systemName: recalling
                ? ImageGenAction.recall.symbol
                : (busy
                    ? (stops ? "stop.fill" : "hourglass")
                    : (undoing ? "arrow.uturn.backward" : "wand.and.stars")),
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        let isLit = busy || undoing || isWanted || recalling
        config.image = isLit ? mark?.withTintColor(Theme.Color.accent, renderingMode: .alwaysOriginal) : mark
        var attributed = AttributedString(title)
        attributed.font = Theme.Font.capped(.caption1, maximum: 15)
        config.attributedTitle = attributed
        config.baseForegroundColor = isLit ? Theme.Color.accent : nil
        enhance.configuration = config
        enhance.isEnabled = recalling || (enabled && (!busy || stops))
        enhance.accessibilityLabel = title
        let hint = helper.map(ImageGenWords.enhanceHint) ?? ImageGenWords.enhanceLookingHint
        enhance.accessibilityHint =
            recalling ? ImageGenAction.recall.hint : (isWanted ? ImageGenBrief.thinBody : hint)
        chooser.isHidden = recalling
        chooser.menu = StudioHelperMenu.make()
        chooser.isEnabled = !busy
    }

    var size: CGSize {
        systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }
}

/// The studio's foot when the system draws its bar down a side edge, as an iPhone Duo does: the
/// machine the picture is made on and the verbs a finished one can be made to do, under the thumb.
/// The bar under the stage steps aside for it, so the stage keeps their room and one action lives
/// in one place. Nothing here opens a menu — a menu opened from the foot closes itself on iOS
/// 27.1 — so the machine's own sheet is the only door, and the settings stay in the dock where
/// their values are read.
@MainActor
final class StudioSideBar {
    private(set) var isVertical = false
    /// Whether the screen has no machine to act on yet, so the bar offers nothing.
    var isHeldBack = false

    private let rooms: [UIBarButtonItem]
    private var verbs: [UIBarButtonItem] = []

    init(rooms: [UIBarButtonItem]) {
        self.rooms = rooms
    }

    /// Takes in the traits the screen now has.
    func read(_ traits: UITraitCollection) { isVertical = VerticalBar.isPresent(in: traits) }

    /// The verbs the foot holds now: what the thing on the stage can be made to do, or nothing
    /// while there is nothing on it.
    func apply(verbs offered: [StudioVerb]) {
        verbs = offered.map { verb in
            let run = verb.run
            let item = UIBarButtonItem(
                title: verb.title,
                image: UIImage(systemName: verb.symbol),
                primaryAction: UIAction { _ in run() })
            item.isEnabled = verb.enabled
            item.accessibilityHint = verb.hint
            item.accessibilityValue = verb.value
            return item
        }
    }

    func toolbarItems() -> [UIBarButtonItem] {
        guard isVertical, !isHeldBack else { return [] }
        return rooms + verbs
    }
}

/// One thing a finished picture or clip can be made to do: what it is called, what it promises
/// before it is pressed, and what pressing it runs. Both studios describe their verbs in this one
/// shape and one bar draws them.
struct StudioVerb {
    let title: String
    let hint: String?
    let symbol: String
    var value: String?
    var enabled = true
    /// The one to press first, in the app's own colour.
    var leads = false
    let run: @MainActor () -> Void
}

/// What the thing on the stage can be asked, in one capsule of glass floating over it: icon over word, the
/// same width each, and the rest behind a menu. One or two stand side by side with their words beside them, in
/// a capsule no wider than they are. With nothing to ask there is no capsule, and the stage has its room.
///
/// The buttons stay the same ones for as long as they are called the same, whatever they are about by now, so
/// one that is being pressed is never taken from under a finger by a state that just came in.
final class StudioVerbsBar: UIView {
    static let height: CGFloat = 58

    private static let capsule: CGFloat = 50
    private static let few = 2

    private let glass = Theme.Glass.view(interactive: true)
    private let row = UIStackView()
    private let note = UILabel()
    private var more: UIButton?
    private var told: (verbs: [StudioVerb], more: [UIMenuElement], waiting: String?) = ([], [], nil)
    private var worn: [String]?
    /// Nothing is offered here, and nothing said.
    private(set) var isEmpty = true {
        didSet { if isEmpty != oldValue { onStanding?() } }
    }
    /// The bar has something in it now, or nothing any more.
    var onStanding: (() -> Void)?
    private lazy var filled = glass.widthAnchor.constraint(equalTo: widthAnchor)

    override init(frame: CGRect) {
        super.init(frame: frame)
        if #available(iOS 26.0, *) {
            glass.cornerConfiguration = .capsule()
        } else {
            glass.layer.cornerRadius = Self.capsule / 2
            glass.clipsToBounds = true
        }
        row.axis = .horizontal
        row.alignment = .fill
        note.numberOfLines = 2
        note.textAlignment = .center
        note.isHidden = true
        for view in [glass, note] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        row.translatesAutoresizingMaskIntoConstraints = false
        glass.contentView.addSubview(row)
        filled.priority = UILayoutPriority(740)
        let middle = glass.centerYAnchor.constraint(equalTo: centerYAnchor)
        middle.priority = UILayoutPriority(749)
        NSLayoutConstraint.activate([
            middle,
            glass.centerXAnchor.constraint(equalTo: centerXAnchor),
            glass.heightAnchor.constraint(equalToConstant: Self.capsule),
            glass.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor),
            row.topAnchor.constraint(equalTo: glass.contentView.topAnchor),
            row.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -6),
            note.centerYAnchor.constraint(equalTo: centerYAnchor),
            note.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            note.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),
        ])
        glass.isHidden = true
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (bar: Self, _) in
            bar.worn = nil
            bar.apply(verbs: bar.told.verbs, more: bar.told.more, waiting: bar.told.waiting)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// `verbs` are the bar's, `more` the ones behind the menu, and `waiting` a sentence that stands in
    /// their place.
    func apply(verbs: [StudioVerb], more elements: [UIMenuElement], waiting: String? = nil) {
        told = (verbs, elements, waiting)
        let next = verbs.map { "\($0.title)|\($0.symbol)|\($0.enabled)|\($0.leads)" } + (elements.isEmpty ? [] : ["…"])
        if next != worn { build(wearing: next) }
        for (button, verb) in zip(row.arrangedSubviews, verbs) {
            button.accessibilityHint = verb.hint
            button.accessibilityValue = verb.value
        }
        more?.menu = UIMenu(children: elements)
        note.isHidden = waiting == nil
        note.attributedText = NSAttributedString(
            string: waiting ?? "",
            attributes: Theme.Ramp.attributes(
                .panelFootnote, color: Theme.Color.secondaryLabel, alignment: .center))
        isEmpty = verbs.isEmpty && elements.isEmpty && waiting == nil
    }

    private func build(wearing next: [String]) {
        let wasEmpty = worn?.isEmpty ?? true
        worn = next
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let isInline = next.count <= Self.few
        row.distribution = isInline ? .fillProportionally : .fillEqually
        filled.isActive = !isInline
        let iconOnly = traitCollection.preferredContentSizeCategory.isAccessibilityCategory && !isInline
        for index in told.verbs.indices {
            row.addArrangedSubview(button(at: index, isInline: isInline, iconOnly: iconOnly))
        }
        more = told.more.isEmpty ? nil : moreButton(isInline: isInline, iconOnly: iconOnly)
        more.map(row.addArrangedSubview)
        glass.isHidden = next.isEmpty
        guard window != nil, !next.isEmpty else { return }
        if wasEmpty { UIView.performWithoutAnimation { layoutIfNeeded() } }
        glass.layer.opacity = wasEmpty ? 0 : 0.4
        glass.layer.glide("opacity", to: Float(1), in: 0.2)
    }

    private func configuration(
        symbol: String, title: String, isInline: Bool, iconOnly: Bool
    ) -> UIButton.Configuration {
        var config = UIButton.Configuration.plain()
        config.imagePlacement = isInline ? .leading : .top
        config.imagePadding = isInline ? 7 : 2
        config.contentInsets = NSDirectionalEdgeInsets(
            top: 2, leading: isInline ? 14 : 0, bottom: 2, trailing: isInline ? 14 : 0)
        config.titleLineBreakMode = .byTruncatingTail
        config.image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: isInline ? 15 : 17, weight: .medium))
        if !iconOnly {
            var text = AttributedString(title)
            text.font = isInline
                ? UIFontMetrics(forTextStyle: .subheadline).scaledFont(
                    for: .systemFont(ofSize: 15, weight: .medium), maximumPointSize: 21)
                : Theme.Font.capped(.caption2, maximum: 12)
            config.attributedTitle = text
        }
        config.titleAlignment = .center
        config.baseForegroundColor = Theme.Color.label
        return config
    }

    private func button(at index: Int, isInline: Bool, iconOnly: Bool) -> UIButton {
        let verb = told.verbs[index]
        let button = UIButton(
            configuration: configuration(
                symbol: verb.symbol, title: verb.title, isInline: isInline, iconOnly: iconOnly))
        if verb.leads { button.configuration?.baseForegroundColor = Theme.Color.accent }
        fitTitle(of: button)
        button.addAction(
            UIAction { [weak self] _ in
                guard let self, self.told.verbs.indices.contains(index) else { return }
                self.told.verbs[index].run()
            }, for: .touchUpInside)
        button.accessibilityLabel = verb.title
        button.isEnabled = verb.enabled
        return button
    }

    private func fitTitle(of button: UIButton) {
        button.titleLabel?.numberOfLines = 1
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.75
        button.sinks(button)
        button.hoverStyle = UIHoverStyle(effect: .highlight, shape: .capsule)
    }

    private func moreButton(isInline: Bool, iconOnly: Bool) -> UIButton {
        let button = UIButton(
            configuration: configuration(
                symbol: "ellipsis", title: ImageGenWords.moreTitle, isInline: isInline, iconOnly: iconOnly))
        fitTitle(of: button)
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = ImageGenWords.moreTitle
        return button
    }
}
