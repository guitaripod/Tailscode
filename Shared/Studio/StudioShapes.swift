import Foundation
import ImageIO

/// The shapes of pictures on this device, read from their headers once each: the stage asks for the held
/// reference's on every change, and a file's header does not change under a working surface.
/// `NSCache` is thread-safe, which is what lets the read happen off the main actor.
enum StudioShapes {
    nonisolated(unsafe) private static let ratios: NSCache<NSString, NSNumber> = {
        let cache = NSCache<NSString, NSNumber>()
        cache.countLimit = 32
        return cache
    }()

    /// What is already known about a picture's shape, nil until it has been read at least once.
    static func held(ofFileAt path: String) -> Double? {
        ratios.object(forKey: path as NSString)?.doubleValue
    }

    static func read(ofFileAt path: String) -> Double? {
        if let known = held(ofFileAt: path) { return known }
        guard let size = pixelSize(ofFileAt: path) else { return nil }
        let ratio = Double(size.width) / Double(size.height)
        ratios.setObject(NSNumber(value: ratio), forKey: path as NSString)
        return ratio
    }

    /// The size of a picture on disk the way it stands, read from its header: all that is needed to
    /// know the rectangle an edit or a clip will land in before anything is decoded.
    static func pixelSize(ofFileAt path: String) -> (width: Int, height: Int)? {
        guard !path.isEmpty,
            let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0
        else { return nil }
        let turned = (properties[kCGImagePropertyOrientation] as? UInt32).map { $0 >= 5 } ?? false
        return turned ? (height, width) : (width, height)
    }
}
