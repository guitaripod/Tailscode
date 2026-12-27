import Foundation

#if canImport(ImageIO)
    import CoreGraphics
    import ImageIO
    import UniformTypeIdentifiers
#endif

/// A picture somebody starts from, as the machine that paints can open it. Its image library reads
/// neither what an iPhone's camera writes (HEIC) nor a RAW, and says so only once the render has
/// already failed.
extension ImageBytes {
    /// The containers a ComfyUI opens with nothing added to it.
    private static let portable: Set<String> = ["png", "jpg", "gif", "webp"]

    /// What people keep pictures in besides, which has to be drawn again first.
    private static let redrawable: Set<String> = [
        "jpeg", "heic", "heif", "avif", "tif", "tiff", "bmp", "jxl", "dng",
    ]

    /// Whether a file's name says it is a picture a render can start from.
    public static func isPicture(named name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return portable.contains(ext) || redrawable.contains(ext)
    }

    /// The longest side a picture that has to be drawn again keeps. No model here looks at more, and
    /// a photo from a 48-megapixel camera would otherwise be three times the upload.
    public static let redrawnSide = 4096

    /// Draws any picture this device can open once more as a JPEG, or as a PNG when it has
    /// transparency, upright. Core does it itself where it has the means; a client on any other
    /// platform hands its own over once, at launch.
    nonisolated(unsafe) public static var redraw: @Sendable (Data) -> Data? = { data in
        #if canImport(ImageIO)
            return drawn(data)
        #else
            return nil
        #endif
    }

    /// The picture as it can be sent: as it came where the machine can open it, else drawn again,
    /// under a name that says what it now is. One that cannot be drawn goes as it is, because the
    /// machine may yet know better.
    static func portable(_ data: Data, named name: String) -> (data: Data, name: String) {
        if let ext = sniffedExtension(data), portable.contains(ext) { return (data, name) }
        guard let again = redraw(data), let ext = sniffedExtension(again) else { return (data, name) }
        return (again, (name as NSString).deletingPathExtension + "." + ext)
    }

    /// The suffix of a picture every ComfyUI opens as it is, or nil for any other bytes.
    static func portableExtension(_ data: Data) -> String? {
        sniffedExtension(data).flatMap { portable.contains($0) ? $0 : nil }
    }

    #if canImport(ImageIO)
        private static func drawn(_ data: Data) -> Data? {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: redrawnSide,
            ]
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { return nil }
            let isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
            let type: UTType = isOpaque ? .jpeg : .png
            let written = NSMutableData()
            guard
                let destination = CGImageDestinationCreateWithData(
                    written, type.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(
                destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
            return CGImageDestinationFinalize(destination) ? written as Data : nil
        }
    #endif
}
