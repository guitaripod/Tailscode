import CodingAgentKit
import TailscodeCore
import UIKit

/// One model the person mentioned, as one character of the box: it draws as a chip (the house
/// ball, the name, the machine when it is not the lead's, ×n for copies) and goes out as its
/// `@handle`, so the caret can never land inside it. One of the person's chats is the same character
/// with the face of its model, a speech bubble's corner, and a ring round the face while it works.
final class PeerChipAttachment: NSTextAttachment {
    var chip: PeerChip {
        didSet { redraw() }
    }
    var isPicked = false {
        didSet {
            guard isPicked != oldValue else { return }
            redraw()
        }
    }
    /// The chat the chip stands for is at work now.
    var isWorking = false {
        didSet {
            guard isWorking != oldValue else { return }
            redraw()
        }
    }
    private var traits: UITraitCollection

    init(chip: PeerChip, traits: UITraitCollection) {
        self.chip = chip
        self.traits = traits
        super.init(data: nil, ofType: nil)
        redraw()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func adopt(_ traits: UITraitCollection) {
        self.traits = traits
        redraw()
    }

    /// Paints the chip into the attachment's picture, sitting on the line's baseline.
    private func redraw() {
        let font = Theme.Ramp.font(.answer)
        let strong = UIFont.systemFont(ofSize: font.pointSize, weight: .semibold)
        let small = UIFont.systemFont(ofSize: font.pointSize * 0.78, weight: .regular)
        let hue = Theme.Color.modelIdentity(PeerReading.chip(chip)).resolvedColor(with: traits)
        let ink = Theme.Color.label.resolvedColor(with: traits)
        let quiet = Theme.Color.secondaryLabel.resolvedColor(with: traits)
        let name = NSAttributedString(string: chip.shownName, attributes: [.font: strong, .foregroundColor: ink])
        let marks = [chip.machineMark, chip.copiesMark].compactMap { $0 }.joined(separator: " ")
        let tail = NSAttributedString(string: marks, attributes: [.font: small, .foregroundColor: quiet])
        let look = chip.chat == nil ? nil : MarkLook.maker(id: chip.model, name: chip.faceName)
        let ballSize = (font.pointSize * (look == nil ? 0.72 : 1)).rounded()
        let pad: CGFloat = 6
        let gap: CGFloat = 4
        let nameSize = name.size()
        let tailSize = marks.isEmpty ? .zero : tail.size()
        let height = (font.lineHeight + 4).rounded()
        let width = pad + ballSize + gap + nameSize.width + (marks.isEmpty ? 0 : gap + tailSize.width) + pad
        let size = CGSize(width: ceil(width), height: height)
        let picked = isPicked
        let format = UIGraphicsImageRendererFormat(for: traits)
        image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let frame = CGRect(origin: .zero, size: size).insetBy(dx: 0.75, dy: 0.75)
            let body = chip.chat == nil
                ? UIBezierPath(roundedRect: frame, cornerRadius: height / 2) : Self.speechBubble(frame)
            hue.withAlphaComponent(0.14).setFill()
            body.fill()
            (picked ? Theme.Color.accent.resolvedColor(with: traits) : hue.withAlphaComponent(0.35)).setStroke()
            body.lineWidth = picked ? 2 : 1
            body.stroke()
            let ball = CGRect(x: pad, y: (height - ballSize) / 2, width: ballSize, height: ballSize)
            if let look {
                BrandMarkImage.drawn(look, side: ballSize, in: traits).draw(in: ball)
            } else {
                hue.setFill()
                UIBezierPath(ovalIn: ball).fill()
                UIColor.white.withAlphaComponent(0.45).setFill()
                UIBezierPath(ovalIn: ball.insetBy(dx: ballSize * 0.22, dy: ballSize * 0.22).offsetBy(dx: -ballSize * 0.12, dy: -ballSize * 0.12)).fill()
            }
            if isWorking {
                let ring = UIBezierPath(ovalIn: ball.insetBy(dx: -2.5, dy: -2.5))
                ring.lineWidth = 1.5
                Theme.Color.accent.resolvedColor(with: traits).setStroke()
                ring.stroke()
            }
            var x = ball.maxX + gap
            name.draw(at: CGPoint(x: x, y: (height - nameSize.height) / 2))
            x += nameSize.width + gap
            if !marks.isEmpty { tail.draw(at: CGPoint(x: x, y: (height - tailSize.height) / 2 + 1)) }
        }
        bounds = CGRect(x: 0, y: (font.descender - 2).rounded(), width: size.width, height: size.height)
    }

