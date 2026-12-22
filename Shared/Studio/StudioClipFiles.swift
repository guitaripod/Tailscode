import Foundation
import MidgarCore
import TailscodeCore

/// Clips brought here to be handed on: to the photo library, a save panel, a share sheet, a drag.
///
/// The bytes are always the file the renderer wrote, so what somebody keeps is the render rather than a
/// re-encode of the frames a preview happened to decode. They go straight to disk, because a clip is tens
/// of megabytes, and two asks for one that is still coming wait for the same download. Each is kept for a
/// while, so a clip saved and then sent on crosses the network once; the machine still has every one of
/// them, so what is kept here is held inside bounds.
@MainActor
enum StudioClipFiles {
    nonisolated private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("tailscode-clips", isDirectory: true)
    private static var coming: [String: Task<URL, any Error>] = [:]

    nonisolated static func prune() {
        CacheDiet.prune(folder, keep: StudioPlatform.clipDays * 86_400, cap: StudioPlatform.clipBytes)
    }

    /// The clip's own words and seed, with enough of its job to tell it from another of the same.
    private static func place(for entry: ForgeEntry) -> URL {
        let name = entry.fileName as NSString
        return folder.appendingPathComponent(
            "\(name.deletingPathExtension)-\(entry.id.suffix(6)).\(name.pathExtension)")
    }

    static func holds(_ entry: ForgeEntry) -> Bool {
        FileManager.default.fileExists(atPath: place(for: entry).path)
    }

    static func file(of entry: ForgeEntry, from endpoint: ForgeEndpoint) async throws -> URL {
        let place = place(for: entry)
        if holds(entry) {
            CacheDiet.touch(place)
            return place
        }
        if let coming = coming[entry.id] { return try await coming.value }
        guard let source = entry.asset?.url(on: endpoint) else {
            throw ForgeFailure.unreachable(endpoint.host)
        }
        let bringing = Task {
            try await bring(source, to: place, host: endpoint.host)
            return place
        }
        coming[entry.id] = bringing
        defer { coming[entry.id] = nil }
        return try await bringing.value
    }

    nonisolated private static func bring(_ source: URL, to place: URL, host: String) async throws {
        let received: URL
        let response: URLResponse
        do {
            (received, response) = try await URLSession.shared.download(
                for: URLRequest(url: source, timeoutInterval: 120))
        } catch {
            throw ForgeFailure.unreachable(host)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status == 404 || status == 410 { throw ForgeFailure.missingFile(host) }
        guard status < 400 else { throw ForgeFailure.unreachable(host) }
        if (try? received.resourceValues(forKeys: [.fileSizeKey]))?.fileSize == 0 {
            throw ForgeFailure.missingFile(host)
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: received, to: place)
        } catch {
            MidgarLog.error("could not keep \(place.lastPathComponent): \(error)", category: .ui)
            throw ForgeFailure.unreachable(host)
        }
    }
}
