import Foundation
import Synchronization

/// The device's own painter: FLUX.2 [klein] 4B run through Core AI on the phone itself, with no
/// server, no network and no account.
///
/// It is one more painter in the Studio's list (``PaintSource``) rather than a screen of its own, so a
/// picture is saved, changed and carried to another painter like any other. It is never among the servers:
/// no price counts it, nothing asks it for an update and no address leads to it. What it paints is in
/// ``PictureVault/device`` and nowhere else.
public enum DeviceImageGen {
    /// The scheme of an address no request can be made to, which tells it from a machine wherever
    /// only its endpoint is at hand.
    static let scheme = "on-device"
    /// The model the lane paints with, and the folder its parts are kept in.
    public static let modelID = "flux-2-klein-4b"
    /// How often the model goes over a picture. It was distilled to four, and with fewer it loses count
    /// of what it was asked for.
    public static let steps = 4
    /// The width and height of what it paints.
    public static let side = 512
    /// How many pictures one can start from.
    public static let referenceLimit = 1
    /// The model, as somebody reads it.
    public static let modelName = "FLUX.2 Klein"

    /// The device as a sentence names it ("this iPhone").
    public static var name: String { DeviceChatWords.device }
    /// The same at the head of a line ("This iPhone").
    public static var title: String { name.prefix(1).uppercased() + name.dropFirst() }
    /// The mark it wears beside a computer and the cloud.
    public static var symbol: String { mark.withLock { $0 } }

    private static let mark = Mutex("iphone")

    public static func setSymbol(_ symbol: String) { mark.withLock { $0 = symbol } }

    /// The one door the lane answers on.
    public static let endpoint = ImageGenEndpoint(address: "\(scheme)://localhost")

    /// The chips the model is compiled for (`AIModel.deviceArchitectureName`), which all read the same weights: M5,
    /// A19 Pro and A20 Pro. They are the ones `scripts/device-image/pack.sh` packs.
    public static let chips: Set<String> = ["h17g", "h18p", "h19p"]

    /// The memory a device is sold with for the lane to be offered, in gigabytes. A debug build may
    /// lower it to measure a smaller one.
    static var memoryFloor: Int {
        #if DEBUG
            if let raw = ProcessInfo.processInfo.environment["TAILSCODE_DEVICE_IMAGE_GB"], let floor = Int(raw) {
                return floor
            }
        #endif
        return 12
    }

    /// Whether there is memory enough. A device sold with twelve gigabytes says it has 12.4 billion bytes, which
    /// is less than twelve times 1,024³.
    static func hasMemory(_ memory: UInt64) -> Bool { memory >= UInt64(memoryFloor) * 1_000_000_000 }

    private static let place = Mutex<DeviceStanding?>(nil)

    /// Where this device stands as a painter, which its client files. Nil where the client has none.
    public static var standing: DeviceStanding? { place.withLock { $0 } }

    public static func setStanding(_ standing: DeviceStanding?) { place.withLock { $0 = standing } }

    /// Where the model's parts are kept on this device.
    public static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return (base ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("DeviceImage", isDirectory: true).appendingPathComponent(modelID, isDirectory: true)
    }
}

/// What paints the pictures this device makes itself.
public protocol DeviceImageEngine: Sendable {
    /// Whether everything it paints with is on this device.
    var isReady: Bool { get }
    /// Somebody is writing what to paint, so whatever takes long to open is opened now.
    func expect()
    /// Has the system prepare everything for this chip, which it does once, so that the first picture takes no
    /// longer than the next. `progress` runs from 0 to 1.
    func prepare(progress: @escaping @Sendable (Double) -> Void) async throws
    /// Closes everything, and has the system forget what it prepared, before the model is taken away.
    func forget() async
    /// Paints one job and answers with the file. It throws `CancellationError` when the picture was
    /// taken back, and when the app is behind others, where no app may use the chip's graphics: that
    /// picture waits for the app to come back.
    func paint(
        _ job: ImageGenJob, progress: @escaping @Sendable (ImageGenProgress) -> Void
    ) async throws -> Data
}

extension DeviceImageEngine {
    public func prepare(progress: @escaping @Sendable (Double) -> Void) async throws {}
    public func forget() async {}
}

/// Why a device picture could not be painted.
public enum DeviceImageError: Error, Equatable {
    case missingWeights
    case referenceUnreadable
    case noRoom
    case noStorage
    case appEnded
    case failed

    public var sentence: String {
        switch self {
        case .missingWeights: return Localized.text("The model that paints here is not on this device yet")
        case .referenceUnreadable: return Localized.text("The picture this starts from could not be read")
        case .noRoom: return Localized.text("The app has too little memory left to paint. Close it, open it again and try once more")
        case .noStorage: return Localized.text("There is no storage left here to keep the picture in. Free some and try again")
        case .appEnded: return Localized.text("The app was closed in the middle of this picture")
        case .failed: return Localized.text("The device could not paint this picture")
        }
    }
}
