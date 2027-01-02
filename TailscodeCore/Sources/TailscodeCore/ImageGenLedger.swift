import Foundation

/// What the Studio writes down so that closing it loses nothing: the renders still out, the words
/// half written, how long the machine takes, and which pictures were put out of sight.
///
/// Small files in the app's own support folder rather than entries among its settings. A render
/// moves several times while it runs, and on Linux every settings write encodes the whole file.
public struct ImageGenLedger: Sendable {
    public enum Page: String, Sendable, CaseIterable {
        case jobs
        case draft
        case clock
        case hidden
        /// What the cloud made: its pictures are on this device and nowhere else, and so is what they
        /// were made from.
        case cloud
        /// The same for what the device painted itself.
        case device
    }

    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    nonisolated(unsafe) private static var elsewhere: URL?

    /// Keeps everything in another folder, said before anything has been read. A self-test or a demo
    /// must neither pick up what somebody is really waiting for nor write over it.
    public static func keep(in folder: URL) { elsewhere = folder }

    public static let shared: ImageGenLedger = {
        if let elsewhere { return ImageGenLedger(folder: elsewhere) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        return ImageGenLedger(
            folder: base.appendingPathComponent("Tailscode", isDirectory: true)
                .appendingPathComponent("studio", isDirectory: true))
    }()

    private func url(_ page: Page) -> URL {
        folder.appendingPathComponent(page.rawValue + ".json")
    }

    public func read<Value: Decodable>(_ page: Page, as type: Value.Type = Value.self) -> Value? {
        guard let data = FileManager.default.contents(atPath: url(page).path) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Writes one page whole, or takes it away when there is nothing left to say.
    public func write<Value: Encodable>(_ value: Value?, on page: Page) {
        guard let value, let data = try? JSONEncoder().encode(value) else {
            try? FileManager.default.removeItem(at: url(page))
            return
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: url(page), options: .atomic)
    }
}
