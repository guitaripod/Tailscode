import CodingAgentKit
import Foundation

/// A conversation written out as markdown for somebody who was not there: one block per speaker's
/// turn rather than one per row, so a turn that ran its work, said its answer and handed back a
/// file is one message instead of three, and a file its own words already name is written once.
///
/// A client supplies each row's body — this type writes no row, prints no command and reads no
/// turn — and decides only where a quiet line (a compaction, a change of model, a note) stands
/// between the turns.
public struct TranscriptMarkdown {
    public private(set) var blocks: [String] = []
    private var turn: [String] = []
    private var writer: MessageRole?
    private var said = ""
    private let userLabel: String
    private let agentLabel: String

    public init(
        userLabel: String = Localized.text("You"), agentLabel: String = Localized.text("Agent")
    ) {
        self.userLabel = userLabel
        self.agentLabel = agentLabel
    }

    /// Adds one row of a turn: its body, and who wrote it. A row from the other side closes the
    /// block being gathered, so everything between two prompts reads as one message.
    public mutating func add(_ body: String, from role: MessageRole) {
        guard !body.isEmpty else { return }
        if role != writer {
            close()
            writer = role
        }
        turn.append(body)
        if role != .user { said += body + "\n" }
    }

    /// Stands a line between the turns it separates, closing the block above it.
    public mutating func line(_ text: String) {
        guard !text.isEmpty else { return }
        close()
        blocks.append(text)
    }

    /// Whether this file would add anything to the turn: a path or a name its own words already
    /// carry is the same fact twice.
    public func names(_ file: FileReference) -> Bool {
        Self.names(file, in: said)
    }

    public static func names(_ file: FileReference, in said: String) -> Bool {
        guard !said.isEmpty else { return false }
        for name in [file.path, file.filename].compactMap({ $0 }) where !name.isEmpty {
            if said.contains(name) { return true }
        }
        return false
    }

    /// The transcript, with the last turn closed.
    public mutating func markdown() -> String {
        close()
        return blocks.joined(separator: "\n\n")
    }

    private mutating func close() {
        guard let writer, !turn.isEmpty else { return }
        let who = writer == .user ? userLabel : agentLabel
        blocks.append("**\(who):** " + turn.joined(separator: "\n\n"))
        turn.removeAll()
        said = ""
    }
}
