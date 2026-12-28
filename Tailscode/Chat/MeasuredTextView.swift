import TailscodeCore
import UIKit

/// A text view whose height is whatever its owner measured.
///
/// Auto Layout asks a text view for its intrinsic size by setting its container to the width in
/// question, laying every word out, and setting the container back, which throws away the layout
/// it just made. A paragraph being written is measured on every arrival, and that is the whole
/// answer laid out twice for each word. An owner that has measured the text itself, at the width the
/// view will have, hands the answer over here and the question is never asked.
final class MeasuredTextView: UITextView {
    convenience init() {
        let storage = NSTextStorage()
        let manager = ColourLayoutManager()
        storage.addLayoutManager(manager)
        let container = EndlessTextContainer(
            size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        manager.addTextContainer(container)
        self.init(frame: .zero, textContainer: container)
    }

    /// Runs `edit`, a rewrite of the storage's colours and nothing else, without the layout manager
    /// laying the words out again for it.
    func paintingColours(_ edit: () -> Void) {
        guard let manager = layoutManager as? ColourLayoutManager else {
            edit()
            return
        }
        manager.paintingColours(edit)
    }

    var measuredHeight: CGFloat? {
        didSet {
            if oldValue != measuredHeight { invalidateIntrinsicContentSize() }
        }
    }

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The one hold of the text view's own that may begin; set when a row's long press belongs to
    /// its menu rather than to its words.
    weak var keptHold: UIGestureRecognizer?
    /// Whether a hold on the words opens the row's menu. The text view's own hold starts a
    /// selection with its loupe and lifts the words for a drag, and a finger that drifts by a
    /// point while it waits hands the press to either of those instead of the menu: words in a
    /// transcript are still selected with a double tap, the way a chat app's bubbles are.
    var yieldsHoldToMenu = false {
        didSet { textDragInteraction?.isEnabled = !yieldsHoldToMenu }
    }

    /// Copies the selected words alone: UIKit's own Copy leaves the glyph a tidied reply ends on in
    /// the text as a character nothing else can draw.
    override func copy(_ sender: Any?) {
        guard selectedRange.length > 0 else { return super.copy(sender) }
        let words = CopiedWords.plain((textStorage.string as NSString).substring(with: selectedRange))
        guard !words.isEmpty else { return }
        UIPasteboard.general.string = words
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if yieldsHoldToMenu, gestureRecognizer is UILongPressGestureRecognizer,
            gestureRecognizer.view === self, gestureRecognizer !== keptHold
        {
            return false
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    override var intrinsicContentSize: CGSize {
        guard let measuredHeight else { return super.intrinsicContentSize }
        return CGSize(width: UIView.noIntrinsicMetric, height: measuredHeight)
    }

    /// The GPU's hand for these words, made the first time the Aurora renderer is asked to write them.
    private(set) var ink: AuroraInkView?

    /// Hands the words to the GPU or back to the text view, and says which one is drawing them: a
    /// device that cannot run the renderer, and text the GPU refused, stay with the text view.
    @discardableResult
    func inks(_ wanted: Bool) -> Bool {
        guard wanted else {
            ink?.disengage()
            return false
        }
        if ink == nil { ink = AuroraInkView(textView: self) }
        guard let ink else { return false }
        ink.engage()
        return ink.isEngaged
    }

    override var linkTextAttributes: [NSAttributedString.Key: Any]! {
        didSet {
            guard !NSDictionary(dictionary: oldValue ?? [:]).isEqual(to: linkTextAttributes ?? [:]) else { return }
            ink?.linksRestyled()
        }
    }
}

/// A layout manager that is told when an edit to its text is a change of colours, which move no
/// glyph. Any edit of the text storage, even one that only recolours, invalidates the layout of the
/// range and the manager lays the paragraph out again before the next draw; a wave that recolours
/// the last words of an answer every frame was therefore laying the whole paragraph out every
/// frame. An edit made inside `paintingColours` redraws the words it touched and nothing else.
///
/// The same manager is how the GPU takes the words over (`AuroraInkView`): while `drawsGlyphs` is
/// off it draws nothing when the text view asks, and while a capture is set it hands each glyph,
/// background fill and underline it would have painted to the capture instead.
final class ColourLayoutManager: NSLayoutManager {
    private var recolouring = false
    var drawsGlyphs = true
    var inkSink: AuroraCapture?
    /// Told the first character an edit of the text changed.
    var onEdit: ((Int) -> Void)?

    func paintingColours(_ edit: () -> Void) {
        recolouring = true
        defer { recolouring = false }
        edit()
    }

    override func processEditing(
        for textStorage: NSTextStorage, edited editMask: NSTextStorage.EditActions,
        range newCharRange: NSRange, changeInLength delta: Int, invalidatedRange invalidatedCharRange: NSRange
    ) {
        onEdit?(min(newCharRange.location, invalidatedCharRange.location))
        guard recolouring, editMask == .editedAttributes, delta == 0 else {
            super.processEditing(
                for: textStorage, edited: editMask, range: newCharRange, changeInLength: delta,
                invalidatedRange: invalidatedCharRange)
            return
        }
        invalidateDisplay(forCharacterRange: newCharRange)
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        guard drawsGlyphs || inkSink != nil else { return }
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        guard drawsGlyphs || inkSink != nil else { return }
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    override func showCGGlyphs(
        _ glyphs: UnsafePointer<CGGlyph>, positions: UnsafePointer<CGPoint>, count glyphCount: Int,
        font: UIFont, textMatrix: CGAffineTransform, attributes: [NSAttributedString.Key: Any] = [:],
        in context: CGContext
    ) {
        if let inkSink {
            inkSink.glyphs(
                glyphs, positions: positions, count: glyphCount, font: font, textMatrix: textMatrix,
                attributes: attributes)
            return
        }
        super.showCGGlyphs(
            glyphs, positions: positions, count: glyphCount, font: font, textMatrix: textMatrix,
            attributes: attributes, in: context)
    }

    override func fillBackgroundRectArray(
        _ rectArray: UnsafePointer<CGRect>, count rectCount: Int, forCharacterRange charRange: NSRange,
        color: UIColor
    ) {
        if let inkSink {
            inkSink.fill(rectArray, count: rectCount, characters: charRange, colour: color)
            return
        }
        super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: color)
    }

    override func drawUnderline(
        forGlyphRange glyphRange: NSRange, underlineType underlineVal: NSUnderlineStyle,
        baselineOffset: CGFloat, lineFragmentRect lineRect: CGRect, lineFragmentGlyphRange lineGlyphRange: NSRange,
        containerOrigin: CGPoint
    ) {
        if let inkSink {
            let character = characterIndexForGlyph(at: glyphRange.location)
            let attributes =
                textStorage.map { character < $0.length ? $0.attributes(at: character, effectiveRange: nil) : [:] }
                ?? [:]
            inkSink.underline(
                glyphs: glyphRange, line: lineRect, origin: containerOrigin,
                attributes: attributes)
            return
        }
        super.drawUnderline(
            forGlyphRange: glyphRange, underlineType: underlineVal, baselineOffset: baselineOffset,
            lineFragmentRect: lineRect, lineFragmentGlyphRange: lineGlyphRange, containerOrigin: containerOrigin)
    }
}

/// A container that is as tall as the words need and only as wide as it is told. A text view that
/// grows with its words resizes its container to its own frame whenever the frame changes, and a
/// container resized to the same width and a new height lays every word out again, so a paragraph
/// gaining a line was laid out from its first letter because the box around it got taller.
final class EndlessTextContainer: NSTextContainer {
    override var size: CGSize {
        get { super.size }
        set {
            let endless = CGSize(width: newValue.width, height: .greatestFiniteMagnitude)
            if endless != super.size { super.size = endless }
        }
    }
}
