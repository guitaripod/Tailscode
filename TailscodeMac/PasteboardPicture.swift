import AppKit
import ImageIO
import TailscodeCore
import UniformTypeIdentifiers

/// A picture on a pasteboard, taken as the bytes its source wrote whenever it wrote a format a
/// model reads, so a screenshot or a copied photo lands in the time it takes to copy its bytes.
/// Only a source that offers nothing but TIFF costs an encode, and that runs off the main thread:
/// a 5K TIFF takes a fifth of a second to become a PNG, which on the main thread is a paste that
/// freezes the window.
enum PasteboardPicture {
    private static let carriedTypes: [(type: NSPasteboard.PasteboardType, mime: String)] = [
        (.png, "image/png"),
        (NSPasteboard.PasteboardType(UTType.jpeg.identifier), "image/jpeg"),
        (NSPasteboard.PasteboardType(UTType.gif.identifier), "image/gif"),
        (NSPasteboard.PasteboardType(UTType.webP.identifier), "image/webp"),
    ]

    static func holds(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: carriedTypes.map(\.type) + [.tiff]) != nil
    }

    /// The picture as the source wrote it, or nil when it wrote none a model reads.
    static func carried(on pasteboard: NSPasteboard) -> ClipboardImage? {
        for entry in carriedTypes {
            guard let data = pasteboard.data(forType: entry.type), !data.isEmpty else { continue }
            return ClipboardImage(data: data, mime: entry.mime)
        }
        return nil
    }

    /// The picture now, encoding a TIFF on the calling thread. For a read that has to answer at
    /// once; a paste uses `read` instead.
    static func now(on pasteboard: NSPasteboard) -> ClipboardImage? {
        if let image = carried(on: pasteboard) { return image }
        return pasteboard.data(forType: .tiff).flatMap(png(fromTIFF:)).map { ClipboardImage(data: $0) }
    }

    /// Hands the picture to `done` on the main thread: at once when the source wrote one a model
    /// reads, after an encode off the main thread when it wrote only TIFF, and nil when the TIFF
    /// does not decode. The bytes are read before this returns, so a drag's pasteboard that is
    /// gone a moment later has already given them up. Returns false when there is no picture.
    @MainActor
    static func read(
        from pasteboard: NSPasteboard, _ done: @escaping @MainActor @Sendable (ClipboardImage?) -> Void
    ) -> Bool {
        if let image = carried(on: pasteboard) {
            done(image)
            return true
        }
        guard let tiff = pasteboard.data(forType: .tiff) else { return false }
        Task.detached(priority: .userInitiated) {
            let image = png(fromTIFF: tiff).map { ClipboardImage(data: $0) }
            await MainActor.run { done(image) }
        }
        return true
    }

    private static func png(fromTIFF tiff: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(tiff as CFData, nil) else { return nil }
        let out = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                out, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, nil)
        guard CGImageDestinationFinalize(destination), out.length > 0 else { return nil }
        return out as Data
    }
}
