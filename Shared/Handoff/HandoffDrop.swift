import Foundation
import UniformTypeIdentifiers

/// One handing-over from another app, as the share extension leaves it for the app: a folder in
/// the app group holding the files as they were shared, the words beside them, and the files left
/// behind for their size. The folder's name is the drop's id, and `tailscode://handoff/<id>` opens
/// the app on it. A drop nobody opened is still there the next time the app comes forward, so a
/// share the system did not let the extension open the app for is never lost.
enum HandoffDrop {
    static let appGroup = "group.com.guitaripod.tailscode"
    static let host = "handoff"
    static let wordsFile = "words.txt"
    static let leftFile = "left.json"
    static let filesFolder = "files"
    /// What one attachment may weigh, the most the app's intake carries (`AttachmentIntake.carryCap`).
    /// The extension links no Core, so it is restated here to spare taking a film nobody can send;
    /// the app reads every file through Core's intake again, which refuses by what the chosen server
    /// takes.
    static let byteCap = 4 << 30
    /// Past this a drop is not something the person is still waiting on.
    static let freshness: TimeInterval = 15 * 60

    /// A file the extension did not copy because it is past the cap, named with its size.
    struct Left: Codable, Sendable, Equatable {
        let name: String
        let bytes: Int
    }

    static func root() -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("Handoff", isDirectory: true)
    }

    static func link(for id: String) -> URL? {
        URL(string: "tailscode://\(host)/\(id)")
    }

    /// The drop a `tailscode://handoff/<id>` link names, refusing anything that is not one plain
    /// folder name, so a link can never point the app at a path of its choosing.
    static func folder(forLink url: URL) -> URL? {
        guard url.scheme == "tailscode", url.host() == host else { return nil }
        let id = url.lastPathComponent
        guard UUID(uuidString: id) != nil, let root = root() else { return nil }
        return root.appendingPathComponent(id, isDirectory: true)
    }

    /// Drops the app has not opened yet, newest first, and ones gone stale removed.
    static func waiting(now: Date = Date()) -> [URL] {
        guard let root = root(),
            let entries = try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles])
        else { return [] }
        var fresh: [(URL, Date)] = []
        for entry in entries {
            let made = (try? entry.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if now.timeIntervalSince(made) > freshness {
                try? FileManager.default.removeItem(at: entry)
            } else {
                fresh.append((entry, made))
            }
        }
        return fresh.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// A new, empty drop for the extension to fill.
    static func begin() -> (id: String, folder: URL)? {
        guard let root = root() else { return nil }
        let id = UUID().uuidString
        let folder = root.appendingPathComponent(id, isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: folder.appendingPathComponent(filesFolder, isDirectory: true),
                withIntermediateDirectories: true)
            return (id, folder)
        } catch {
            return nil
        }
    }

    /// A name that does not collide with one already in the folder: `notes.txt`, `notes 2.txt`.
    static func unique(_ name: String, in folder: URL) -> URL {
        let clean = name.replacingOccurrences(of: "/", with: "-")
        var candidate = folder.appendingPathComponent(clean)
        let stem = (clean as NSString).deletingPathExtension
        let ext = (clean as NSString).pathExtension
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let next = ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)"
            candidate = folder.appendingPathComponent(next)
            number += 1
        }
        return candidate
    }

    /// The name a file goes out under: the one it was shared or copied with, which a provider
    /// hands over without its extension, given the one its type calls for.
    static func filename(suggested: String?, url: URL, type: UTType) -> String {
        let given = suggested?.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = (given?.isEmpty == false ? given : nil) ?? url.deletingPathExtension().lastPathComponent
        let safe = base.replacingOccurrences(of: "/", with: "-")
        guard (safe as NSString).pathExtension.isEmpty else { return safe }
        let ext = url.pathExtension.isEmpty ? type.preferredFilenameExtension : url.pathExtension
        return ext.map { "\(safe).\($0)" } ?? safe
    }

    /// What a drop holds, read back by the app.
    struct Contents: Sendable {
        let files: [URL]
        let words: String?
        let left: [Left]
    }

    static func read(_ folder: URL) -> Contents {
        let manager = FileManager.default
        let files =
            (try? manager.contentsOfDirectory(
                at: folder.appendingPathComponent(filesFolder, isDirectory: true),
                includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles]))?
            .sorted { first, second in
                let one = (try? first.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
                let two = (try? second.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
                return one == two ? first.lastPathComponent < second.lastPathComponent : one < two
            } ?? []
        let words = (try? String(contentsOf: folder.appendingPathComponent(wordsFile), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let left = (try? Data(contentsOf: folder.appendingPathComponent(leftFile)))
            .flatMap { try? JSONDecoder().decode([Left].self, from: $0) } ?? []
        return Contents(files: files, words: words?.isEmpty == false ? words : nil, left: left)
    }
}
