import Foundation

/// The pictures this device alone has, because the cloud made them or the device itself did: the files in a
/// folder nothing clears, and a page beside them that says what each was made from.
///
/// The page is written before the cloud's server is told that it may delete its copy, and a file the page has
/// lost sight of is still a picture on the shelf.
public struct PictureVault: Sendable {
    public static var cloud: PictureVault {
        PictureVault(.cloud, folder: ImageGenFiles.cloud, ledger: .shared)
    }

    public static var device: PictureVault {
        PictureVault(.device, folder: ImageGenFiles.device, ledger: .shared)
    }

    /// The one that keeps what this painter made, or nil for a computer, which keeps its own.
    public static func of(_ source: PaintSource) -> PictureVault? {
        switch source {
        case .machine: return nil
        case .device: return .device
        case .cloud: return .cloud
        }
    }

    /// Everything only this device has, the newest first.
    public static var everything: [ImageGenPicture] {
        (cloud.pictures + device.pictures).sorted { $0.madeAt > $1.madeAt }
    }

    private static let pen = NSLock()

    private let source: PaintSource
    private let folder: URL
    private let ledger: ImageGenLedger

    public init(_ source: PaintSource, folder: URL, ledger: ImageGenLedger) {
        self.source = source
        self.folder = folder
        self.ledger = ledger
    }

    /// Everything still here, the newest first.
    public var pictures: [ImageGenPicture] {
        let files = Set(
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") })
        guard !files.isEmpty else { return [] }
        let known = page.filter { files.contains($0.name) }.map { $0.moved(to: path(of: $0.name)) }
        let unknown = files.subtracting(known.map(\.name)).compactMap(found)
        return (known + unknown).sorted { $0.madeAt > $1.madeAt }
    }

    private var title: ImageGenLedger.Page { source == .device ? .device : .cloud }

    private var page: [ImageGenPicture] { ledger.read(title) ?? [] }

    private func path(of name: String) -> String { folder.appendingPathComponent(name).path }

    /// A picture whose line is missing, told by its file alone.
    private func found(_ name: String) -> ImageGenPicture? {
        guard ["jpg", "png"].contains((name as NSString).pathExtension.lowercased()) else { return nil }
        let written = (try? FileManager.default.attributesOfItem(atPath: path(of: name)))?[.modificationDate] as? Date
        let tile = Self.tile((name as NSString).deletingPathExtension)
        let isCloud = source == .cloud
        return ImageGenPicture(
            path: path(of: name), prompt: "", engine: .quality, mode: .generate, aspect: .square, seconds: 0, seed: 0,
            madeAt: written ?? .distantPast,
            machine: (isCloud ? ImageGenEndpoint.cloud : DeviceImageGen.endpoint).address,
            cloud: isCloud ? CloudMade(tile: tile, maker: "", model: "", size: .oneK, counted: 1) : nil, tile: tile)
    }

    /// The name a job's tile has, for the file its picture is written to.
    static func tile(_ stem: String) -> String { ImageGenLibraryItem(filename: stem + "_00001_.png").id }

    /// Writes a finished picture under the name of its job, in the format it came in.
    func write(_ data: Data, prefix: String) -> String? {
        let url = folder.appendingPathComponent(prefix + "." + PictureHead.suffix(data))
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url.path
    }

    func keep(_ picture: ImageGenPicture) {
        Self.pen.withLock {
            ledger.write([picture] + page.filter { $0.name != picture.name }, on: title)
        }
    }

    /// Deletes one for good. What somebody else painted is left alone.
    public func delete(_ picture: ImageGenPicture) {
        guard picture.source == source else { return }
        Self.pen.withLock {
            try? FileManager.default.removeItem(atPath: path(of: picture.name))
            let left = page.filter { $0.name != picture.name }
            ledger.write(left.isEmpty ? nil : left, on: title)
        }
    }
}
