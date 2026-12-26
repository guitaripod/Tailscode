import TailscodeCore
import UIKit

/// The words of a brief, the same box on both screens: where they are written, the hint while there
/// are none, the mark in its top corner that empties it, and at its foot the helper that writes them
/// out.
///
/// It is as tall as its words, from two lines to as many as the screen can spare, because a brief worth
/// two sentences must not be typed into a slot that shows one line of it. While they fit they flow
/// around the two controls. Once there are more than fit the box scrolls, and then nothing may slide
/// under a control: the words keep clear of the mark's column, and the foot is a row of its own.
final class StudioPromptBox: UIView {
    let words = StudioPromptView()
    let enhance = StudioEnhanceControl()
    var onClear: (() -> Void)?
    /// The box became taller or shorter.
    var onHeight: (() -> Void)?

    /// What the box says while it is empty.
    var hint = "" {
        didSet { if hint != oldValue { showHint() } }
    }

    /// The most lines it grows to before it scrolls.
    var lines = 6 {
        didSet { if lines != oldValue { fit() } }
    }

    /// The box is given its height, and its words make the most of it instead of setting it.
    var fillsItsRoom = false {
        didSet {
            guard fillsItsRoom != oldValue else { return }
            tall.isActive = !fillsItsRoom
            placeholder.numberOfLines = fillsItsRoom ? 2 : 1
            filled = 0
            overflowed = nil
            fit()
        }
    }

    /// One line in a box two lines tall, because the control at the foot stands on the second. The mark is
    /// away while there are no words, so the line has the whole width.
    private let placeholder = UILabel()
    private let clear = UIButton(type: .system)
    private var isFitting = false
    /// What the words were when they were last found too many for the box, so that a key adding to them
    /// costs no layout of its own.
    private var overflowed: (width: CGFloat, lines: Int, length: Int)?
    private var filled: CGFloat = 0
    /// Whether there are more words than the box shows, and how tall it was when they were last placed.
    private var scrolls = false
    private var stood: CGFloat = 0
    private let fade = ComposerEdgeFade()
    private lazy var tall = heightAnchor.constraint(equalToConstant: Self.room(forLines: 2))
    private lazy var floor = words.bottomAnchor.constraint(equalTo: bottomAnchor)

