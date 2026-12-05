import TailscodeCore
import UIKit

/// A company's own mark as a template image: drawn once per size, and tinted where it is shown
/// with ``Theme/Color/brandMark(_:)`` so it follows the theme like any other ink.
@MainActor
enum BrandMarkImage {
    private static var made: [String: UIImage] = [:]

    static func template(_ mark: BrandMark, side: CGFloat) -> UIImage {
        let key = "\(mark.rawValue)·\(side)"
        if let hit = made[key] { return hit }
        let path = mark.outline.path(side: side)
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            context.cgContext.addPath(path)
            context.cgContext.setFillColor(UIColor.black.cgColor)
            context.cgContext.fillPath(using: .evenOdd)
        }.withRenderingMode(.alwaysTemplate)
        made[key] = image
        return image
    }
}
