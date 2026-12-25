import TailscodeCore
import UIKit

/// The two parts of a tablet's account header: the turn in short, and what the agent told with
/// how much of it is showing. It is there only while a telling is.
@MainActor
final class BrainGistSwitch: UIView {
    struct Content: Equatable {
        var short = ""
        var told = ""
        var showsShort = true
        /// A model wrote the words in short, so that part wears the ink of a model's words.
        var isModelWritten = true
        var hint = ""
    }

    var onChoose: ((Bool) -> Void)?
    private var content = Content()
    private var shortWidth: CGFloat = 0
    private(set) var fittedSize = CGSize.zero

    static let height: CGFloat = 28

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .button
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        addInteraction(UIPointerInteraction())
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitPreferredContentSizeCategory.self,
            BrainTypeScale.self,
        ]) { (view: BrainGistSwitch, _) in
            view.measure()
            view.superview?.setNeedsLayout()
            view.setNeedsDisplay()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Takes the words; true when the room they need changed.
    @discardableResult
    func show(_ next: Content) -> Bool {
        guard next != content else { return false }
        content = next
        let before = fittedSize
        measure()
        setNeedsDisplay()
        accessibilityLabel = next.showsShort ? next.short : next.told
        accessibilityHint = next.hint
        return before != fittedSize
    }

    private func measure() {
        shortWidth = BrainGistInk.width(content.short, .control, traits: traitCollection) + 24
        let told = BrainGistInk.width(content.told, .control, traits: traitCollection) + 24
        fittedSize = CGSize(width: shortWidth + told, height: Self.height)
    }

    override func draw(_ rect: CGRect) {
        let radius = bounds.height / 2
        let outline = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: radius)
        BrainCanvas.rule.setStroke()
        outline.lineWidth = 1
        outline.stroke()
        let chosen = content.showsShort
            ? CGRect(x: 1, y: 1, width: shortWidth - 1, height: bounds.height - 2)
            : CGRect(x: shortWidth, y: 1, width: bounds.width - shortWidth - 1, height: bounds.height - 2)
        let shortInk = content.isModelWritten ? Theme.Color.special : Theme.Color.label
        (content.showsShort ? shortInk : Theme.Color.accent).withAlphaComponent(0.16).setFill()
        UIBezierPath(roundedRect: chosen, cornerRadius: radius - 1).fill()
        BrainGistInk.line(
            content.short, .control, content.showsShort ? shortInk : Theme.Color.secondaryLabel,
            traits: traitCollection, x: 12, midY: bounds.midY)
        BrainGistInk.line(
            content.told, .control, content.showsShort ? Theme.Color.secondaryLabel : Theme.Color.accent,
            traits: traitCollection, x: shortWidth + 12, midY: bounds.midY)
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let short = gesture.location(in: self).x < shortWidth
        guard short != content.showsShort else { return }
        Theme.Haptics.selection()
        onChoose?(short)
    }

    override func accessibilityActivate() -> Bool {
        onChoose?(!content.showsShort)
        return true
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        TouchSlop.area(of: bounds).contains(point)
    }
}

/// The turn in short in a tablet's open Ironwit, standing where the story would be: the title and
/// the sentence, the step in flight on one line, the rail, and a row a stage with what the turn
/// counts there. While a stage is open it is the way back instead: the rail with that stage lit,
/// and the stage's words over its part of the story. Every word and number is `NeuralGistPane`'s;
/// this draws them and says which row was pressed.
@MainActor
final class BrainDeskGistView: UIView {
    struct Content: Equatable {
        var pane: NeuralGistPane
        /// The stage that is open, by its place; nil while the telling stands in the story's place.
        var open: Int?
        /// The stage the keys are on.
        var cursor: Int?
        /// What the turn's own counts say, shown while the first telling is written.
        var fallback = ""
        var liveTitle: String?
        var liveArgument = ""
        var liveSince: String?
        var liveSilent = false
        var result = ""
    }

    var onOpen: ((Int) -> Void)?
    var onBack: (() -> Void)?

    private var content: Content?
    private let invite = BrainGistInviteView(isWide: true)
    private let stackedInvite = BrainGistInviteView()
    private let pulse = UIView()
    private var sentence = NSAttributedString()
    private var sentenceRect = CGRect.zero
    private var headingMid: CGFloat = 0
    private var liveMid: CGFloat?
    private var railRect = CGRect.zero
    private var rowRects: [CGRect] = []
    private var backRect = CGRect.zero
    private var resultTop: CGFloat?
    private var pressed: Int?
    private var hovered: Int?
    private var elements: [UIAccessibilityElement] = []

