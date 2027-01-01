import CodingAgentKit
import ImageIO
import TailscodeCore
import UIKit

/// The pictures of the document that is open, each fetched once and held while the reader stands.
@MainActor
final class DocumentPictures {
    private let place: DocumentPlace
    private let held = NSCache<NSString, UIImage>()
    private var refused = Set<String>()
    private static let most = 96 << 20
    private nonisolated static let longest = 2400

    init(_ place: DocumentPlace) {
        self.place = place
        held.totalCostLimit = Self.most
    }

    func isMissing(_ source: String) -> Bool { refused.contains(source) }

    func image(_ source: String) -> UIImage? { held.object(forKey: source as NSString) }

    func fetch(_ source: String) async -> UIImage? {
        if let image = image(source) { return image }
        guard !refused.contains(source), let data = await bytes(source),
            let image = await Task.detached(priority: .userInitiated, operation: { Self.decoded(data) }).value
        else {
            if !Task.isCancelled { refused.insert(source) }
            return nil
        }
        let pixels = image.size.width * image.scale * image.size.height * image.scale
        held.setObject(image, forKey: source as NSString, cost: Int(pixels * 4))
        return image
    }

    /// Tries again the pictures that were not there, for a file that was written since.
    func forgive() { refused.removeAll() }

    private func bytes(_ source: String) async -> Data? {
        if source.hasPrefix("data:"), let comma = source.firstIndex(of: ","), source[..<comma].hasSuffix(";base64") {
            return Data(base64Encoded: String(source[source.index(after: comma)...]), options: .ignoreUnknownCharacters)
        }
        switch DocumentLink.of(source, in: place.path) {
        case .web(let url)?:
            guard url.scheme == "https" || url.scheme == "http" else { return nil }
            return try? await WebPictureFetcher.shared.data(at: url.absoluteString)
        case .file(let path)?: return try? await place.bytes(path)
        default: return nil
        }
    }

    private nonisolated static func decoded(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: longest,
                ] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image, scale: 2, orientation: .up)
    }
}
