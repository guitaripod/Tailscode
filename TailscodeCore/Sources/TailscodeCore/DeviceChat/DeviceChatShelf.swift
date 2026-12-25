import CodingAgentKit
import Foundation

/// The device chats on disk: one file a conversation, with the pictures sent in it beside it. They
/// are the person's own and the only copy there is, so nothing here is ever pruned; a chat goes
/// when it is deleted.
struct DeviceChatShelf: Sendable {
    let folder: URL

    static var usual: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("DeviceChats", isDirectory: true)
    }

    private func file(_ id: String) -> URL { folder.appendingPathComponent(id + ".json") }
    private func pictures(_ id: String) -> URL { folder.appendingPathComponent(id, isDirectory: true) }

    /// Whether there is any conversation, asked without reading one.
    var holdsAny: Bool {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.contains { $0.hasSuffix(".json") }
    }

    /// Every conversation that can be read. A turn the app was closed in the middle of is closed as
    /// stopped, because nothing is going to finish it.
    func load() -> [DeviceChatRecord] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            guard let data = try? Data(contentsOf: file),
                var record = try? JSONDecoder().decode(DeviceChatRecord.self, from: data)
            else { return nil }
            record.closeOpenTurn()
            return record
        }
    }

    func keep(_ record: DeviceChatRecord) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: file(record.session.id), options: .atomic)
    }

    func remove(_ id: String) {
        try? FileManager.default.removeItem(at: file(id))
        try? FileManager.default.removeItem(at: pictures(id))
    }

    /// Files a picture sent in a conversation and names it the way a message refers to it.
    func keep(picture: Data, mime: String, in id: String) throws -> FileReference {
        let folder = pictures(id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = UUID().uuidString + (mime == "image/png" ? ".png" : ".jpg")
        try picture.write(to: folder.appendingPathComponent(name), options: .atomic)
        return FileReference(mime: mime, url: "\(DeviceChat.scheme)://\(id)/\(name)", filename: name)
    }

    /// Where a picture a message refers to lies, and nothing for a name that is not one of these.
    func place(of file: FileReference) -> URL? {
        guard let url = file.url.flatMap(URL.init(string:)), url.scheme == DeviceChat.scheme, let id = url.host,
            url.pathComponents.count == 2, UUID(uuidString: id) != nil
        else { return nil }
        let name = url.lastPathComponent
        guard UUID(uuidString: String(name.prefix(36))) != nil, !name.contains("/") else { return nil }
        return pictures(id.uppercased()).appendingPathComponent(name)
    }

    /// Copies the pictures of the conversation a new one begins as a copy of, and answers its
    /// messages with the words that refer to them pointing at the copies.
    func copyPictures(of copy: DeviceChatRecord, from id: String) -> [ChatMessage] {
        let new = copy.session.id
        try? FileManager.default.copyItem(at: pictures(id), to: pictures(new))
        return copy.messages.map { message in
            var message = message
            message.parts = message.parts.map { part in
                guard case .file(var file) = part.kind, let place = place(of: file) else { return part }
                file.url = "\(DeviceChat.scheme)://\(new)/\(place.lastPathComponent)"
                return MessagePart(id: part.id, kind: .file(file), startedAt: part.startedAt)
            }
            return message
        }
    }
}
