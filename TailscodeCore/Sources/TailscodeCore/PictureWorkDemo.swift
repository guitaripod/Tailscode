import CodingAgentKit
import Foundation

/// A turn that drew the same pictures over and over, staged from a folder of files for a harness: a
/// real one takes an agent an hour, and what it is for (which picture is the newest, what the rest
/// of them fold into) cannot be seen on a chat with two pictures in it.
///
/// A file named `home@3.png` is the third version of `home.png`; one named `ref-tile.png` was only
/// looked at. A folder with a `turn.json` is staged with the words in it (`PictureWorkScript`).
public enum PictureWorkDemo {
    /// One staged picture: the file its pixels are in, and the address the chat asks for it by.
    public struct Staged: Sendable {
        public let source: String
        public let file: FileReference
    }

    public static let prompt = "demo-pictures-prompt"
    static let answer = "demo-pictures-answer"
    private static let words = [
        "I'll look at what Home shows today, then draw the first pass.",
        "The headline runs into the figure. I'll give it room and draw it again.",
        "Better, but the colours fight each other. One accent, and the rest quiet.",
        "The spacing is right now. I'll check it at the smallest window too.",
        "Nearly there: the figure is a little low.",
    ]

    /// `names` are the files of the folder `source`, in any order. `isOpen` leaves the closing words off.
    public static func conversation(
        names: [String], in source: String, isOpen: Bool, now: Date = Date()
    ) -> (messages: [ChatMessage], staged: [Staged]) {
        if let script = PictureWorkScript.read(in: source) {
            return script.conversation(in: source, isOpen: isOpen, now: now)
        }
        var staged: [Staged] = []
        var parts: [MessagePart] = []
        var round = 0
        func file(_ name: String, _ call: String) -> FileReference {
            let made = ServerFile.reference(path: logical(name), mime: "image/png", revision: call)
            staged.append(Staged(source: "\(source)/\(name)", file: made))
            return made
        }
        func say() {
            parts.append(MessagePart(id: "w\(round)", kind: .text(words[round % words.count])))
            round += 1
        }
        func tool(_ id: String, _ name: String, _ input: [String: JSONValue], made: [FileReference]? = nil) {
            parts.append(
                MessagePart(
                    id: id,
                    kind: .tool(ToolCall(id: id, name: name, status: .completed, input: .object(input), made: made))))
        }
        say()
        for name in names.sorted() where name.hasPrefix("ref-") {
            let id = "look-\(name)"
            tool(id, "Read", ["file_path": .string(logical(name))])
            parts.append(MessagePart(id: "\(id)-p", kind: .file(file(name, id))))
        }
        let drawn = names.filter { !$0.hasPrefix("ref-") }.sorted { version($0) < version($1) }
        for (index, name) in drawn.enumerated() {
            if index > 0, index % 3 == 0 { say() }
            let id = "draw-\(index)"
            tool(
                id, "Bash",
                [
                    "command": .string("python3 render.py --out \(logical(name))"),
                    "description": .string("Render \(PictureShowing.basename(logical(name)))"),
                ], made: [file(name, id)])
        }
        if !isOpen {
            let finals = Set(drawn.map(logical)).sorted()
            parts.append(
                MessagePart(id: "done", kind: .text("Both are drawn.\n\n" + finals.joined(separator: "\n"))))
            for path in finals {
                guard let last = drawn.last(where: { logical($0) == path }) else { continue }
                staged.append(
                    Staged(
                        source: "\(source)/\(last)",
                        file: ServerFile.reference(path: path, mime: "image/png", revision: answer)))
            }
        }
        var messages = [
            ChatMessage(
                id: prompt, role: .user, agentType: .claudeCode,
                parts: [MessagePart(id: "t", kind: .text("Draw the empty Home and its icon. Keep going until they are right."))],
                createdAt: now.addingTimeInterval(-1_800)),
            ChatMessage(
                id: answer, role: .assistant, agentType: .claudeCode, parts: parts, createdAt: now),
        ]
        if isOpen {
            messages.append(
                ChatMessage(
                    id: "demo-pictures-now", role: .assistant, agentType: .claudeCode,
                    parts: [MessagePart(id: "t", kind: .text("One more pass on the figure."))], createdAt: now))
        }
        return (messages, staged)
    }

    /// The turn's scenes as a model would tell them, for a check and a staged screen: the first pass, the
    /// headline that ran into the figure, and the last ones.
    public static func scenes(of count: Int) -> [(says: String, saw: String, to: Int, lead: Int, before: Int)] {
        let first = max(1, count / 4), second = max(2, count * 2 / 3)
        return [
            ("First pass of the empty Home", "Looked at what Home shows today and drew it once.", first, first, 0),
            (
                "Headline ran into the figure", "The headline sat on the figure; it has room now and reads at every size.",
                second, second - 1, first + 2
            ),
            ("Checked at the smallest window", "The figure was a little low and the colours fought; one accent now.", count, count - 1, 0),
        ]
    }

    private static func version(_ name: String) -> Int {
        guard let at = name.lastIndex(of: "@") else { return 0 }
        return Int(name[name.index(after: at)...].prefix { $0.isNumber }) ?? 0
    }

    static func logical(_ name: String) -> String {
        guard let at = name.lastIndex(of: "@"), let dot = name.lastIndex(of: ".") else { return "/work/\(name)" }
        return "/work/\(name[..<at])\(name[dot...])"
    }
}
