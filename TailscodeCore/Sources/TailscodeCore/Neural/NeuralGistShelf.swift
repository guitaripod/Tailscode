import Foundation

/// The tellings of long turns, kept in Caches so a launch does not start one over. A turn of a
/// thousand steps is read a stretch at a time, and a phone lets go of an app many times while such
/// a turn runs: without this every return would read the turn from its first step again.
///
/// One small file a turn, holding the stages' words and nothing of the transcript they were read
/// from. A telling is given back only to the turn it was made of, which the id of the last step it
/// read says; anything else on file is as good as nothing. `ImageGenUpkeep` keeps the folder inside
/// its bounds for as long as the app runs.
public struct NeuralGistShelf: Sendable {
    public static let standard = NeuralGistShelf(
        folder: (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("Tailscode", isDirectory: true)
            .appendingPathComponent("tellings", isDirectory: true))

    static let keep: TimeInterval = 14 * 86_400
    static let cap = 1 << 20

    private struct Kept: Codable {
        let key: String
        let lastStep: String
        let gist: NeuralGist
    }

    private let folder: URL

    public init(folder: URL) { self.folder = folder }

    private func file(_ key: String) -> URL {
        folder.appendingPathComponent(CleanDigest.hex(of: key) + ".json")
    }

    /// The telling on file for a turn as it stands now, or nil when there is none or its steps are
    /// no longer the ones it was made of.
    func telling(for key: String, steps: [NeuralStep]) -> NeuralGist? {
        let file = file(key)
        guard let data = try? Data(contentsOf: file),
            let kept = try? JSONDecoder().decode(Kept.self, from: data), kept.key == key,
            kept.gist.stepCount >= 1, kept.gist.stepCount <= steps.count,
            steps[kept.gist.stepCount - 1].id == kept.lastStep
        else { return nil }
        CacheDiet.used(file)
        return kept.gist
    }

    func keep(_ gist: NeuralGist, for key: String, lastStep: String) {
        guard let data = try? JSONEncoder().encode(Kept(key: key, lastStep: lastStep, gist: gist)) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Lets go of every telling: the model that wrote them is no longer the person's.
    func clear() { try? FileManager.default.removeItem(at: folder) }

    public func prune(now: Date = Date()) {
        CacheDiet.prune(folder, keep: Self.keep, cap: Self.cap, now: now)
    }
}
