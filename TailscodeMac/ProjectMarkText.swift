import AppKit
import TailscodeCore

/// The mark before a project's name as a run of a line's text: the project's icon, or the sign that
/// its server worked the project out. It stands inside the line's own height, so no row grows for it.
@MainActor
enum ProjectMarkText {
    private static let drawn: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 128
        return cache
    }()

    /// - Parameter strength: how much of its colour the line keeps, which a read row steps back.
    static func run(_ mark: ProjectMark, strength: Double = 1) -> NSAttributedString? {
        let font = MacTheme.Ramp.font(.panelFootnote)
        let side = CGFloat(ProjectMark.side(lineHeight: Double(font.ascender - font.descender + font.leading)))
        let attachment = NSTextAttachment()
        switch mark {
        case .icon(let id):
            guard let image = icon(id, side: side, strength: strength) else { return nil }
            attachment.image = image
            attachment.bounds = NSRect(x: 0, y: ((font.capHeight - side) / 2).rounded(), width: side, height: side)
        case .traced:
            let face = NSImage.SymbolConfiguration(pointSize: font.pointSize * 0.7, weight: .semibold)
                .applying(.init(paletteColors: [MacTheme.Color.tertiaryLabel]))
            guard
                let image = NSImage(
                    systemSymbolName: ProjectMark.tracedSymbol, accessibilityDescription: nil)?
                    .withSymbolConfiguration(face)
            else { return nil }
            attachment.image = image
            attachment.bounds = NSRect(
                x: 0, y: (font.capHeight - image.size.height) / 2, width: image.size.width, height: image.size.height)
        }
        let run = NSMutableAttributedString(attachment: attachment)
        run.append(NSAttributedString(string: "\u{2009}\u{2009}"))
        run.addAttribute(.font, value: font, range: NSRange(location: 0, length: run.length))
        return run
    }

    /// The icon cut round, with a hairline around it so one as dark or as light as the list keeps its edge.
    private static func icon(_ id: String, side: CGFloat, strength: Double) -> NSImage? {
        let key = "\(id)|\(side)|\(strength)" as NSString
        if let image = drawn.object(forKey: key) { return image }
        guard let source = ProjectIconDesk.shared.data(id).flatMap(NSImage.init(data:)) else { return nil }
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { bounds in
            let corner = side * ProjectMark.cornerShare
            NSBezierPath(roundedRect: bounds, xRadius: corner, yRadius: corner).addClip()
            NSGraphicsContext.current?.imageInterpolation = .high
            source.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: strength)
            NSColor(white: 0.5, alpha: 0.4 * strength).setStroke()
            let rim = NSBezierPath(
                roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: corner, yRadius: corner)
            rim.lineWidth = 0.5
            rim.stroke()
            return true
        }
        drawn.setObject(image, forKey: key)
        return image
    }
}