    /// A pill with the lower left corner of a speech bubble, so a chat never reads as a model.
    private static func speechBubble(_ frame: CGRect) -> UIBezierPath {
        let round = frame.height / 2
        let path = UIBezierPath()
        path.move(to: CGPoint(x: frame.minX, y: frame.maxY - 2))
        path.addLine(to: CGPoint(x: frame.minX, y: frame.minY + round))
        path.addArc(
            withCenter: CGPoint(x: frame.minX + round, y: frame.minY + round), radius: round, startAngle: .pi,
            endAngle: -.pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: frame.maxX - round, y: frame.minY))
        path.addArc(
            withCenter: CGPoint(x: frame.maxX - round, y: frame.midY), radius: round, startAngle: -.pi / 2,
            endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: frame.minX + 2, y: frame.maxY))
        path.addArc(
            withCenter: CGPoint(x: frame.minX + 2, y: frame.maxY - 2), radius: 2, startAngle: .pi / 2, endAngle: .pi,
            clockwise: true)
        path.close()
        return path
    }
}

extension ComposerView {
    /// The chips in the box, in the order they stand.
    var chips: [PeerChip] { chipAttachments.map(\.attachment.chip) }

    var holdsChips: Bool {
        textView.textStorage.length > 0 && !chipAttachments.isEmpty
    }

