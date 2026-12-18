import AppKit
import CodingAgentKit
import TailscodeCore

/// A model mentioned with `@`, standing in the prompt box as one character: the caret steps over
/// it whole, Backspace takes it in two presses, and what it draws is the chip — the model's ball,
/// its name, the copies and the machine when it is not the lead's (docs/model-swarm.md §3.2).
@MainActor
final class PeerChipAttachment: NSTextAttachment {
    var chip: PeerChip {
        didSet { redraw() }
    }
    /// Drawn with the accent ring: selected by the first Backspace, or flashing after a merge.
    var isMarked = false {
        didSet { if isMarked != oldValue { redraw() } }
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
        let face = PeerChipFace.of(chip, font: font, marked: isMarked, onBubble: onBubble)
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
    let onBubble: Bool
    let hue: NSColor
    let accent: NSColor

    @MainActor
    static func of(_ chip: PeerChip, font: NSFont, marked: Bool, onBubble: Bool) -> PeerChipFace {
        PeerChipFace(
            chip: chip, font: font, marked: marked, onBubble: onBubble,
            hue: PeerInk.hue(model: chip.model, name: chip.name), accent: MacTheme.Color.accent)
    }

    private var height: CGFloat { ceil(font.pointSize * 1.42) }
    private var ball: CGFloat { round(height * 0.57) }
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
        var width = 5 + ball + 4 + ceil(name.size().width) + 7
        if let marks { width += 4 + ceil(marks.size().width) }
        return NSSize(width: width + 2, height: height + 2)
    }

    func draw(in rect: NSRect) {
        let pill = rect.insetBy(dx: 1, dy: 1)
        let shape = NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2)
        (onBubble ? NSColor.white.withAlphaComponent(0.2) : NSColor.quaternaryLabelColor).setFill()
        shape.fill()
        if marked {
            accent.setStroke()
            shape.lineWidth = 2
            shape.stroke()
        }
        let ballRect = NSRect(x: pill.minX + 5, y: pill.midY - ball / 2, width: ball, height: ball)
        Self.drawBall(hue, in: ballRect)
        var x = ballRect.maxX + 4
        let nameSize = name.size()
        name.draw(at: NSPoint(x: x, y: pill.midY - nameSize.height / 2))
        x += ceil(nameSize.width) + 4
        if let marks {
            let markSize = marks.size()
            marks.draw(at: NSPoint(x: x, y: pill.midY - markSize.height / 2))
        }
    }

    /// The model's ball: its colour, lit from the top left like the party's.
    static func drawBall(_ hue: NSColor, in rect: NSRect) {
        let circle = NSBezierPath(ovalIn: rect)
        hue.setFill()
        circle.fill()
        let light = NSGradient(colors: [NSColor.white.withAlphaComponent(0.7), NSColor.white.withAlphaComponent(0)])
        let center = NSPoint(x: rect.minX + rect.width * 0.35, y: rect.maxY - rect.height * 0.3)
        light?.draw(
            fromCenter: center, radius: 0, toCenter: center, radius: rect.width * 0.45,
            options: [])
    }
}
