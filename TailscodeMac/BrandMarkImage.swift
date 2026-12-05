import AppKit
import TailscodeCore

/// A company's own mark as a template image, and as a view wearing it in the mark's colour.
@MainActor
enum BrandMarkImage {
    static func template(_ mark: BrandMark, side: CGFloat) -> NSImage {
        let outline = mark.outline
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(outline.path(side: side))
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The mark already in `color`, with `gap` points of room after it, for a control that draws
    /// its image as it comes: an accessory-bar button neither tints a template nor leaves room
    /// between its image and its title. The colour is read at each draw, so it follows the
    /// appearance.
    static func inked(_ mark: BrandMark, side: CGFloat, color: NSColor, gap: CGFloat) -> NSImage {
        let outline = mark.outline
        return NSImage(size: NSSize(width: side + gap, height: side), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(outline.path(side: side))
            context.setFillColor(color.cgColor)
            context.fillPath(using: .evenOdd)
            return true
        }
    }

    /// The mark `side` points square in its own colour, or that much room where there is no
    /// mark, so names keep one left edge down a list that mixes makers.
    static func slot(_ mark: BrandMark?, side: CGFloat) -> NSView {
        let view: NSView
        if let mark {
            let face = NSImageView(image: template(mark, side: side))
            face.contentTintColor = MacTheme.Color.brandMark(mark)
            face.imageScaling = .scaleNone
            face.setAccessibilityElement(false)
            view = face
        } else {
            view = NSView()
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: side),
            view.heightAnchor.constraint(equalToConstant: side),
        ])
        return view
    }
}