    private static let inset: CGFloat = 12
    private static let markColumn: CGFloat = 38
    private static let margin: CGFloat = 5

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = Theme.Color.label.withAlphaComponent(0.06)
        layer.cornerRadius = StudioDock.innerRadius
        layer.cornerCurve = .continuous
        clipsToBounds = true
        words.backgroundColor = .clear
        words.textColor = Theme.Color.label
        words.onWidth = { [weak self] in self?.fit() }
        placeholder.adjustsFontSizeToFitWidth = true
        placeholder.minimumScaleFactor = 0.8
        placeholder.isAccessibilityElement = false
        configureClear()
        for view in [words, placeholder, clear, enhance] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            tall, floor,
            words.topAnchor.constraint(equalTo: topAnchor),
            words.leadingAnchor.constraint(equalTo: leadingAnchor),
            words.trailingAnchor.constraint(equalTo: trailingAnchor),
            placeholder.topAnchor.constraint(equalTo: topAnchor, constant: Self.inset),
            placeholder.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            placeholder.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -13),
            clear.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            clear.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            clear.widthAnchor.constraint(equalToConstant: 40),
            clear.heightAnchor.constraint(equalToConstant: 40),
            enhance.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.margin),
            enhance.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.margin),
        ])
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        addGestureRecognizer(tap)
        restyle()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A long brief is minutes of typing or a whole rewrite, and emptying it by selecting and deleting
    /// is a fight with a loupe. The mark is there only while there is something to clear, and the helper only
    /// while there is something to write out.
    private func configureClear() {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(
            systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular))
        config.baseForegroundColor = Theme.Color.tertiaryLabel
        clear.configuration = config
        clear.accessibilityLabel = String(localized: "Clear")
        for control in [clear, enhance] {
            control.alpha = 0
            control.isUserInteractionEnabled = false
        }
        clear.addAction(UIAction { [weak self] _ in self?.onClear?() }, for: .touchUpInside)
    }

    var text: String {
        get { words.text ?? "" }
        set {
            words.text = newValue
            overflowed = nil
            wrote()
        }
    }

    /// Takes in words that came from anywhere: a key, the helper, a picture they were read back from.
    func wrote() {
        showHint()
        let isWritten = !text.isEmpty
        clear.isUserInteractionEnabled = isWritten
        enhance.isUserInteractionEnabled = isWritten
        if clear.alpha != (isWritten ? 1 : 0) {
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.15) {
                for control in [self.clear, self.enhance] { control.alpha = isWritten ? 1 : 0 }
            }
        }
        fit()
    }

    /// Takes in the size somebody reads at.
    func restyle() {
        words.font = Theme.Ramp.font(.composer)
        overflowed = nil
        showHint()
        fit()
    }

    private func showHint() {
        placeholder.isHidden = !text.isEmpty
        placeholder.attributedText = NSAttributedString(
            string: hint, attributes: Theme.Ramp.attributes(.composer, color: Theme.Color.tertiaryLabel))
    }

    /// Keeps the end of what is being written in view.
    func showEnd() {
        words.scrollRangeToVisible(NSRange(location: (text as NSString).length, length: 0))
    }

    @objc private func tapped() { words.becomeFirstResponder() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if fillsItsRoom, abs(bounds.height - filled) > 0.5 {
            filled = bounds.height
            fit()
        }
        guard abs(bounds.height - stood) > 0.5 else { return }
        stood = bounds.height
        keepCaretInView()
        shade()
    }

    /// Fades the words out at an edge there are more of them behind. Called whenever they scroll.
    func shade() { fade.refresh(on: words, overflows: scrolls, foot: 5) }

    /// A box that changed height under a caret puts the line being written back in sight: the page was placed
    /// for the height there was.
    private func keepCaretInView() {
        guard scrolls, words.isFirstResponder else { return }
        words.layoutIfNeeded()
        words.scrollRangeToVisible(words.selectedRange)
    }
}

/// How tall the box is, and where its words may run.
extension StudioPromptBox {
    private static var line: CGFloat { Theme.Ramp.font(.composer).lineHeight }
    /// The row of its own the helper's control has once the words scroll.
    private static let foot = StudioEnhanceControl.height + 2 * margin

    private static func room(forLines lines: Int) -> CGFloat { ceil(line * CGFloat(lines)) + 2 * inset }

    /// How tall the box is, or is about to be.
    var height: CGFloat { tall.constant }

    /// The least it takes with more words in it than it shows.
    static var leastHeight: CGFloat { inset + ceil(line * 2) + foot }

    /// How many whole lines a box may grow to in this much height, never fewer than two and never so
    /// many that it stops being a part of the screen and becomes the screen.
    static func lines(in room: CGFloat, isWide: Bool) -> Int {
        min(max(Int((room - inset - foot) / line), 2), isWide ? 8 : 6)
    }

    private func fit() {
        guard bounds.width > 0, !isFitting else { return }
        isFitting = true
        defer { isFitting = false }
        if fillsItsRoom { return fill() }
        let length = words.textStorage.length
        if stillOverflows(at: length) { return }
        let next = flowed() ?? stacked()
        overflowed = scrolls ? (bounds.width, lines, length) : nil
        guard abs(next - tall.constant) > 0.5 else { return }
        tall.constant = next
        onHeight?()
    }

    /// Whether a key or two have only been added to words already too many for this box, which cannot
    /// make them fit.
    private func stillOverflows(at length: Int) -> Bool {
        guard let last = overflowed, last.width == bounds.width, last.lines == lines,
            (1...2).contains(length - last.length)
        else { return false }
        overflowed?.length = length
        return true
    }

