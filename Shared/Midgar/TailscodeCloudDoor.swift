import DeviceCheck
import Foundation
import ImageIO
import MidgarCore
import TailscodeCore
import UniformTypeIdentifiers

/// Who is asking the server for a cloud picture, on which device, and the pictures it may start from, made
/// ready to leave.
struct TailscodeCloudDoor: CloudDoor {
    let base = MidgarHTTPConfiguration.defaultBaseURL.appendingPathComponent("v1/intelligence")

    private let identity: MidgarIdentity
    private let configuration: MidgarHTTPConfiguration

    init(identity: MidgarIdentity, configuration: MidgarHTTPConfiguration) {
        self.identity = identity
        self.configuration = configuration
    }

    func headers(renewed: Bool) async throws -> [String: String] {
        if renewed { await identity.invalidateAccessToken() }
        var headers = ["X-App-ID": configuration.appID, "User-Agent": configuration.userAgent]
        headers["Authorization"] = "Bearer \(try await token())"
        if await configuration.testInstall() == true { headers["X-Midgar-Test"] = "1" }
        return headers
    }

    /// A Midgar ID that cannot be had without a network is a request that never left, and any other is a
    /// refusal that usually passes.
    private func token() async throws -> String {
        do {
            return try await identity.accessToken()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            switch error as? MidgarHTTPError {
            case .offline, .timeout: throw URLError(.notConnectedToInternet)
            default:
                MidgarLog.info("cloud: no Midgar ID to ask with: \(error)", category: .account)
                throw CloudRefusal(.account)
            }
        }
    }

    func device() async -> String? {
        guard DCDevice.current.isSupported else { return nil }
        return try? await DCDevice.current.generateToken().base64EncodedString()
    }

    func attachment(at path: String) async -> CloudAttachment? { CloudPictureFile.leaving(path) }

    func marked(_ data: Data) async -> Data { CloudPictureFile.marked(data) }
}

/// What is done to a picture on its way out and on its way in.
enum CloudPictureFile {
    /// What one attached picture may weigh, so that as many as the models read fit in one request.
    private static let weight = 1_450_000

    /// Scaled to what the models read and drawn anew, so that where and when it was taken stay here.
    /// Transparency is kept where there is any.
    static func leaving(_ path: String) -> CloudAttachment? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        for side in [CloudLimits.side, 1_536, 1_152, 768] {
            guard let image = drawn(source, side: side) else { return nil }
            if isClear(image) {
                if let data = encoded(image, as: .png), data.count <= weight {
                    return CloudAttachment(mime: "image/png", data: data)
                }
                continue
            }
            for quality in [0.92, 0.8] {
                if let data = encoded(image, as: .jpeg, quality: quality), data.count <= weight {
                    return CloudAttachment(mime: "image/jpeg", data: data)
                }
            }
        }
        return nil
    }

    private static func drawn(_ source: CGImageSource, side: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side,
            ] as CFDictionary)
    }

    /// Whether anything can be seen through it. Most files with room for transparency have none, a screenshot
    /// among them, and those leave as the smaller kind.
    private static func isClear(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        let side = 48
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        return pixels.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return true }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return stride(from: 3, to: bytes.count, by: 4).contains { bytes[$0] < 250 }
        }
    }

    private static func encoded(_ image: CGImage, as type: UTType, quality: Double? = nil) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            return nil
        }
        let options = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary }
        CGImageDestinationAddImage(destination, image, options)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    private static let madeByModel = "http://cv.iptc.org/newscodes/digitalsourcetype/trainedAlgorithmicMedia"

    /// The same file with a note in it that a model made it, in the field every photo library reads. The pixels
    /// are not touched, and a file that already carries its maker's content credentials is left as it came,
    /// because writing into it would break them.
    static func marked(_ data: Data) -> Data {
        guard data.range(of: Data("c2pa".utf8)) == nil,
            let source = CGImageSourceCreateWithData(data as CFData, nil), let type = CGImageSourceGetType(source)
        else { return data }
        let marked = NSMutableData()
        let note = CGImageMetadataCreateMutable()
        guard let destination = CGImageDestinationCreateWithData(marked, type, 1, nil),
            CGImageMetadataSetValueMatchingImageProperty(
                note, kCGImagePropertyIPTCDictionary, kCGImagePropertyIPTCExtDigitalSourceType, madeByModel as CFString)
        else { return data }
        let options =
            [kCGImageDestinationMetadata: note, kCGImageDestinationMergeMetadata: true] as CFDictionary
        var failure: Unmanaged<CFError>?
        guard CGImageDestinationCopyImageSource(destination, source, options, &failure) else {
            MidgarLog.info(
                "cloud: a picture could not be marked: \(failure.map { "\($0.takeRetainedValue())" } ?? "no reason")",
                category: .ui)
            return data
        }
        return marked as Data
    }
}
