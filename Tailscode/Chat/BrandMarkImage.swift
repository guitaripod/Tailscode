import TailscodeCore
import UIKit

/// A character as an image: as it was sculpted, or where that is too small to be seen a template drawn
/// once per size and tinted where it is shown with ``Theme/Color/brandMark(_:)``, or, for a look with a
/// decoration in its corner, both characters each in its own colour.
@MainActor
enum BrandMarkImage {
    private static var made: [String: UIImage] = [:]
    private static let capacity = 400
    /// How many pixels a point of an icon is across.
    private static let scale = UIGraphicsImageRendererFormat.default().scale

    static func template(_ mark: BrandMark, side: CGFloat) -> UIImage { stencil(MarkLook(mark), side: side) }

    /// What a place that draws an icon shows. A small one without a decoration is a template that takes the
    /// colour the place gives it, `Theme.Color.brandMark(_:)`; a sculpted one, and one with a decoration, has
    /// its colours in it, for light and for dark, and ignores the tint.
    static func image(_ look: MarkLook, side: CGFloat) -> UIImage {
        guard look.badge != nil || isSculpted(look.mark, side: side) else { return stencil(look, side: side) }
        let pair = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            let image = drawn(look, side: side, in: UITraitCollection(userInterfaceStyle: style))
            pair.register(image, with: traits(style, scale: image.scale))
        }
        let shown = UITraitCollection.current.userInterfaceStyle == .dark ? UIUserInterfaceStyle.dark : .light
        let scale = drawn(look, side: side, in: UITraitCollection(userInterfaceStyle: shown)).scale
        return pair.image(with: traits(shown, scale: scale)).withRenderingMode(.alwaysOriginal)
    }

    /// Whether `mark` in an icon `side` points across is drawn as it was sculpted.
    private static func isSculpted(_ mark: BrandMark, side: CGFloat) -> Bool {
        SculptStudio.shows(mark, pixels: Double(side * scale))
    }

    /// An image an asset holds without its scale is handed back at one pixel to the point.
    private static func traits(_ style: UIUserInterfaceStyle, scale: CGFloat) -> UITraitCollection {
        UITraitCollection {
            $0.userInterfaceStyle = style
            $0.displayScale = scale
        }
    }

    /// The look in one ink, for a place whose ground is already a colour.
    static func stencil(_ look: MarkLook, side: CGFloat) -> UIImage {
        remembered("\(look.mark.rawValue)·\(look.badge?.rawValue ?? "")·\(side)") {
            render(look, side: side, ink: .black, badge: .black).withRenderingMode(.alwaysTemplate)
        }
    }

    /// The look in its own colours as `traits` read them.
    static func drawn(_ look: MarkLook, side: CGFloat, in traits: UITraitCollection) -> UIImage {
        let ink = Theme.Color.brandMark(look.mark).resolvedColor(with: traits)
        let badge = look.badge.map { Theme.Color.brandMark($0).resolvedColor(with: traits) }
        let key = "\(look.mark.rawValue)·\(look.badge?.rawValue ?? "")·\(side)·\(hex(ink))·\(badge.map(hex) ?? "")"
        let fine = SculptStudio.shared.isFine(look.mark, side: Double(side * scale))
        return remembered(fine ? key : nil) {
            render(look, side: side, ink: ink, badge: badge ?? ink, sculpted: true).withRenderingMode(.alwaysOriginal)
        }
    }

    /// Every theme and every choice makes images of its own, so what has been made is let go once
    /// there is far more of it than any screen shows. One without a key is made again when it is next asked
    /// for: a large sculpture whose finest page has not been read yet.
    private static func remembered(_ key: String?, _ make: () -> UIImage) -> UIImage {
        guard let key else { return make() }
        if let hit = made[key] { return hit }
        if made.count >= capacity { made.removeAll(keepingCapacity: true) }
        let image = make()
        made[key] = image
        return image
    }

    private static func render(_ look: MarkLook, side: CGFloat, ink: UIColor, badge: UIColor, sculpted: Bool = false) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let canvas = context.cgContext
            func fill(_ mark: BrandMark, in square: MarkLook.Layout.Square, _ colour: UIColor) {
                if sculpted, canvas.lay(.rest(mark), in: CGRect(x: square.x, y: square.y, width: square.side, height: square.side)) { return }
                canvas.saveGState()
                canvas.translateBy(x: square.x, y: square.y)
                canvas.addPath(mark.outline.path(side: square.side))
                canvas.setFillColor(colour.cgColor)
                canvas.fillPath(using: .evenOdd)
                canvas.restoreGState()
            }
            fill(look.mark, in: MarkLook.Layout.mark(side: side, hasBadge: look.badge != nil), ink)
            guard let corner = look.badge else { return }
            let cut = MarkLook.Layout.cut(side: side)
            canvas.setBlendMode(.clear)
            canvas.fillEllipse(in: CGRect(x: cut.x, y: cut.y, width: cut.side, height: cut.side))
            canvas.setBlendMode(.normal)
            fill(corner, in: MarkLook.Layout.badge(side: side), badge)
        }
    }

    private static func hex(_ colour: UIColor) -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        colour.getRed(&red, green: &green, blue: &blue, alpha: nil)
        return "\(Int(red * 255)).\(Int(green * 255)).\(Int(blue * 255))"
    }
}
