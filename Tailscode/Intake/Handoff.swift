import MidgarCore
import TailscodeCore
import UIKit
import UniformTypeIdentifiers

/// Something another app handed Tailscode — shared from its share sheet, opened with Tailscode
/// from Files, or passed by a Shortcut — held in the app's own temporary folder until the person
/// says where it goes, and gone once it is placed or set aside.
struct Handoff: Sendable {
    let folder: URL
    let files: [URL]
    let words: String?
    let left: [HandoffDrop.Left]

    var isEmpty: Bool { files.isEmpty && words == nil && left.isEmpty }

    func release() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// One line that counts what arrived: a single file by its name, else how many pictures and
    /// how many other files.
    var headline: String {
        if files.count == 1, let only = files.first { return only.lastPathComponent }
        if files.isEmpty, let host = link?.host() {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        let kinds = files.map { UTType(filenameExtension: $0.pathExtension) }
        if kinds.allSatisfy({ $0?.conforms(to: .movie) == true }), !files.isEmpty {
            return Localized.text("%@ videos", "\(files.count)")
        }
        let pictures = kinds.filter { $0?.conforms(to: .image) == true }.count
        let others = files.count - pictures
        let pictureWords = pictures == 1 ? String(localized: "1 picture") : String(localized: "\(pictures) pictures")
        let fileWords = others == 1 ? String(localized: "1 file") : String(localized: "\(others) files")
        switch (pictures, others) {
        case (0, 0): return left.isEmpty ? String(localized: "Shared words") : String(localized: "Nothing small enough to send")
        case (_, 0): return pictureWords
        case (0, _): return fileWords
        default: return String(localized: "\(pictureWords) and \(fileWords)")
        }
    }

    /// The address, when a web page is all that was shared.
    var link: URL? {
        guard files.isEmpty, let words, !words.contains(where: \.isWhitespace), let url = URL(string: words),
            url.scheme == "https" || url.scheme == "http", url.host() != nil
        else { return nil }
        return url
    }

    /// The kind of a file that came alone, in the system's own words, and what the files weigh.
    var detail: String? {
        guard !files.isEmpty else { return nil }
        let bytes = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        let kind = files.count == 1 ? UTType(filenameExtension: files[0].pathExtension)?.localizedDescription : nil
        return [kind, size].compactMap { $0 }.joined(separator: " · ")
    }

    /// The colour of what arrived: its kind's when it is all of one, else the accent.
    var tint: UIColor {
        guard !files.isEmpty else { return left.isEmpty ? (link == nil ? .systemMint : .systemCyan) : Theme.Color.warning }
        let tints = Set(files.map { Self.tint(for: UTType(filenameExtension: $0.pathExtension)) })
        return tints.count == 1 ? tints.first ?? Theme.Color.accent : Theme.Color.accent
    }

    /// The mark for something that is not a file.
    var symbol: String {
        guard words != nil else { return "exclamationmark.triangle" }
        return link == nil ? "text.quote" : "safari"
    }

    /// What the one picture or clip that arrived can be taken to the Studio for, and nothing for several
    /// things, which are a message's to carry.
    var studioErrands: [StudioErrand] {
        guard files.count == 1, left.isEmpty, let mime = Self.mime(of: files[0]) else { return [] }
        return StudioErrand.offered(mime: mime)
    }

    static func mime(of file: URL) -> String? {
        UTType(filenameExtension: file.pathExtension)?.preferredMIMEType
    }

    /// What stays behind, by name: a file past the cap is said before the person picks a place,
    /// not discovered in the composer afterwards.
    var leftLine: String? {
        guard !left.isEmpty else { return nil }
        return left.map { AttachmentIntake.tooLarge($0.name, bytes: $0.bytes).message }
            .joined(separator: "\n")
    }

    static func tint(for type: UTType?) -> UIColor {
        guard let type else { return .systemGray }
        if type.conforms(to: .image) { return .systemBlue }
        if type.conforms(to: .movie) { return .systemPurple }
        if type.conforms(to: .audio) { return .systemPink }
        if type.conforms(to: .pdf) { return .systemRed }
        if type.conforms(to: .archive) { return .systemBrown }
        if type.conforms(to: .sourceCode) { return .systemIndigo }
        if type.conforms(to: .text) { return .systemTeal }
        return .systemGray
    }

    static func symbol(for type: UTType?) -> String {
        guard let type else { return "doc" }
        if type.conforms(to: .image) { return "photo" }
        if type.conforms(to: .movie) { return "film" }
        if type.conforms(to: .audio) { return "waveform" }
        if type.conforms(to: .pdf) { return "doc.richtext" }
        if type.conforms(to: .archive) { return "doc.zipper" }
        if type.conforms(to: .sourceCode) { return "chevron.left.forwardslash.chevron.right" }
        if type.conforms(to: .text) { return "doc.text" }
        return "doc"
    }

    /// The files as the composer takes them: each picture in a format a model reads and under the
    /// cap (`PhoneClipboard.sendable`), each file left behind for its size said by name.
    func holding() async -> PhoneClipboard.Holding {
        let paths = await PhoneClipboard.sendable(files)
        let notices = left.map { AttachmentIntake.tooLarge($0.name, bytes: $0.bytes).message }
        return PhoneClipboard.Holding(
            offer: ClipboardOffer(paths: paths.map(\.path), images: []), notices: notices,
            folder: folder)
    }
}

/// Every way something reaches the app from outside it, turned into one `Handoff` in a folder the
/// app owns: a share extension's drop is moved out of the app group, a file opened with Tailscode
/// is copied while its access lasts, a Shortcut's files are written down.
enum HandoffIntake {
    private static func newFolder() -> URL? {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Handoff", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        } catch {
            return nil
        }
    }