    /// Every chip with where it stands.
    var chipAttachments: [(attachment: PeerChipAttachment, range: NSRange)] {
        let storage = textView.textStorage
        var found: [(PeerChipAttachment, NSRange)] = []
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if let chip = value as? PeerChipAttachment { found.append((chip, range)) }
        }
        return found
    }

    /// The box's words with each chip written as its `@handle`, which is what the lead reads and
    /// what a kept draft holds.
    var chipWords: String {
        let storage = textView.textStorage
        let handles = PeerChip.handles(chips)
        let words = NSMutableString(string: storage.string)
        for (index, item) in chipAttachments.enumerated().reversed() {
            words.replaceCharacters(in: item.range, with: "@" + handles[index])
        }
        return ChipSeats.bare(words as String)
    }

    /// Writes a chip over the half-typed `@` name. The same model again is one chip with a copy
    /// more, and that chip flashes; anything else is a new chip and a space, or no space when words
    /// that bring their own come next.
    func placeChip(_ chip: PeerChip, replacing range: NSRange, spaced: Bool = true) {
        let storage = textView.textStorage
        let (updated, merged) = PeerChip.adding(chip, to: chips)
        if let merged {
            let held = chipAttachments[merged]
            held.attachment.chip = updated[merged]
            storage.replaceCharacters(in: range, with: "")
            textView.selectedRange = NSRange(location: range.location, length: 0)
            flashChip(held.attachment)
        } else {
            let piece = NSMutableAttributedString(
                attachment: PeerChipAttachment(chip: chip, traits: traitCollection))
            piece.addAttributes(ComposerInk.base, range: NSRange(location: 0, length: piece.length))
            if spaced { piece.append(NSAttributedString(string: " ", attributes: ComposerInk.base)) }
            storage.replaceCharacters(in: range, with: piece)
            textView.selectedRange = NSRange(location: range.location + piece.length, length: 0)
        }
        chipsMoved()
    }

    /// Puts the ring round the chips of the chats at work now, and takes it off the rest.
    func showWorking(_ sessions: Set<String>) {
        for item in chipAttachments {
            let working = item.attachment.chip.chat.map { sessions.contains($0.sessionID) } ?? false
            guard item.attachment.isWorking != working else { continue }
            item.attachment.isWorking = working
            redraw(item.range)
        }
    }

    /// Paints every chip again, for the day somebody dresses a model in another character.
    func redrawChips() {
        for item in chipAttachments {
            item.attachment.adopt(traitCollection)
            redraw(item.range)
        }
    }

    /// Puts a kept box back: the words, and each chip where its `@handle` stood.
    func restoreChips(_ placed: [PlacedChip]) {
        guard !placed.isEmpty else { return }
        let storage = textView.textStorage
        let words = storage.string
        let spans = placed.map { item in Self.utf16Span(item, in: words) }
        storage.beginEditing()
        for (item, span) in zip(placed, spans).reversed() {
            let piece = NSMutableAttributedString(
                attachment: PeerChipAttachment(chip: item.chip, traits: traitCollection))
            piece.addAttributes(ComposerInk.base, range: NSRange(location: 0, length: piece.length))
            if let span, NSMaxRange(span) <= storage.length {
                storage.replaceCharacters(in: span, with: piece)
            } else {
                piece.insert(NSAttributedString(string: " ", attributes: ComposerInk.base), at: 0)
                storage.append(piece)
            }
        }
        storage.endEditing()
        chipsMoved()
    }

    /// Where a kept chip's `@handle` stands, counted in characters by Core, as a range of the box.
    private static func utf16Span(_ item: PlacedChip, in words: String) -> NSRange? {
        guard let start = item.start,
            let from = words.index(words.startIndex, offsetBy: start, limitedBy: words.endIndex),
            let to = words.index(from, offsetBy: item.length, limitedBy: words.endIndex)
        else { return nil }
        return NSRange(from..<to, in: words)
    }

    /// Changes the chip at `index` in the box.
    func changeChip(at index: Int, _ change: (inout PeerChip) -> Void) {
        let held = chipAttachments
        guard held.indices.contains(index) else { return }
        var chip = held[index].attachment.chip
        change(&chip)
        held[index].attachment.chip = chip
        chipsMoved()
    }

    func removeChip(at index: Int) {
        let held = chipAttachments
        guard held.indices.contains(index) else { return }
        textView.textStorage.replaceCharacters(in: held[index].range, with: "")
        textView.selectedRange = NSRange(location: held[index].range.location, length: 0)
        chipsMoved()
    }

    /// The first backspace after a chip selects it, the second removes it.
    func backspaceSelectsChip(_ range: NSRange, replacement: String) -> Bool {
        guard replacement.isEmpty, range.length == 1, textView.selectedRange.length == 0,
            range.location < textView.textStorage.length,
            textView.textStorage.attribute(.attachment, at: range.location, effectiveRange: nil) is PeerChipAttachment
        else { return false }
        textView.selectedRange = range
        Theme.Haptics.selection()
        return true
    }

    /// Marks the chip the selection covers, so the person sees what the next backspace takes.
    func pickChipUnderSelection() {
        let selected = textView.selectedRange
        for item in chipAttachments {
            let picked = selected.length == 1 && selected.location == item.range.location
            guard item.attachment.isPicked != picked else { continue }
            item.attachment.isPicked = picked
            redraw(item.range)
        }
    }

    private func flashChip(_ attachment: PeerChipAttachment) {
        attachment.isPicked = true
        Theme.Haptics.tap()
        Task { @MainActor [weak self, weak attachment] in
            try? await Task.sleep(for: .milliseconds(450))
            attachment?.isPicked = false
            self?.chipsMoved()
        }
    }

    /// The chips changed: the box measures again and the chat redraws the lines above it.
    func chipsMoved() {
        let held = chipAttachments
        heldChipCount = held.count
        for item in held { redraw(item.range) }
        textViewDidChange(textView)
        delegate?.composerChipsDidChange()
    }

    /// Tells the text system a chip's picture changed, without touching its words; the box stays
    /// on TextKit 2, which asking for its layout manager would give up.
    private func redraw(_ range: NSRange) {
        let storage = textView.textStorage
        guard NSMaxRange(range) <= storage.length else { return }
        storage.beginEditing()
        storage.edited(.editedAttributes, range: range, changeInLength: 0)
        storage.endEditing()
    }

    /// A tap on a chip opens its menu: the role, the level, copies and taking it out.
    func installChipTap() {
        let tap = PressGesture(target: self, action: #selector(chipTapped(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        textView.addGestureRecognizer(tap)
        textView.addInteraction(chipMenu)
        chipTapRecognizer = tap
    }

    /// The chip under a point in the text view, with where it stands.
    func chip(at point: CGPoint) -> (index: Int, range: NSRange)? {
        guard let position = textView.closestPosition(to: point) else { return nil }
        let offset = textView.offset(from: textView.beginningOfDocument, to: position)
        for (index, item) in chipAttachments.enumerated()
        where item.range.location == offset || NSMaxRange(item.range) == offset {
            guard let start = textView.position(from: textView.beginningOfDocument, offset: item.range.location),
                let end = textView.position(from: start, offset: item.range.length),
                let span = textView.textRange(from: start, to: end)
            else { continue }
            let rect = textView.firstRect(for: span).insetBy(dx: -4, dy: -4)
            if rect.contains(point) { return (index, item.range) }
        }
        return nil
    }

    @objc private func chipTapped(_ tap: UITapGestureRecognizer) {
        let point = tap.location(in: textView)
        guard let hit = chip(at: point), delegate?.composerChipMenu(at: hit.index) != nil else { return }
        chipMenuIndex = hit.index
        textView.selectedRange = NSRange(location: NSMaxRange(hit.range), length: 0)
        Theme.Haptics.selection()
        chipMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
    }
}

extension ComposerView: @MainActor UIEditMenuInteractionDelegate {
    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        guard interaction === chipMenu, let index = chipMenuIndex else { return nil }
        return delegate?.composerChipMenu(at: index)
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration
    ) -> CGRect {
        guard let index = chipMenuIndex, chipAttachments.indices.contains(index) else { return .null }
        let range = chipAttachments[index].range
        guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
            let end = textView.position(from: start, offset: range.length),
            let span = textView.textRange(from: start, to: end)
        else { return .null }
        return textView.firstRect(for: span)
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration,
        animator: any UIEditMenuInteractionAnimating
    ) {
        chipMenuIndex = nil
    }
}
