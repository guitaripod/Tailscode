import CodingAgentKit
import MidgarCore
import Photos
import TailscodeCore
import UIKit
import UniformTypeIdentifiers

/// A picture in the conversation together with the bytes it arrived as. Saving
/// and sharing use the original bytes wherever they exist: a screenshot the
/// agent sent is a PNG, and re-encoding it from the decoded bitmap would hand
/// the photo library a different, larger, lossier file than the one on the
/// server.
struct ImagePayload: Sendable {
    let image: UIImage
    let data: Data?
    let filename: String
    /// The picture as the conversation names it, which decides what its menu offers. Nil for one
    /// this app made.
    let file: FileReference?

    init(image: UIImage, data: Data?, filename: String, file: FileReference? = nil) {
        self.image = image
        self.data = data
        self.filename = filename
        self.file = file
    }

    /// Where on the web the picture is, for one an answer named by its address.
    var webURL: URL? { file.flatMap(WebPicture.address).flatMap(URL.init(string:)) }

    var type: UTType {
        if let data, let identified = ImagePayload.type(of: data) { return identified }
        return UTType(filenameExtension: (filename as NSString).pathExtension) ?? .png
    }

    /// Bytes fit to write out: the originals when they are a format everything
    /// downstream understands, a PNG rendering when they are not (or absent).
    var exportData: Data {
        if let data, ImagePayload.type(of: data) != nil { return data }
        return image.pngData() ?? image.jpegData(compressionQuality: 0.95) ?? Data()
    }

    var exportFilename: String {
        let name = filename.isEmpty ? String(localized: "Image") : filename
        let preferred = type.preferredFilenameExtension ?? "png"
        guard (name as NSString).pathExtension.isEmpty else { return name }
        return "\(name).\(preferred)"
    }

    /// Sniffed from the bytes rather than trusted from the filename — a server
    /// path says `.png` about whatever was written to it.
    private static func type(of data: Data) -> UTType? {
        let prefix = [UInt8](data.prefix(12))
        guard prefix.count >= 12 else { return nil }
        if prefix.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return .png }
        if prefix.starts(with: [0xFF, 0xD8, 0xFF]) { return .jpeg }
        if prefix.starts(with: [0x47, 0x49, 0x46]) { return .gif }
        if prefix.starts(with: [0x52, 0x49, 0x46, 0x46]), Array(prefix[8..<12]) == Array("WEBP".utf8)
        {
            return .webP
        }
        if Array(prefix[4..<8]) == Array("ftyp".utf8) { return .heic }
        return nil
    }
}

extension ImagePayload {
    /// Reads a picture off the disk and decodes it, away from the main thread, or nil when there is none
    /// there to read.
    static func read(atPath path: String, named filename: String) async -> ImagePayload? {
        await Task.detached(priority: .userInitiated) {
            guard let data = FileManager.default.contents(atPath: path), let image = UIImage(data: data)
            else { return nil }
            return ImagePayload(image: image, data: data, filename: filename)
        }.value
    }
}

/// Getting a picture out of the chat: into the photo library, the pasteboard,
/// the Files app, or whatever a share sheet offers.
enum ImageExport {
    enum Outcome: Sendable {
        case saved
        case denied
        case failed
    }

    /// Whether saving would have to ask first, which iOS only lets an app in front do.
    static var isUnasked: Bool { PHPhotoLibrary.authorizationStatus(for: .addOnly) == .notDetermined }

    /// Asks only for add-only access — the app writes one picture and never
    /// reads the library, and the add-only prompt says exactly that.
    static func saveToPhotos(_ payload: ImagePayload) async -> Outcome {
        let bytes = payload.exportData
        let fallback = payload.image.pngData()
        guard !bytes.isEmpty else { return .failed }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return .denied }
        if await write(bytes) { return .saved }
        if let fallback, fallback != bytes, await write(fallback) { return .saved }
        MidgarLog.error("save to photos failed for \(payload.exportFilename)", category: .ui)
        return .failed
    }

    private static func write(_ data: Data) async -> Bool {
        await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            } completionHandler: { success, _ in
                continuation.resume(returning: success)
            }
        }
    }

    /// Puts both the original bytes and a decoded image on the pasteboard, so a
    /// paste target that understands PNG gets the PNG and one that only speaks
    /// UIImage still gets something.
    @MainActor
    static func copy(_ payload: ImagePayload) {
        let bytes = payload.exportData
        guard !bytes.isEmpty else {
            UIPasteboard.general.image = payload.image
            return
        }
        UIPasteboard.general.setItems([[payload.type.identifier: bytes]])
    }

    /// Writes the picture where a share sheet or the Files exporter can take
    /// it from, under the name it has on the server.
    static func temporaryFile(_ payload: ImagePayload) -> URL? {
        let bytes = payload.exportData
        guard !bytes.isEmpty else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        prune()
        let url = folder.appendingPathComponent(sanitized(payload.exportFilename))
        do {
            try bytes.write(to: url, options: .atomic)
            return url
        } catch {
            MidgarLog.error("could not stage \(payload.exportFilename): \(error)", category: .ui)
            return nil
        }
    }

    private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("shared-images", isDirectory: true)

    /// A staged copy only has to outlive the share sheet that reads it, so an
    /// hour-old one is litter in the app's temp directory.
    static func prune() { CacheDiet.prune(folder, keep: 3_600, cap: 200 * 1024 * 1024) }

    private static func sanitized(_ name: String) -> String {
        let cleaned = name.map { $0 == "/" || $0 == ":" ? "_" : $0 }
        return String(String(cleaned).suffix(80))
    }
}