    static let rowHeight: CGFloat = 36
    static let inset: CGFloat = 16
    private static let inviteWideMin: CGFloat = 460

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = false
        pulse.layer.cornerRadius = 4
        pulse.isUserInteractionEnabled = false
        for view in [pulse, invite, stackedInvite] {
            view.isHidden = true
            addSubview(view)
        }
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover(_:))))
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitPreferredContentSizeCategory.self,
            BrainTypeScale.self,
        ]) { (view: BrainDeskGistView, _) in
            view.superview?.setNeedsLayout()
            view.setNeedsDisplay()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A telling nobody is shown keeps no picture of itself.
    override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden { layer.contents = nil } else { setNeedsDisplay() }
        }
    }

    /// Takes what there is to say now; true when it changed and the room it needs may have.
    @discardableResult
    func show(_ next: Content) -> Bool {
        guard next != content else { return false }
        content = next
        setNeedsDisplay()
        return true
    }

    /// Whether a line for the step in flight is under the sentence.
    var showsLive: Bool { content?.liveTitle != nil }

    /// Lays the telling out for a width and answers with its height.
    func fit(width: CGFloat) -> CGFloat {
        guard let content else { return 0 }
        let pane = content.pane
        let inner = max(width - 2 * Self.inset, 80)
        rowRects = []
        backRect = .zero
        liveMid = nil
        resultTop = nil
        if let open = content.open, pane.rows.indices.contains(open) {
            pulse.isHidden = true
            invite.isHidden = true
            stackedInvite.isHidden = true
            railRect = CGRect(x: Self.inset, y: 6, width: inner, height: 22)
            backRect = CGRect(
                x: 0, y: railRect.maxY - 2, width: Self.inset + backWidth + 10, height: 32)
            rebuildElements(width: width, height: backRect.maxY + 2)
            return backRect.maxY + 2
        }
        var y: CGFloat = 12
        headingMid = y + 9
        y += 18 + 6
        sentence = NSAttributedString(
            string: pane.isWriting ? content.fallback : pane.now,
            attributes: BrainType.attributes(
                traitCollection, .lead, color: pane.isWriting ? Theme.Color.secondaryLabel : Theme.Color.label))
        let height = sentenceHeight(width: inner)
        sentenceRect = CGRect(x: Self.inset, y: y, width: inner, height: height)
        y += height
        layoutLive(y: &y)
        layoutInvite(y: &y, inner: inner)
        y += 10
        railRect = CGRect(x: Self.inset, y: y, width: inner, height: 22)
        y += 22 + 2
        for _ in 0..<(pane.isWriting ? 3 : pane.rows.count) {
            rowRects.append(CGRect(x: 0, y: y, width: width, height: Self.rowHeight))
            y += Self.rowHeight
        }
        if !content.result.isEmpty {
            resultTop = y + 8
            y += 8 + 32
        }
        y += 6
        rebuildElements(width: width, height: y)
        return y
    }

    /// The height of everything but the stages' rows, for the fold that makes them fit.
    func heightAroundRows(width: CGFloat) -> CGFloat {
        fit(width: width) - CGFloat(rowRects.count) * Self.rowHeight
    }

    private func sentenceHeight(width: CGFloat) -> CGFloat {
        guard sentence.length > 0 else { return 0 }
        let whole = ceil(
            sentence.boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
            ).height)
        return min(whole, ceil(BrainType.font(traitCollection, .lead).lineHeight * 3.3))
    }

    private func layoutLive(y: inout CGFloat) {
        guard let content, content.liveTitle != nil else {
            pulse.isHidden = true
            pulse.layer.removeAnimation(forKey: "swell")
            return
        }
        y += 8
        liveMid = y + 11
        y += 22
        pulse.isHidden = false
        pulse.frame = CGRect(x: Self.inset, y: (liveMid ?? 0) - 4, width: 8, height: 8)
        pulse.backgroundColor = content.liveSilent ? Theme.Color.warning : Theme.Color.accent
        if content.liveSilent || UIAccessibility.isReduceMotionEnabled {
            pulse.layer.removeAnimation(forKey: "swell")
        } else if pulse.layer.animation(forKey: "swell") == nil, let animation = BrainSwell.level(for: .breath) {
            pulse.layer.setRepeatingMotion(animation, forKey: "swell", meaning: .working)
        }
    }

    private func layoutInvite(y: inout CGFloat, inner: CGFloat) {
        let offers = NeuralGistInvite.shows(for: content?.pane)
        let isWide = inner >= Self.inviteWideMin
        invite.isHidden = !offers || !isWide
        stackedInvite.isHidden = !offers || isWide
        guard offers else { return }
        let view = isWide ? invite : stackedInvite
        view.frame = CGRect(x: Self.inset, y: y + 12, width: inner, height: view.fittedHeight)
        y = view.frame.maxY
    }

    private static var backWords: String { "\u{2039} \(NeuralGistWords.backToShort)" }

    private var backWidth: CGFloat { BrainGistInk.width(Self.backWords, .control, traits: traitCollection) }

    private func rebuildElements(width: CGFloat, height: CGFloat) {
        guard let content else { return }
        let pane = content.pane
        func element(_ label: String, _ frame: CGRect, button: Bool, hint: String? = nil) -> UIAccessibilityElement {
            let made = UIAccessibilityElement(accessibilityContainer: self)
            made.accessibilityLabel = label
            made.accessibilityHint = hint
            made.accessibilityFrameInContainerSpace = frame
            made.accessibilityTraits = button ? .button : .staticText
            return made
        }
        if let open = content.open, pane.rows.indices.contains(open) {
            let row = pane.rows[open]
            elements = [
                element(NeuralGistWords.backToShort, backRect, button: true),
                element(
                    "\(row.says). \(row.facts(of: pane.rows.count))",
                    CGRect(x: backRect.maxX, y: backRect.minY, width: max(width - backRect.maxX, 1), height: backRect.height),
                    button: false),
            ]
            return
        }
        let head = [NeuralGistWords.title, pane.title, pane.now, pane.provenance, content.liveTitle ?? "", content.result]
        elements = [
            element(
                head.filter { !$0.isEmpty }.joined(separator: ". "),
                CGRect(x: 0, y: 0, width: width, height: railRect.minY), button: false)
        ]
        guard !pane.isWriting else { return }
        elements += zip(pane.rows, rowRects).map {
            element("\($0.says). \($0.facts(of: pane.rows.count))", $1, button: true, hint: NeuralGistWords.openStageHint)
        }
    }

    override var accessibilityElements: [Any]? {
        get {
            let offers = [invite, stackedInvite].filter { !$0.isHidden }
            return elements as [Any] + offers
        }
        set {}
    }

    @discardableResult
    private func line(
        _ text: String, _ role: TypeRole, _ color: UIColor, x: CGFloat, midY: CGFloat,
        maxWidth: CGFloat = .greatestFiniteMagnitude, rightAligned: Bool = false
    ) -> CGFloat {
        BrainGistInk.line(
            text, role, color, traits: traitCollection, x: x, midY: midY, maxWidth: maxWidth, rightAligned: rightAligned)
    }

    override func draw(_ rect: CGRect) {
        guard let content else { return }
        let pane = content.pane
        if let open = content.open, pane.rows.indices.contains(open) {
            drawOpen(pane.rows[open], of: pane)
            return
        }
        let right = bounds.width - Self.inset
        let byline = line(
            pane.byline, .rowStamp, Theme.Color.secondaryLabel, x: right, midY: headingMid,
            maxWidth: bounds.width * 0.45, rightAligned: true)
        line(
            pane.heading.uppercased(), .sectionLabel,
            pane.isWriting || !pane.isModelWritten ? Theme.Color.secondaryLabel : Theme.Color.special,
            x: Self.inset, midY: headingMid, maxWidth: max(right - byline - Self.inset - 12, 40))
        sentence.draw(
            with: sentenceRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        drawLive(content, right: right)
        BrainGistInk.rail(pane, in: railRect)
        if pane.isWriting {
            BrainGistInk.placeholders(in: rowRects, inset: Self.inset, width: bounds.width)
            return
        }
        for (index, row) in pane.rows.enumerated() where rowRects.indices.contains(index) {
            drawRow(row, in: rowRects[index], isLit: pressed == index || content.cursor == index, isHovered: hovered == index)
        }
        if let resultTop {
            Theme.Color.separator.setFill()
            UIBezierPath(rect: CGRect(x: Self.inset, y: resultTop, width: right - Self.inset, height: 1)).fill()
            line(
                content.result, .rowDetail, Theme.Color.secondaryLabel, x: Self.inset, midY: resultTop + 18,
                maxWidth: right - Self.inset)
        }
    }

    private func drawLive(_ content: Content, right edge: CGFloat) {
        guard let liveMid, let title = content.liveTitle else { return }
        let tone = content.liveSilent ? Theme.Color.warning : Theme.Color.accent
        var x = Self.inset + 14
        x += line(NeuralReading.nowLabel, .sectionLabel, tone, x: x, midY: liveMid) + 10
        var right = edge
        if let since = content.liveSince {
            right -= line(
                since, .rowStamp, content.liveSilent ? Theme.Color.warning : Theme.Color.secondaryLabel, x: right,
                midY: liveMid, maxWidth: bounds.width * 0.4, rightAligned: true) + 12
        }
        x += line(title, .rowTitleStrong, Theme.Color.label, x: x, midY: liveMid, maxWidth: max(right - x, 20)) + 8
        guard right - x > 40 else { return }
        line(content.liveArgument, .rowDetail, Theme.Color.secondaryLabel, x: x, midY: liveMid, maxWidth: right - x)
    }

    private func drawOpen(_ row: NeuralGistPane.Row, of pane: NeuralGistPane) {
        BrainGistInk.rail(pane, in: railRect, open: row.index)
        let mid = backRect.midY
        let right = bounds.width - Self.inset
        let x = Self.inset
            + line(
                Self.backWords, .control, pane.isModelWritten ? Theme.Color.special : Theme.Color.accent,
                x: Self.inset, midY: mid) + 14
        let says = pane.isModelWritten ? "\(NeuralGistWords.mark) \(row.says)" : row.says
        let saysWidth = BrainGistInk.width(says, .rowTitleStrong, traits: traitCollection)
        let facts = [row.facts(of: pane.rows.count), row.rangeWords].first {
            BrainGistInk.width($0, .rowStamp, traits: traitCollection) + saysWidth + 12 <= right - x
        }
        let used = facts.map {
            line($0, .rowStamp, Theme.Color.secondaryLabel, x: right, midY: mid, rightAligned: true) + 12
        }
        line(says, .rowTitleStrong, Theme.Color.label, x: x, midY: mid, maxWidth: max(right - (used ?? 0) - x, 20))
    }

    /// A stage: its mark, its words, and at the right end the counts a pane this wide has room for
    /// once the words have theirs, the steps first.
    private func drawRow(_ row: NeuralGistPane.Row, in rect: CGRect, isLit: Bool, isHovered: Bool) {
        if isLit || isHovered {
            Theme.Color.accent.withAlphaComponent(isLit ? 0.12 : 0.07).setFill()
            UIBezierPath(roundedRect: rect.insetBy(dx: 6, dy: 1), cornerRadius: 8).fill()
        }
        let mid = rect.midY
        BrainGistInk.mark(row.mark, x: Self.inset, midY: mid)
        let left = Self.inset + 28
        let role: TypeRole = row.mark == .now ? .rowTitleStrong : .rowTitle
        let says = BrainGistInk.width(row.says, role, traits: traitCollection)
        var right = bounds.width - Self.inset
        func fact(_ words: String?, _ color: UIColor, atLeast: CGFloat = 0, always: Bool = false, role: TypeRole = .rowStamp) {
            guard let words else { return }
            let width = max(BrainGistInk.width(words, role, traits: traitCollection), atLeast)
            guard always || right - width - 12 - left >= says else { return }
            line(words, role, color, x: right, midY: mid, rightAligned: true)
            right -= width + 12
        }
        fact(row.stepsWords, Theme.Color.secondaryLabel, atLeast: 52, always: true)
        if row.mark == .now { fact(NeuralReading.nowLabel, Theme.Color.accent, always: true, role: .sectionLabel) }
        fact(row.failedWords, Theme.Color.danger)
        fact(row.costWords, Theme.Color.label, atLeast: 46)
        fact(row.tally, Theme.Color.secondaryLabel)
        fact(row.detourWords, Theme.Color.secondaryLabel)
        line(row.says, role, Theme.Color.label, x: left, midY: mid, maxWidth: max(right - left, 40))
    }

    private func row(at point: CGPoint) -> Int? {
        guard let content, content.open == nil, !content.pane.isWriting else { return nil }
        return rowRects.firstIndex { $0.contains(point) }
    }

    @objc private func hover(_ gesture: UIHoverGestureRecognizer) {
        let next: Int?
        switch gesture.state {
        case .began, .changed: next = row(at: gesture.location(in: self))
        default: next = nil
        }
        guard next != hovered else { return }
        hovered = next
        setNeedsDisplay()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        press(row(at: point))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self), let pressed, row(at: point) != pressed else { return }
        press(nil)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { press(nil) }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        let held = pressed
        press(nil)
        if content?.open != nil {
            guard backRect.insetBy(dx: 0, dy: -6).contains(point) else { return }
            Theme.Haptics.selection()
            onBack?()
        } else if let held, row(at: point) == held {
            Theme.Haptics.selection()
            onOpen?(held)
        }
    }

    private func press(_ index: Int?) {
        guard index != pressed else { return }
        pressed = index
        setNeedsDisplay()
    }

    /// The words it draws, for a check that reads what is on screen.
    var spokenWords: String { elements.compactMap(\.accessibilityLabel).joined(separator: "\n") }
}
