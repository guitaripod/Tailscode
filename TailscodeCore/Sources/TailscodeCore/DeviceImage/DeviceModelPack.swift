import Foundation

/// The model as it travels to a device: its weights once, and for every chip the little that is that chip's own.
///
/// `scripts/device-image/pack.sh` puts it together and Apple hosts it. On the device it becomes a folder a part can
/// be opened from, with the weights shared with the pack rather than copied wherever the disk can do that.
public enum DeviceModelPack {
    /// What the pack is called where it is hosted, and the folder everything in it is under.
    public static let id = "klein-4b"
    /// About how many bytes come, until whoever brings them says.
    public static let size = 3_586_362_230
    /// How much it takes on the device.
    public static let room = 4_114_000_000
    /// The file of a part that holds its weights. In the pack it stands empty where they belong.
    static let weightsFile = "resources.bin"

    public enum Failure: Error, Equatable {
        /// The pack has nothing for this chip.
        case chip(String)
        case missing(String)
    }

    /// Makes the model for one chip out of a pack, and puts it in its place only once it is whole.
    ///
    /// - Parameters:
    ///   - pack: the pack's own folder.
    ///   - place: where the model is opened from. What stood there before is replaced.
    public static func unpack(_ pack: URL, for chip: String, to place: URL) throws {
        let files = FileManager.default
        let own = pack.appendingPathComponent("chips/\(chip)", isDirectory: true)
        guard files.fileExists(atPath: own.path) else { throw Failure.chip(chip) }
        let arriving = Self.arriving(beside: place)
        try? files.removeItem(at: arriving)
        try files.createDirectory(at: arriving, withIntermediateDirectories: true)
        do {
            for part in try files.contentsOfDirectory(at: own, includingPropertiesForKeys: nil) {
                let whole = arriving.appendingPathComponent(part.lastPathComponent, isDirectory: true)
                try files.copyItem(at: part, to: whole)
                try putWeights(of: part.deletingPathExtension().lastPathComponent, from: pack, into: whole)
            }
            let words = "words.bin"
            try bring(pack.appendingPathComponent(words), to: arriving.appendingPathComponent(words))
            try? files.removeItem(at: place)
            try files.moveItem(at: arriving, to: place)
        } catch {
            try? files.removeItem(at: arriving)
            throw error
        }
    }

    /// Lets go of a model that was being put together when the app was ended.
    public static func sweep(beside place: URL) {
        try? FileManager.default.removeItem(at: arriving(beside: place))
    }

    private static func arriving(beside place: URL) -> URL {
        place.deletingLastPathComponent().appendingPathComponent("arriving", isDirectory: true)
    }

    private static func putWeights(of part: String, from pack: URL, into whole: URL) throws {
        let weights = pack.appendingPathComponent("weights/\(part).bin")
        let found = FileManager.default.enumerator(at: whole, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.first { $0.lastPathComponent == weightsFile }
        guard let empty = found else { throw Failure.missing("\(part)/\(weightsFile)") }
        try FileManager.default.removeItem(at: empty)
        try bring(weights, to: empty)
    }

    private static func bring(_ file: URL, to place: URL) throws {
        guard FileManager.default.fileExists(atPath: file.path) else { throw Failure.missing(file.lastPathComponent) }
        try FileManager.default.copyItem(at: file, to: place)
    }
}

/// Who brings the pack to the device.
public protocol DeviceModelCourier: Sendable {
    /// Brings the pack and answers with its folder, which is there until ``letGo()``. It may be asked again for one
    /// that is already on its way, or here. It throws `CancellationError` when it was called off.
    ///
    /// - Parameter progress: how much of it came, from 0 to 1, and how many bytes come in all.
    func bring(progress: @escaping @Sendable (Double, Int?) -> Void) async throws -> URL
    /// The model was made out of it, or is not wanted any more.
    func letGo() async
}
