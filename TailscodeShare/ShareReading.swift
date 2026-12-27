import Foundation
import UniformTypeIdentifiers

/// What one shared item is, and taking it into a drop. A web page is its address and a selection
/// of text is its words; anything else — a photo, a file from Files, a PDF a viewer hands over — is
/// copied as the file it is, a picture in a format a model reads when the item offers one.
enum ShareReading {
    enum Outcome {
        case words(String)
        case file
        case left(name: String, bytes: Int)
        case nothing
    }

    private static let readablePictures: [UTType] = [.png, .jpeg, .gif, .webP]

    @MainActor
    static func take(_ provider: NSItemProvider, into folder: URL) async -> Outcome {
        let types = provider.registeredContentTypes
        let isFile =
            types.contains { $0.conforms(to: .fileURL) }
            || types.contains { $0.conforms(to: .image) || $0.conforms(to: .audiovisualContent) }
            || !types.contains { $0.conforms(to: .text) || $0.conforms(to: .url) }
        if !isFile {
            if types.contains(where: { $0.conforms(to: .plainText) }),
                let text = await words(from: provider), !text.isEmpty
            {
                return .words(text)
            }
            if types.contains(where: { $0.conforms(to: .url) }),
                let address = await address(from: provider)
            {
                return .words(address)
            }
            return .nothing
        }
        let type =
            types.first { type in readablePictures.contains { type.conforms(to: $0) } }
            ?? types.first { !$0.conforms(to: .url) && $0.conforms(to: .data) }
            ?? types.first { !$0.conforms(to: .url) }
            ?? .data
        return await file(from: provider, type: type, into: folder)
    }

    @MainActor
    private static func words(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: String.self) { value, _ in
                continuation.resume(returning: value)
            }
        }
    }

    @MainActor
    private static func address(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { value, _ in
                continuation.resume(returning: value?.absoluteString)
            }
        }
    }

    @MainActor
    private static func file(from provider: NSItemProvider, type: UTType, into folder: URL) async -> Outcome {
        let suggested = provider.suggestedName
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(for: type, openInPlace: false) { url, _, _ in
                guard let url else { return continuation.resume(returning: .nothing) }
                let name = HandoffDrop.filename(suggested: suggested, url: url, type: type)
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                guard size <= HandoffDrop.byteCap else {
                    return continuation.resume(returning: .left(name: name, bytes: size))
                }
                let target = HandoffDrop.unique(name, in: folder)
                guard
                    (try? FileManager.default.moveItem(at: url, to: target)) != nil
                        || (try? FileManager.default.copyItem(at: url, to: target)) != nil
                else {
                    return continuation.resume(returning: .nothing)
                }
                continuation.resume(returning: .file)
            }
        }
    }
}
