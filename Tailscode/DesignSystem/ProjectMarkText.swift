import TailscodeCore
import UIKit

/// The mark before a project's name as a run of a line's text: the project's icon, or the sign that
/// its server worked the project out. It stands inside the line's own height, so no row grows for it.
@MainActor
enum ProjectMarkText {
    private static let drawn: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 128
        return cache
    }()

    /// - Parameter strength: how much of its colour the line keeps, which a read row steps back.
    static func run(_ mark: ProjectMark, strength: Double = 1) -> NSAttributedString? {
        let font = Theme.Ramp.font(.panelFootnote)
        let side = CGFloat(ProjectMark.side(lineHeight: Double(font.lineHeight)))
        let attachment = NSTextAttachment()
        switch mark {
        case .icon(let id):
            guard let image = icon(id, side: side, strength: strength) else { return nil }
            attachment.image = image
            attachment.bounds = CGRect(x: 0, y: ((font.capHeight - side) / 2).rounded(), width: side, height: side)
        case .traced:
            let face = UIImage.SymbolConfiguration(pointSize: font.pointSize * 0.7, weight: .semibold)
            guard
                let image = UIImage(systemName: ProjectMark.tracedSymbol, withConfiguration: face)?
                    .withTintColor(Theme.Color.tertiaryLabel, renderingMode: .alwaysOriginal)
            else { return nil }
            attachment.image = image
            attachment.bounds = CGRect(
                x: 0, y: (font.capHeight - image.size.height) / 2, width: image.size.width, height: image.size.height)
        }
        let run = NSMutableAttributedString(attachment: attachment)
        run.append(NSAttributedString(string: "\u{2009}\u{2009}"))
        run.addAttribute(.font, value: font, range: NSRange(location: 0, length: run.length))
        return run
    }

    /// The icon cut round, with a hairline around it so one as dark or as light as the list keeps its edge.
    private static func icon(_ id: String, side: CGFloat, strength: Double) -> UIImage? {
        let key = "\(id)|\(side)|\(strength)" as NSString
        if let image = drawn.object(forKey: key) { return image }
        guard let source = ProjectIconDesk.shared.data(id).flatMap(UIImage.init(data:)) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let image = UIGraphicsImageRenderer(bounds: bounds).image { _ in
            UIBezierPath(roundedRect: bounds, cornerRadius: side * ProjectMark.cornerShare).addClip()
            source.draw(in: bounds, blendMode: .normal, alpha: strength)
            UIColor(white: 0.5, alpha: 0.4 * strength).setStroke()
            let rim = UIBezierPath(
                roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), cornerRadius: side * ProjectMark.cornerShare)
            rim.lineWidth = 0.5
            rim.stroke()
        }
        drawn.setObject(image, forKey: key)
        return image
    }
}
