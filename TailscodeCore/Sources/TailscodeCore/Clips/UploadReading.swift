import CodingAgentKit
import Foundation

/// What a client says of a file the upload desk carries, written once for every one of them.
public enum UploadReading {
    /// The words on a chip after the file's name: how long a video is and what it weighs, or how far
    /// it has come while it is on its way.
    public static func detail(size: Int, seconds: Double? = nil, progress: UploadProgress?) -> String {
        switch progress?.phase {
        case .moving?:
            return percent(progress?.fraction ?? 0)
        case .interrupted?:
            return Localized.text("waiting for the network")
        case .refused?:
            return Localized.text("not taken")
        case .held?, .landed?, nil:
            return [seconds.map(length), AttachmentIntake.sizeText(size)].compactMap { $0 }.joined(separator: " · ")
        }
    }

    public static func detail(of attachment: PendingAttachment, seconds: Double? = nil) -> String {
        detail(size: attachment.size, seconds: seconds, progress: progress(of: attachment))
    }

    public static func progress(of attachment: PendingAttachment) -> UploadProgress? {
        attachment.carried.flatMap { UploadDesk.shared.progress(of: $0.id) }
    }

    /// How much of a chip's ring is drawn, nil for one that wears none: a file that has landed, or
    /// never had to travel ahead.
    public static func ring(of attachment: PendingAttachment) -> Double? {
        guard let progress = progress(of: attachment) else { return nil }
        switch progress.phase {
        case .moving, .interrupted: return progress.fraction
        case .held: return 0
        case .landed, .refused: return nil
        }
    }

    /// Why a file will not go, nil while it may.
    public static func refusal(of attachment: PendingAttachment) -> String? {
        guard case .refused(let words)? = progress(of: attachment)?.phase else { return nil }
        return sentence(.refused(words))
    }

    /// The line under a message whose files are still going, nil once they have landed.
    static func caption(of attachments: [PromptAttachment]) -> String? {
        let going = attachments.compactMap(\.carriedID).compactMap { UploadDesk.shared.progress(of: $0) }
            .filter { $0.phase == .moving || $0.phase == .held }
        guard !going.isEmpty else { return nil }
        let film = attachments.contains { $0.carriedID != nil && $0.mime.hasPrefix("video/") }
        let fraction = going.map(\.fraction).reduce(0, +) / Double(going.count)
        return film
            ? Localized.text("Sending the video, %@", percent(fraction))
            : Localized.text("Sending the file, %@", percent(fraction))
    }

    public static func sentence(_ failure: UploadFailure) -> String {
        switch failure {
        case .gone: return Localized.text("The file is no longer on this device.")
        case .interrupted: return Localized.text("The connection went away before all of the file was there.")
        case .unsupported: return Localized.text("This server is too old for videos and large files. Update it and send again.")
        case .refused(let words): return words
        }
    }

    /// `0:07`, and `1:02:07` from an hour on.
    public static func length(_ seconds: Double) -> String {
        let whole = max(0, Int(seconds.rounded()))
        let (hours, minutes, rest) = (whole / 3600, whole / 60 % 60, whole % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    private static func percent(_ fraction: Double) -> String {
        "\(min(99, max(0, Int((fraction * 100).rounded(.down)))))%"
    }
}

/// A file on this device that a message still on its way names (``PendingSend/videos``).
public enum CarriedMedia {
    public static func file(of reference: FileReference) -> URL? {
        guard let url = reference.url else { return nil }
        return PromptAttachment(mime: reference.mime ?? "", url: url).carriedID
            .flatMap { UploadDesk.shared.url(of: $0) }
    }
}

extension ModelAbilities {
    /// What a composer's attach button says it takes.
    public var attachLimit: String {
        uploads ? Localized.text("Up to 4 GB each") : Localized.text("Up to 8 MB each")
    }
}

/// Starts large files on their way and waits for them.
public enum UploadLauncher {
    /// Asks a server that has not said yet whether it takes large files, as when the app was opened by
    /// the very video it is handed. One that does not answer soon is taken for one that does not.
    public static func ask(_ backend: (any CodingAgentBackend)?) async {
        guard let backend, backend is any UploadingBackend, !backend.capabilities.supportsUploads else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { _ = try? await backend.health() }
            group.addTask { try? await Task.sleep(for: .seconds(3)) }
            await group.next()
            group.cancelAll()
        }
    }

    /// Sends what is in hand ahead of the message. Called whenever a composer's files or its server
    /// change: a file already on its way to that server is left alone.
    public static func begin(_ attachments: [PendingAttachment], on backend: (any CodingAgentBackend)?) {
        let files = attachments.compactMap(\.carried)
        guard !files.isEmpty, let backend = backend as? any UploadingBackend, backend.capabilities.supportsUploads
        else { return }
        Task { for file in files { await UploadDesk.shared.begin(file.id, on: backend) } }
    }

    /// A file taken out of a message before it was sent: this device and the server let go of it.
    public static func drop(_ attachment: PendingAttachment, on backend: (any CodingAgentBackend)?) {
        guard let file = attachment.carried else { return }
        drop([file.id], on: backend)
    }

    /// The files of a message somebody threw away.
    public static func drop(_ attachments: [PromptAttachment], on backend: (any CodingAgentBackend)?) {
        drop(attachments.compactMap(\.carriedID), on: backend)
    }

    private static func drop(_ ids: [String], on backend: (any CodingAgentBackend)?) {
        guard !ids.isEmpty else { return }
        let backend = backend as? any UploadingBackend
        Task { for id in ids { await UploadDesk.shared.drop(id, on: backend) } }
    }

    /// The files of a message the server took, which it holds now. What this device kept goes after
    /// a while, once nothing on screen draws from it.
    public static func sent(_ attachments: [PromptAttachment]) {
        let ids = attachments.compactMap(\.carriedID)
        guard !ids.isEmpty else { return }
        Task {
            try? await Task.sleep(for: .seconds(90))
            for id in ids { await UploadDesk.shared.drop(id) }
        }
    }

    /// The wait before a message with large files can go, nil for one without.
    public static func waiting(
        for attachments: [PromptAttachment], on backend: any CodingAgentBackend
    ) -> (@Sendable () async throws -> Void)? {
        let ids = attachments.compactMap(\.carriedID)
        guard !ids.isEmpty else { return nil }
        return {
            guard let backend = backend as? any UploadingBackend else { throw UploadFailure.unsupported }
            for id in ids { await UploadDesk.shared.begin(id, on: backend) }
            for id in ids { _ = try await UploadDesk.shared.landed(id, on: backend) }
        }
    }
}
