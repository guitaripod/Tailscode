import TailscodeCore
import UIKit

/// Small copies of what the next render starts from, for the slot beside the words and for the rows of
/// its menu. A photo handed in is many megapixels, so each is read once, off the main thread, at the
/// size it is worn.
@MainActor
final class StudioReferenceThumbs {
    /// One that was asked for has come.
    var onReady: (() -> Void)?

    private let held = NSCache<NSString, UIImage>()
    private var asked: Set<String> = []
    /// The ones that could not be read, which are asked for again after a while and not at every look.
    private var unreadable = StudioFailureLedger()

    nonisolated private static let side: CGFloat = 168
    private static let rowSide: CGFloat = 32

    init() { held.countLimit = 4 * ImageGenSlot.referenceLimit }

    /// The picture as the slot wears it, or nil until it has been read, which asking for it starts.
    func picture(of reference: ImageGenReference, in library: ImageLibrary) -> UIImage? {
        if let picture = held.object(forKey: reference.id as NSString) { return picture }
        if let kept = reference.kept, let tile = library.cachedThumbnail(of: kept) { return tile }
        guard !unreadable.holds(reference.id), asked.insert(reference.id).inserted else { return nil }
        Task { [weak self] in
            let image = await Self.read(reference, from: library)
            guard let self else { return }
            self.asked.remove(reference.id)
            guard let image else { return self.unreadable.note(reference.id) }
            self.held.setObject(image, forKey: reference.id as NSString)
            self.onReady?()
        }
        return nil
    }

    /// The same as a menu row wears it: a small square with the corners of a tile.
    func row(of reference: ImageGenReference, in library: ImageLibrary) -> UIImage? {
        let name = "row:" + reference.id
        if let row = held.object(forKey: name as NSString) { return row }
        guard let picture = picture(of: reference, in: library), picture.size.width > 0,
            picture.size.height > 0
        else { return nil }
        let square = CGRect(x: 0, y: 0, width: Self.rowSide, height: Self.rowSide)
        let drawn = UIGraphicsImageRenderer(size: square.size).image { _ in
            UIBezierPath(roundedRect: square, cornerRadius: 6).addClip()
            let scale = max(square.width / picture.size.width, square.height / picture.size.height)
            let size = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
            picture.draw(
                in: CGRect(
                    x: square.midX - size.width / 2, y: square.midY - size.height / 2, width: size.width,
                    height: size.height))
        }.withRenderingMode(.alwaysOriginal)
        held.setObject(drawn, forKey: name as NSString)
        return drawn
    }

    private static func read(_ reference: ImageGenReference, from library: ImageLibrary) async -> UIImage? {
        let path = reference.path
        if !path.isEmpty,
            let image = await Task.detached(priority: .userInitiated, operation: {
                FileManager.default.contents(atPath: path).flatMap {
                    ImageLibrary.downsample($0, longestSide: side)
                }
            }).value
        {
            return UIImage(cgImage: image)
        }
        guard let kept = reference.kept else { return nil }
        return await library.thumbnail(of: kept)
    }
}
