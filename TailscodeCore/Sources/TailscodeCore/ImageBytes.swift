import Foundation

/// What a picture's bytes actually are, judged from magic numbers rather than from a filename
/// that may be missing or lying. Every save path uses this so the file written carries the
/// extension of the bytes the server sent — the one thing a re-encode can never promise.
public enum ImageBytes {
    public static func sniffedExtension(_ data: Data) -> String? {
        guard data.count >= 12 else { return nil }
        let head = [UInt8](data.prefix(12))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        if head.starts(with: [0x47, 0x49, 0x46, 0x38]) { return "gif" }
        if head[0...3].elementsEqual([0x52, 0x49, 0x46, 0x46]),
            head[8...11].elementsEqual([0x57, 0x45, 0x42, 0x50])
        {
            return "webp"
        }
        if head[4...7].elementsEqual([0x66, 0x74, 0x79, 0x70]) { return "heic" }
        return nil
    }

    /// Whether bytes that arrived without a word about what they are begin like a picture does.
    static func isPicture(_ data: Data) -> Bool {
        if sniffedExtension(data) != nil { return true }
        let head = [UInt8](data.prefix(4))
        return head.starts(with: [0x42, 0x4D]) || head == [0x49, 0x49, 0x2A, 0x00] || head == [0x4D, 0x4D, 0x00, 0x2A]
    }

    /// What to call the bytes when they are handed to a model: the container they actually are,
    /// never the one a picker's filename claimed. A pasteboard image, a camera frame and a photo
    /// library original arrive as three different containers under the same request, and a mime
    /// that disagrees with the bytes is refused on the other machine.
    public static func kind(of data: Data) -> (mime: String, ext: String) {
        let ext = sniffedExtension(data) ?? "jpg"
        return (AttachmentIntake.mime(forExtension: ext), ext)
    }

    /// The name to save under: the given one, gaining the sniffed extension only when it has
    /// none of its own.
    public static func exportFilename(_ filename: String, data: Data) -> String {
        let trimmed = filename.trimmingCharacters(in: .whitespaces)
        let base = trimmed.isEmpty ? "image" : trimmed
        guard (base as NSString).pathExtension.isEmpty,
            let ext = sniffedExtension(data)
        else { return base }
        return base + "." + ext
    }

    /// Where a file of this name goes in a folder without taking the place of one that is there:
    /// under its own name, or numbered. Four pictures of one sentence all want the same name.
    public static func freeURL(for name: String, in folder: URL) -> URL {
        let wanted = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: wanted.path) else { return wanted }
        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        let suffix = ext.isEmpty ? "" : "." + ext
        for number in 2..<1000 {
            let next = folder.appendingPathComponent("\(stem) \(number)\(suffix)")
            if !FileManager.default.fileExists(atPath: next.path) { return next }
        }
        return folder.appendingPathComponent("\(stem) \(UUID().uuidString.prefix(8))\(suffix)")
    }
}
