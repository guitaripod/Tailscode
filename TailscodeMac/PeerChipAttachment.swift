import AppKit
import CodingAgentKit
import TailscodeCore

/// A model mentioned with `@`, standing in the prompt box as one character: the caret steps over
/// it whole, Backspace takes it in two presses, and what it draws is the chip: the creature of the
/// model's maker, its name, the copies and the machine when it is not the lead's
/// (docs/model-swarm.md §3.2). One of the person's chats is the same character with the face of its
/// model, a speech bubble's corner, and a ring round the face while it works (docs/chat-links.md §4.1).
@MainActor
final class PeerChipAttachment: NSTextAttachment {
    var chip: PeerChip {
        didSet { redraw() }
    }
    /// Drawn with the accent ring: selected by the first Backspace, or flashing after a merge.
    var isMarked = false {
        didSet { if isMarked != oldValue { redraw() } }
    }
    /// The chat the chip stands for is at work now.
    var isWorking = false {
        didSet { if isWorking != oldValue { redraw() } }
    }
    private let font: NSFont
    private let onBubble: Bool

    init(chip: PeerChip, font: NSFont, onBubble: Bool = false) {
        self.chip = chip
        self.font = font
        self.onBubble = onBubble
        super.init(data: nil, ofType: nil)
        redraw()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The chip as a picture the text system lays out like a glyph, drawn when it is shown so a
    /// change of appearance is followed without drawing it again.
    private func redraw() {
        let face = PeerChipFace.of(chip, font: font, marked: isMarked, working: isWorking, onBubble: onBubble)
        let size = face.size
        image = NSImage(size: size, flipped: false) { rect in
            face.draw(in: rect)
            return true
        }
        bounds = CGRect(x: 0, y: round((font.capHeight - size.height) / 2), width: size.width, height: size.height)
    }
}

/// What a chip draws, shared by the box and the sent bubble.
struct PeerChipFace: @unchecked Sendable {
    let chip: PeerChip
    let font: NSFont
    let marked: Bool
    let working: Bool
    let onBubble: Bool
    let maker: MarkLook?
    /// What the creature is drawn in, or the dot of a maker nobody here can place.
    let hue: NSColor
    let badgeHue: NSColor
    let accent: NSColor

    @MainActor
    static func of(_ chip: PeerChip, font: NSFont, marked: Bool, working: Bool = false, onBubble: Bool) -> PeerChipFace {
        let maker = MarkLook.maker(id: chip.model, name: chip.faceName)
        let own = { (mark: BrandMark) in onBubble ? NSColor.white : MacTheme.Color.brandMark(mark) }
        let hue = maker.map { own($0.mark) } ?? PeerInk.hue(model: chip.model, name: chip.faceName)
        return PeerChipFace(
            chip: chip, font: font, marked: marked, working: working, onBubble: onBubble, maker: maker,
            hue: hue, badgeHue: maker?.badge.map(own) ?? hue, accent: MacTheme.Color.accent)
    }

    private var height: CGFloat { ceil(font.pointSize * 1.42) }
    private var mark: CGFloat { round(height * 0.76) }
    private var nameFont: NSFont { NSFont.systemFont(ofSize: round(font.pointSize * 0.9), weight: .semibold) }
    private var markFont: NSFont { NSFont.systemFont(ofSize: round(font.pointSize * 0.8)) }

    private var ink: NSColor { onBubble ? .white : .labelColor }

    private var name: NSAttributedString {
        NSAttributedString(string: chip.shownName, attributes: [.font: nameFont, .foregroundColor: ink])
    }

    private var marks: NSAttributedString? {
        let words = [chip.copiesMark, chip.machineMark].compactMap { $0 }
        guard !words.isEmpty else { return nil }
        return NSAttributedString(
            string: words.joined(separator: " "),
            attributes: [.font: markFont, .foregroundColor: ink.withAlphaComponent(0.6)])
    }

    var size: NSSize {
        var width = 5 + mark + 4 + ceil(name.size().width) + 7
        if let marks { width += 4 + ceil(marks.size().width) }
        return NSSize(width: width + 2, height: height + 2)
    }

    func draw(in rect: NSRect) {
        let pill = rect.insetBy(dx: 1, dy: 1)
        let shape = chip.chat == nil
            ? NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2) : Self.speechBubble(pill)
        (onBubble ? NSColor.white.withAlphaComponent(0.2) : NSColor.quaternaryLabelColor).setFill()
        shape.fill()
        if marked {
            accent.setStroke()
            shape.lineWidth = 2
            shape.stroke()
        }
        let place = NSRect(x: pill.minX + 5, y: pill.midY - mark / 2, width: mark, height: mark)
        drawMark(in: place)
        if working {
            let ring = NSBezierPath(ovalIn: place.insetBy(dx: -1.5, dy: -1.5))
            ring.lineWidth = 1.5
            accent.setStroke()
            ring.stroke()
        }
        var x = place.maxX + 4
        let nameSize = name.size()
        name.draw(at: NSPoint(x: x, y: pill.midY - nameSize.height / 2))
        x += ceil(nameSize.width) + 4
        if let marks {
            let markSize = marks.size()
            marks.draw(at: NSPoint(x: x, y: pill.midY - markSize.height / 2))
        }
    }

    /// A pill with the lower left corner of a speech bubble, so a chat never reads as a model.
    private static func speechBubble(_ pill: NSRect) -> NSBezierPath {
        let round = pill.height / 2
        let corner: CGFloat = 2
        let path = NSBezierPath()
        path.move(to: NSPoint(x: pill.minX, y: pill.minY + corner))
        path.line(to: NSPoint(x: pill.minX, y: pill.maxY - round))
        path.appendArc(
            withCenter: NSPoint(x: pill.minX + round, y: pill.maxY - round), radius: round, startAngle: 180, endAngle: 90,
            clockwise: true)
        path.line(to: NSPoint(x: pill.maxX - round, y: pill.maxY))
        path.appendArc(
            withCenter: NSPoint(x: pill.maxX - round, y: pill.midY), radius: round, startAngle: 90, endAngle: -90,
            clockwise: true)
        path.line(to: NSPoint(x: pill.minX + corner, y: pill.minY))
        path.appendArc(
            withCenter: NSPoint(x: pill.minX + corner, y: pill.minY + corner), radius: corner, startAngle: 270, endAngle: 180,
            clockwise: true)
        path.close()
        return path
    }

    private func drawMark(in rect: NSRect) {
        hue.setFill()
        guard let maker, let context = NSGraphicsContext.current?.cgContext else {
            NSBezierPath(ovalIn: rect.insetBy(dx: rect.width * 0.2, dy: rect.height * 0.2)).fill()
            return
        }
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        MarkPaint.draw(
            maker, in: CGRect(origin: .zero, size: rect.size), context: context, mark: hue, badge: badgeHue)
        context.restoreGState()
    }
}
