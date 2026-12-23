import Foundation

/// The answer card of a computer with no server, one phase by name, so a client draws the real card for a
/// picture or a self test with nothing installed.
public enum LocalAnswerFixtures {
    public static let names = ["looking", "line", "copied", "locked", "refused", "connecting", "failed", "pro"]

    public static func phase(named name: String, platform: FirstRunPlatform) -> LocalAnswer.Phase? {
        let line = BridgeInstall.installCommand(carrying: "k7wq2mzx9ptd4hvn8rby")
        let link = BridgeInstall.linkCommand(on: platform)
        switch name {
        case "looking": return .looking
        case "line": return .line(line, copied: false)
        case "copied": return .line(line, copied: true)
        case "locked": return .locked(link, refused: false)
        case "refused": return .locked(link, refused: true)
        case "connecting": return .connecting
        case "failed": return .failed("The keychain did not take the password.")
        case "pro": return .failed(nil)
        default: return nil
        }
    }
}

/// Three invented chats as Claude Code writes them down, which a self test reads where it would otherwise meet
/// somebody's own: the newest is finished, one stopped on a question, and one is of another project.
public enum LocalChatsFixture {
    public static let finished = "a1000000-5f3a-4000-8000-000000000001"
    public static let asking = "a1000000-5f3a-4000-8000-000000000002"
    public static let older = "a1000000-5f3a-4000-8000-000000000003"
    public static let choices = ["Keep them signed in", "Sign everyone out once"]
    private static let projects = [finished: "weather-cli", asking: "acme-web", older: "notes-app"]

    /// - Parameter projects: where Claude Code would keep them, made if it is not there.
    public static func write(into projects: URL, now: Date = Date()) throws {
        let question: [String: Any] = [
            "question": "Old cookies still carry the strict flag. What should happen to people who are signed in now?",
            "header": "Sessions", "multiSelect": false, "options": choices.map { ["label": $0, "description": ""] },
        ]
        try write(
            finished, "Make the forecast command faster", at: now.addingTimeInterval(-240),
            said: "`weather forecast` takes four seconds. Get it under one.",
            answer: [["type": "text", "text": "It answers in 0.61 s, down from 4.1."]], to: projects)
        try write(
            asking, "Fix the login redirect loop", at: now.addingTimeInterval(-540),
            said: "Signing in on staging sends me back to /login forever. Find out why and fix it.",
            answer: [
                ["type": "text", "text": "The loop is gone. Before I ship it there is one thing to decide."],
                ["type": "tool_use", "id": "toolu_ask", "name": "AskUserQuestion", "input": ["questions": [question]]],
            ], to: projects)
        try write(
            older, "Release notes for 1.4", at: now.addingTimeInterval(-11_400),
            said: "Write the release notes for 1.4 from the commits since 1.3.",
            answer: [["type": "text", "text": "Search finds words inside attachments."]], to: projects)
    }

    /// One more thing the agent says in one of the chats, as its terminal would write it down now.
    public static func say(_ words: String, in id: String, of projects: URL, now: Date = Date()) throws {
        let line = try lines(
            [answer([["type": "text", "text": words]], uuid: "\(id)-3", after: "\(id)-2")], of: id, at: now)
        let chat = try FileHandle(forWritingTo: path(of: id, in: projects))
        defer { try? chat.close() }
        try chat.seekToEnd()
        try chat.write(contentsOf: line)
    }

    private static func write(
        _ id: String, _ title: String, at time: Date, said: String, answer: [[String: Any]], to projects: URL
    ) throws {
        let file = try lines(
            [
                ["type": "ai-title", "aiTitle": title],
                ["type": "user", "uuid": "\(id)-1", "message": ["role": "user", "content": said]],
                Self.answer(answer, uuid: "\(id)-2", after: "\(id)-1"),
            ], of: id, at: time)
        let path = path(of: id, in: projects)
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try file.write(to: path)
        try FileManager.default.setAttributes([.modificationDate: time], ofItemAtPath: path.path)
    }

    private static func path(of id: String, in projects: URL) -> URL {
        projects.appendingPathComponent("-Users-sam-code-\(Self.projects[id] ?? "")", isDirectory: true)
            .appendingPathComponent("\(id).jsonl")
    }

    private static func answer(_ content: [[String: Any]], uuid: String, after parent: String) -> [String: Any] {
        let isAsking = content.contains { $0["type"] as? String == "tool_use" }
        let message: [String: Any] = [
            "id": "msg_\(uuid)", "role": "assistant", "model": "claude-opus-5-6", "content": content,
            "stop_reason": isAsking ? "tool_use" : "end_turn", "usage": ["input_tokens": 1200, "output_tokens": 320],
        ]
        return ["type": "assistant", "uuid": uuid, "parentUuid": parent, "message": message]
    }

    private static func lines(_ lines: [[String: Any]], of id: String, at time: Date) throws -> Data {
        let stamp = ISO8601DateFormatter()
        stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let own: [String: Any] = [
            "sessionId": id, "cwd": "/Users/sam/code/\(projects[id] ?? "")", "timestamp": stamp.string(from: time),
        ]
        var written = Data()
        for line in lines {
            written += try JSONSerialization.data(
                withJSONObject: line.merging(own) { kept, _ in kept }, options: [.sortedKeys])
            written += Data("\n".utf8)
        }
        return written
    }
}
