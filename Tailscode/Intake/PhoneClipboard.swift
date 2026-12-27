import TailscodeCore
import UIKit
import UniformTypeIdentifiers

/// What a paste, a drop or another app hands the phone, read into the one shape every client gives
/// `PasteIntake` (`ClipboardOffer`), so what it means is Core's decision on the phone too.
///
/// An item is one of three things. Words are anything that offers plain text, a copied link
/// included, and stay with UIKit's own paste so selection and undo behave as they do everywhere
/// else; a note copied with a picture inside it is words. A picture is an item that offers an
/// image and no words: a photo copied in Photos, an image copied in Safari (whose address rides
/// beside it and is not the point), a screenshot. Everything else is a file: what the Files app
/// copies, a PDF, a clip, an archive.
enum PhoneClipboard {
    enum Shape: Equatable {
        case words
        case picture
        case file
    }

    /// The files a reading copied out of their providers, held until the plan has read them.
    struct Holding {
        let offer: ClipboardOffer
        /// Files that could not be taken, said by name.
        let notices: [String]
        let folder: URL

        func release() {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    static func shape(of provider: NSItemProvider) -> Shape {
        shape(of: provider.registeredContentTypes)
    }

    static func shape(of types: [UTType]) -> Shape {
        if types.contains(where: { $0.conforms(to: .plainText) }) { return .words }
        if types.contains(where: { $0.conforms(to: .image) }) { return .picture }
        if types.allSatisfy({ $0.conforms(to: .url) || $0.conforms(to: .text) }) { return .words }
        return .file
    }

    /// Whether the pasteboard holds anything a box of words cannot take by itself. Read from the
    /// types alone, which raises no paste alert.
    static func holdsThings(_ pasteboard: UIPasteboard) -> Bool {
        pasteboard.types(forItemSet: nil)?.contains { kinds in
            shape(of: kinds.compactMap { UTType($0) }) != .words
        } ?? false
    }

    /// Whether the pasteboard holds a picture that is not one of the words beside it. Read from the types
    /// alone, which raises no paste alert.
    static func holdsPicture(_ pasteboard: UIPasteboard) -> Bool {
        pasteboard.types(forItemSet: nil)?.contains { kinds in
            shape(of: kinds.compactMap { UTType($0) }) == .picture
        } ?? false
    }

    /// Reads every picture and file the providers hold, in order. Pictures arrive as bytes a model
    /// reads, files are copied beside each other into one folder the holding removes. `carrying` is
    /// whether the server takes videos and files past the cap (`ModelAbilities.uploads`), and
    /// `progress` is told of each file the system has to fetch before it can be read.
    @MainActor
    static func read(
        _ providers: [NSItemProvider], carrying: Bool = false, progress: ((Progress) -> Void)? = nil
    ) async -> Holding {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Handed", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        var paths: [String] = []
        var images: [(place: Int, image: ClipboardImage)] = []
        var notices: [String] = []
        for (index, provider) in providers.enumerated() {
            switch shape(of: provider) {
            case .words:
                continue
            case .picture:
                if let image = await picture(from: provider) {
                    images.append((paths.count, image))
                } else {
                    notices.append(unreadable(provider))
                }
            case .file:
                switch await file(
                    from: provider, into: folder.appendingPathComponent("\(index)"), carrying: carrying,
                    progress: progress)
                {
                case .success(let path): paths.append(path)
                case .failure(let refusal): notices.append(refusal.message)
                }
            }
        }
        if !paths.isEmpty {
            for (place, image) in images.reversed() {
                guard let path = write(image, into: folder.appendingPathComponent("p\(place)-\(UUID().uuidString.prefix(4))"))
                else { continue }
                paths.insert(path, at: place)
            }
            images = []
        }
        return Holding(
            offer: ClipboardOffer(paths: paths, images: images.map(\.image)), notices: notices, folder: folder)
    }

    private static func unreadable(_ provider: NSItemProvider) -> String {
        guard let name = provider.suggestedName else {
            return String(localized: "A picture on the clipboard couldn't be read.")
        }
        return String(localized: "Couldn't read \(name).")
    }

    /// The types a model reads as they are; anything else (HEIC from the camera, TIFF, a RAW) is
    /// drawn once and sent as JPEG.
    private static let readableTypes: [UTType] = [.png, .jpeg, .gif, .webP]

    @MainActor
    private static func picture(from provider: NSItemProvider) async -> ClipboardImage? {
        let types = provider.registeredContentTypes
        let name = provider.suggestedName
        if let direct = types.first(where: { type in readableTypes.contains { type.conforms(to: $0) } }),
            let data = await data(from: provider, type: direct)
        {
            return await Task.detached(priority: .userInitiated) {
                fitted(ClipboardImage(data: data, mime: ImageBytes.kind(of: data).mime, name: name))
            }.value
        }
        guard let any = types.first(where: { $0.conforms(to: .image) }),
            let data = await data(from: provider, type: any)
        else { return nil }
        return await Task.detached(priority: .userInitiated) {
            UIImage(data: data).flatMap { jpeg($0, name: name) }
        }.value
    }

    /// Files handed over from another app, each picture made one a model reads: a HEIC from the
    /// camera or a picture past the cap is drawn once as a JPEG beside the original, which it
    /// replaces. Everything else is handed back as it came.
    static func sendable(_ files: [URL]) async -> [URL] {
        await Task.detached(priority: .userInitiated) {
            files.map { file in
                guard let type = UTType(filenameExtension: file.pathExtension),
                    type.conforms(to: .image)
                else { return file }
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                let readable = readableTypes.contains { type.conforms(to: $0) }
                guard !readable || size > AttachmentIntake.byteCap,
                    type != .gif || size > AttachmentIntake.byteCap,
                    let drawn = UIImage(contentsOfFile: file.path),
                    let image = jpeg(drawn, name: nil)
                else { return file }
                let target = file.deletingPathExtension().appendingPathExtension("jpg")
                let place = target == file ? file : HandoffDrop.unique(target.lastPathComponent, in: file.deletingLastPathComponent())
                guard (try? image.data.write(to: place)) != nil else { return file }
                if place != file { try? FileManager.default.removeItem(at: file) }
                return place
            }
        }.value
    }

    /// A picture past the cap is drawn smaller rather than refused: a photo from a 48-megapixel
    /// camera is more than any model looks at, and the person asked about what is in it.
    nonisolated private static func fitted(_ image: ClipboardImage) -> ClipboardImage? {
        guard image.data.count > AttachmentIntake.byteCap, image.mime != "image/gif" else {
            return image
        }
        guard let drawn = UIImage(data: image.data) else { return image }
        return jpeg(drawn, name: image.name)
    }

    nonisolated private static func jpeg(_ image: UIImage, name: String?) -> ClipboardImage? {
        var side: CGFloat = max(image.size.width, image.size.height) * image.scale
        var bytes = image.jpegData(compressionQuality: 0.9)
        while let data = bytes, data.count > AttachmentIntake.byteCap, side > 1024 {
            side = min(side * 0.7, 4096)
            bytes = scaled(image, longestSide: side)?.jpegData(compressionQuality: 0.85)
        }
        guard let data = bytes else { return nil }
        return ClipboardImage(data: data, mime: "image/jpeg", name: name)
    }

    nonisolated private static func scaled(_ image: UIImage, longestSide: CGFloat) -> UIImage? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let ratio = longestSide / (longest * image.scale)
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    @MainActor
    private static func data(from provider: NSItemProvider, type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(for: type) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    /// A file is taken out of the provider while its URL lives, and only when it fits: one the
    /// server cannot be sent is refused before a byte of it is copied.
    @MainActor
    private static func file(
        from provider: NSItemProvider, into folder: URL, carrying: Bool, progress: ((Progress) -> Void)?
    ) async -> Result<String, AttachmentIntake.Refusal> {
        let types = provider.registeredContentTypes
        let type = types.first { $0.conforms(to: .movie) } ?? types.first { !$0.conforms(to: .url) } ?? types.first ?? .data
        let cap = carrying ? AttachmentIntake.carryCap : AttachmentIntake.byteCap
        let suggested = provider.suggestedName
        return await withCheckedContinuation { continuation in
            let fetching = provider.loadFileRepresentation(for: type, openInPlace: false) { url, _, _ in
                guard let url else {
                    continuation.resume(returning: .failure(unreadableFile(suggested)))
                    return
                }
                let name = filename(suggested: suggested, url: url, type: type)
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                guard size <= cap else {
                    let refusal = !carrying && type.conforms(to: .movie)
                        ? AttachmentIntake.needsNewerServer(name) : AttachmentIntake.oversize(name, bytes: size)
                    continuation.resume(returning: .failure(refusal))
                    return
                }
                let target = folder.appendingPathComponent(name)
                do {
                    try FileManager.default.createDirectory(
                        at: folder, withIntermediateDirectories: true)
                    if (try? FileManager.default.moveItem(at: url, to: target)) == nil {
                        try FileManager.default.copyItem(at: url, to: target)
                    }
                    continuation.resume(returning: .success(target.path))
                } catch {
                    continuation.resume(returning: .failure(unreadableFile(name)))
                }
            }
            progress?(fetching)
        }
    }

    private static func unreadableFile(_ name: String?) -> AttachmentIntake.Refusal {
        AttachmentIntake.Refusal(
            message: name.map { String(localized: "Couldn't read \($0).") }
                ?? String(localized: "A file on the clipboard couldn't be read."))
    }

    static func filename(suggested: String?, url: URL, type: UTType) -> String {
        HandoffDrop.filename(suggested: suggested, url: url, type: type)
    }

    /// A picture that came with files goes out as a file beside them, so one paste is one kind.
    private static func write(_ image: ClipboardImage, into folder: URL) -> String? {
        let ext = ImageBytes.kind(of: image.data).ext
        let stem = image.name.map { ($0 as NSString).deletingPathExtension } ?? "picture"
        let target = folder.appendingPathComponent("\(stem.isEmpty ? "picture" : stem).\(ext)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try image.data.write(to: target)
            return target.path
        } catch {
            return nil
        }
    }
}