    /// A drop the share extension left in the app group, taken out of it so the group only ever
    /// holds what nobody has opened yet.
    static func take(drop: URL) -> Handoff? {
        guard FileManager.default.fileExists(atPath: drop.path), let folder = newFolder() else {
            return nil
        }
        let moved = folder.appendingPathComponent("drop", isDirectory: true)
        do {
            try FileManager.default.moveItem(at: drop, to: moved)
        } catch {
            MidgarLog.error("handoff: could not take a drop: \(error)", category: .lifecycle)
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        let contents = HandoffDrop.read(moved)
        let handoff = Handoff(
            folder: folder, files: contents.files, words: contents.words, left: contents.left)
        MidgarLog.info(
            "handoff: a drop of \(contents.files.count) files, \(contents.left.count) left, words \(contents.words != nil)",
            category: .lifecycle)
        return handoff.isEmpty ? nil : handoff
    }

    /// Files opened with Tailscode (Files' Share and Open In, Mail's attachments): read while the
    /// system's grant to them lasts, which is only for this call.
    static func take(opened urls: [URL]) -> Handoff? {
        guard !urls.isEmpty, let folder = newFolder() else { return nil }
        var files: [URL] = []
        var left: [HandoffDrop.Left] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size <= AttachmentIntake.carryCap else {
                left.append(HandoffDrop.Left(name: url.lastPathComponent, bytes: size))
                continue
            }
            let target = HandoffDrop.unique(url.lastPathComponent, in: folder)
            do {
                try FileManager.default.copyItem(at: url, to: target)
                files.append(target)
            } catch {
                MidgarLog.error("handoff: could not copy an opened file: \(error)", category: .lifecycle)
            }
            if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }
        }
        MidgarLog.info(
            "handoff: \(files.count) files opened with the app, \(left.count) left", category: .lifecycle)
        let handoff = Handoff(folder: folder, files: files, words: nil, left: left)
        guard !handoff.isEmpty else {
            handoff.release()
            return nil
        }
        return handoff
    }

    /// Files a Shortcut passed, with the words it passed beside them.
    static func take(files: [(name: String, data: Data)], words: String?) -> Handoff? {
        guard let folder = newFolder() else { return nil }
        var written: [URL] = []
        var left: [HandoffDrop.Left] = []
        for file in files {
            guard file.data.count <= AttachmentIntake.carryCap else {
                left.append(HandoffDrop.Left(name: file.name, bytes: file.data.count))
                continue
            }
            let target = HandoffDrop.unique(file.name.isEmpty ? "file" : file.name, in: folder)
            if (try? file.data.write(to: target)) != nil { written.append(target) }
        }
        let trimmed = words?.trimmingCharacters(in: .whitespacesAndNewlines)
        let handoff = Handoff(
            folder: folder, files: written, words: trimmed?.isEmpty == false ? trimmed : nil,
            left: left)
        guard !handoff.isEmpty else {
            handoff.release()
            return nil
        }
        return handoff
    }
}

/// A handoff headed for a chat that is not on screen yet: the chat claims it when it appears, so
/// the files land in its own composer whichever way the navigation took to get there.
@MainActor
enum HandoffInbox {
    private static var parked: [String: (handoff: Handoff, at: Date)] = [:]

    static func park(_ handoff: Handoff, for sessionID: String) {
        parked[sessionID]?.handoff.release()
        parked[sessionID] = (handoff, Date())
    }

    static func claim(_ sessionID: String) -> Handoff? {
        guard let held = parked.removeValue(forKey: sessionID) else { return nil }
        guard Date().timeIntervalSince(held.at) < 120 else {
            held.handoff.release()
            return nil
        }
        return held.handoff
    }
}
