import TailscodeCore
import UIKit

/// One hand writing one sentence, forever, so the choice can be made by watching rather than by
/// reading about it.
///
/// Nothing here is a mock-up of the transcript: it is the transcript's own pieces, wired to a
/// script instead of to a server. The same pacer smooths it, the same gate holds the renderer at a
/// half-open markdown token, the same markdown renderer produces the glyphs, and the same two
/// painters put them on screen. What a card shows is therefore what an answer will do, which is the
/// only reason showing it is worth anything.
@MainActor
final class StreamRendererPreview: UIView {
    private let choice: StreamRenderer
    private let textView = MeasuredTextView()
    private var live = LiveCascade()
    private var arrival = AuroraArrival()
    private var height: NSLayoutConstraint!
    private var measuredWidth: CGFloat = 0
    private var lastCycle = Double.greatestFiniteMagnitude
    private var pass = 0
    private var settledPass = -1

    init(choice: StreamRenderer) {
        self.choice = choice
        super.init(frame: .zero)
        isUserInteractionEnabled = false

        textView.isEditable = false
        textView.isScrollEnabled = false
        textView.isSelectable = false
        textView.backgroundColor = .clear
        textView.clipsToBounds = false
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.adjustsFontForContentSizeCategory = true
        textView.font = Theme.Ramp.font(.answer)
        textView.textColor = Theme.Color.label
        textView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textView)

        height = heightAnchor.constraint(equalToConstant: Theme.Ramp.font(.answer).lineHeight * 4)
        NSLayoutConstraint.activate([
            height,
            textView.topAnchor.constraint(equalTo: topAnchor),
            textView.leadingAnchor.constraint(equalTo: leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (view: StreamRendererPreview, _) in
            view.textView.font = Theme.Ramp.font(.answer)
            view.remeasure()
            view.redraw()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.width != measuredWidth else { return }
        measuredWidth = bounds.width
        remeasure()
    }

    /// As tall as the whole sentence at this width and the reader's own type size, laid out the way
    /// the text view lays it out, so the card never changes height while it is watched and never
    /// cuts off a line: the same rule the transcript keeps.
    private func remeasure() {
        guard measuredWidth > 0 else { return }
        let storage = NSTextStorage(
            attributedString: TextBubbleCell.rendered(StreamRendererDemo.text, color: Theme.Color.label))
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: measuredWidth, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let scale = max(1, traitCollection.displayScale)
        let tall = ceil(manager.usedRect(for: container).height * scale) / scale
        textView.measuredHeight = tall
        height.constant = tall
    }

    /// Puts the hand down. A preview that kept a nib resting on a finished sentence while the
    /// screen was gone would be spending a display link on a picture nobody is looking at.
    func rest() {
        textView.ink?.rest()
        live = LiveCascade()
        arrival = AuroraArrival()
        lastCycle = .greatestFiniteMagnitude
        settledPass = -1
        textView.attributedText = nil
    }

    /// The sentence whole, still, and fully lit — this hand's work for a reader who has asked not
    /// to watch it being made.
    ///
    /// Reduced motion drops the movement and nothing else, so the card may not empty itself: a
    /// preview with no words in it reads as a hand that writes nothing rather than as one whose
    /// reveal was switched off, and the choice would be made by reading the summary after all. It
    /// is the same answer the transcript gives under that setting — the cascade never takes the
    /// row, and every word is handed over at once — drawn here through the settled painter, with
    /// no wave and no alpha renderer over it.
    func settle() {
        textView.inks(false)
        live = LiveCascade()
        arrival = AuroraArrival()
        lastCycle = .greatestFiniteMagnitude
        textView.attributedText = TextBubbleCell.rendered(
            StreamRendererDemo.text, color: Theme.Color.label)
    }

    /// Draws the card again after something invalidated what is on it — a new type size, say.
    ///
    /// A hand that is writing is repainted by the next frame, so it is put down and picked up at
    /// the start of the sentence. A hand held still for a reader who asked for less movement has
    /// no frame coming, so it is handed the sentence again rather than left holding a blank card.
    private func redraw() {
        if UIAccessibility.isReduceMotionEnabled {
            settle()
        } else {
            rest()
        }
    }

    func advance(to time: CFTimeInterval, since began: CFTimeInterval) {
        let cycle = (time - began).truncatingRemainder(dividingBy: StreamRendererDemo.loop)
        if cycle < lastCycle {
            textView.ink?.rest()
            live = LiveCascade()
            arrival = AuroraArrival()
            pass += 1
        }
        lastCycle = cycle

        guard settledPass != pass else { return }
        let full = StreamRendererDemo.text
        let arrived = StreamRendererDemo.arrived(at: cycle)
        let sealed = arrived >= full.count
        let row = "preview-\(pass)"
        let safe = live.renderable(
            row: row, String(full.prefix(arrived)), sealed: sealed, markdown: true, at: time)
        let rendered = TextBubbleCell.rendered(safe, color: Theme.Color.label)
        live.focus(row, length: rendered.length, sealed: sealed, at: time)
        live.advance(to: time)
        live.lands(live.revealed, at: time)
        arrival.advance(to: time, settled: live.isSettled)
        if sealed, live.isSettled {
            finish(rendered)
            return
        }
        paint(rendered)
    }

    /// The answer handed back once the hand has caught up with the end of its turn, as the
    /// transcript hands back a finished row: the wave let go and every word in its settled colour,
    /// with no heat left on the last words and no nib resting after them. It stays so until the
    /// loop writes the sentence again.
    private func finish(_ rendered: NSAttributedString) {
        settledPass = pass
        if choice == .aurora, textView.inks(true) {
            if !textView.textStorage.isEqual(to: rendered) { textView.attributedText = rendered }
            textView.ink?.rest()
            return
        }
        textView.attributedText = rendered
    }

    private func paint(_ rendered: NSAttributedString) {
        let edge = CascadeTint.edge(ultracode: false, phase: live.phase)
        let spark = CascadeTint.spark(for: edge, traits: traitCollection)
        let tail = CascadeTail(
            revealed: live.revealed, span: StreamCascade.span, phase: live.phase,
            textRevision: live.textRevision, edge: edge, spark: spark, traits: traitCollection)
        if choice == .aurora, textView.inks(true) {
            if !textView.textStorage.isEqual(to: rendered) { textView.attributedText = rendered }
            textView.ink?.wave(
                AuroraFrame(
                    progress: live.progress, phase: live.phase, rate: live.rate, edge: edge, spark: spark,
                    arrival: arrival.level))
            return
        }
        if textView.textStorage.length == rendered.length,
            textView.textStorage.string == rendered.string
        {
            tail.repaint(textView.textStorage, base: rendered, settled: Theme.Color.label)
        } else {
            textView.attributedText = tail.paint(rendered, settled: Theme.Color.label)
        }
    }
}
