import Foundation
import MidgarCore

/// Everything one share holds, taken into a drop. The items load side by side, since each is a
/// round trip to the app that shared it, and keep the order they were picked in.
///
/// An item provider is safe to load from any thread, which its type does not say.
struct ShareParcel: @unchecked Sendable {
    enum Outcome: Sendable {
        case unreachable
        case empty
        case dropped(id: String)
    }

    private static let sideBySide = 4
    private static let arrivals = "arriving"

    let providers: [NSItemProvider]

    func take() async -> Outcome {
        guard let drop = HandoffDrop.begin() else {
            MidgarLog.error("share: the app group is not reachable", category: .lifecycle)
            return .unreachable
        }
        return await fill(drop.folder) ? .dropped(id: drop.id) : .empty
    }

    /// Whether anything was taken; a drop nothing went into is removed.
    func fill(_ drop: URL) async -> Bool {
        let arriving = drop.appendingPathComponent(Self.arrivals, isDirectory: true)
        let taken = await load(into: arriving)
        var words: [String] = []
        var left: [HandoffDrop.Left] = []
        for item in taken {
            switch item {
            case .words(let text): words.append(text)
            case .left(let name, let bytes): left.append(HandoffDrop.Left(name: name, bytes: bytes))
            case .file, .nothing: continue
            }
        }
        let copied = Self.settle(
            arriving, count: providers.count,
            into: drop.appendingPathComponent(HandoffDrop.filesFolder, isDirectory: true))
        let text = words.joined(separator: "\n\n")
        if !text.isEmpty {
            try? Data(text.utf8).write(to: drop.appendingPathComponent(HandoffDrop.wordsFile))
        }
        if !left.isEmpty, let data = try? JSONEncoder().encode(left) {
            try? data.write(to: drop.appendingPathComponent(HandoffDrop.leftFile))
        }
        MidgarLog.info(
            "share: dropped \(copied) files, \(left.count) left, words \(!text.isEmpty)",
            category: .lifecycle)
        guard copied > 0 || !text.isEmpty || !left.isEmpty else {
            try? FileManager.default.removeItem(at: drop)
            return false
        }
        return true
    }

    private func load(into arriving: URL) async -> [ShareReading.Outcome] {
        await withTaskGroup(of: (Int, ShareReading.Outcome).self) { group in
            var taken = [ShareReading.Outcome](repeating: .nothing, count: providers.count)
            var next = 0
            func startNext() {
                guard next < providers.count else { return }
                let place = next
                next += 1
                group.addTask {
                    let folder = Self.folder(for: place, in: arriving)
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    return (place, await ShareReading.take(providers[place], into: folder))
                }
            }
            for _ in 0..<Self.sideBySide { startNext() }
            while let (place, outcome) = await group.next() {
                taken[place] = outcome
                startNext()
            }
            return taken
        }
    }

    private static func folder(for place: Int, in arriving: URL) -> URL {
        arriving.appendingPathComponent("\(place)", isDirectory: true)
    }

    /// Moves what arrived beside each other under names that do not collide, dated one after another
    /// in the order they were picked, which is the order the app reads a drop in.
    static func settle(_ arriving: URL, count: Int, into files: URL, now: Date = Date()) -> Int {
        let manager = FileManager.default
        var settled = 0
        for place in 0..<count {
            let arrived = (try? manager.contentsOfDirectory(
                at: folder(for: place, in: arriving), includingPropertiesForKeys: nil)) ?? []
            for file in arrived {
                let target = HandoffDrop.unique(file.lastPathComponent, in: files)
                guard (try? manager.moveItem(at: file, to: target)) != nil else { continue }
                try? manager.setAttributes(
                    [.creationDate: now.addingTimeInterval(TimeInterval(place))], ofItemAtPath: target.path)
                settled += 1
            }
        }
        try? manager.removeItem(at: arriving)
        return settled
    }
}