    /// The fewest whole lines that hold every word with both controls standing among them, or nil when
    /// there are more words than the box may grow for. Each height is tried in turn rather than worked
    /// towards: the control at the foot moves with it, and the two would chase each other.
    private func flowed() -> CGFloat? {
        let unobstructed = heightUnobstructed()
        for count in 2...max(lines, 2) {
            let height = Self.room(forLines: count)
            if unobstructed <= height + 0.5, holds(height) { return height }
        }
        return nil
    }

    /// The height of the words with nothing in their way. The controls only ever make them taller, so no
    /// shorter box is worth laying out: a paragraph the helper wrote is two layouts rather than one for
    /// every line the box may grow to.
    private func heightUnobstructed() -> CGFloat {
        spread()
        words.textContainer.exclusionPaths = []
        return measured()
    }

    private func spread() {
        scrolls = false
        words.textContainerInset = UIEdgeInsets(top: Self.inset, left: 8, bottom: Self.inset, right: 8)
        floor.constant = 0
    }

    /// Whether every word fits a box this tall with both controls standing among them, which is how the
    /// words are left laid out.
    private func holds(_ height: CGFloat) -> Bool {
        spread()
        flow(around: height)
        return measured() <= height + 0.5
    }

    /// The height of a box that scrolls.
    private func stacked() -> CGFloat {
        let shown = ceil(Self.line * CGFloat(max(lines, 2)))
        stack(over: Self.foot)
        return Self.inset + shown + Self.foot
    }

    /// A box of a given height, with only whole lines in view once its words scroll.
    private func fill() {
        guard bounds.height > 0, !holds(bounds.height) else { return }
        let room = bounds.height - Self.inset - Self.foot
        let shown = ceil(Self.line * max(1, (room / Self.line).rounded(.down)))
        stack(over: max(Self.foot, bounds.height - Self.inset - shown))
    }

    /// Puts both controls out of the words' way: the mark's column beside them and a foot under them.
    private func stack(over foot: CGFloat) {
        scrolls = true
        words.textContainer.exclusionPaths = []
        words.textContainerInset = UIEdgeInsets(
            top: Self.inset, left: 8, bottom: 0, right: Self.markColumn)
        floor.constant = -foot
    }

    private func measured() -> CGFloat {
        words.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height
    }

    /// Keeps the words out of the mark's corner and of the rectangle the helper's control covers in a
    /// box this tall.
    private func flow(around height: CGFloat) {
        let inset = words.textContainerInset
        let width = bounds.width
        let line = ceil((words.font ?? Theme.Ramp.font(.composer)).lineHeight)
        let control = enhance.size
        let mark = CGRect(x: width - Self.markColumn - inset.left, y: 0, width: 80, height: line - 1)
        let helper = CGRect(
            x: width - Self.margin - control.width - 4 - inset.left,
            y: height - Self.margin - control.height - 1 - inset.top,
            width: control.width + 40, height: control.height + 200)
        words.textContainer.exclusionPaths = [UIBezierPath(rect: mark), UIBezierPath(rect: helper)]
    }
}

extension UIViewController {
    /// The height from under the bars down to whatever stands on the bottom edge, a keyboard included.
    var heightOverKeyboard: CGFloat {
        view.bounds.height - view.safeAreaInsets.top - keyboardCover
    }

    /// How much of the screen a keyboard covers, or nothing while there is none on it.
    var keyboardCover: CGFloat {
        let covered = max(
            view.keyboardTopGuide.overlap, view.bounds.maxY - view.keyboardLayoutGuide.layoutFrame.minY)
        return covered > view.safeAreaInsets.bottom ? covered : 0
    }
}

extension StudioPromptBox: UIGestureRecognizerDelegate {
    /// The room around the words asks for them too; the words themselves place their own caret.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touch.view === self
    }
}
