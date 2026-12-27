import CodingAgentKit
import Foundation
import TailscodeCore

/// The rows each text part was split into, kept from one transcript build to the next.
///
/// The transcript is built again from every message on every state the conversation emits, which
/// while a turn streams means every token, and splitting each answer into its paragraphs, fences
/// and tables was the bulk of that build: a long conversation re-split megabytes of settled prose
/// to add one word to the last paragraph. A part whose text, role and seal are what they were last
/// time is exactly the rows it was last time, so only the part still being written is split
/// again. Both desktops keep the same memo a message at a time.
///
/// The addresses a paragraph mentions are kept the same way, keyed by the row and its text and by
/// whether link previews are on, because a link rail reads them off every settled run on every
/// build and finding an address is a scan of the text.
final class SegmentRowMemo {
    private struct Entry {
        let text: String
        let role: MessageRole
        let sealed: Bool
        let rows: [ChatRow]
    }

    private struct Links {
        let text: String
        let addresses: [String]
    }

    private struct Answer {
        let call: ToolCall
        let said: String?
    }

    /// What a message's rows depend on besides the message: the prompt that opened its turn, the
    /// response strip, and the brain that consumes some of its parts.
    struct MessageContext: Hashable {
        let promptID: String?
        let promptAt: Date?
        let stats: Bool
        /// The part the brain stands at, for the message it stands in and no other. What its row
        /// says is no part of this: a step arriving in a turn of dozens of messages changes that
        /// row alone, and the row is put in its place (``MessageEntry/wear(_:)``).
        let brainAnchor: String?
        /// Which parts of its turn the brain leaves to the chat.
        let brainKept: Int?
        let brainShowsRows: Bool
        /// Clean's generation, so a tidied version landing or a stop changing builds again.
        var clean: Int = 0
    }

    private final class MessageEntry {
        let fingerprint: Int
        private let role: MessageRole
        private let isStreaming: Bool
        private let completedAt: Date?
        /// The parts the rows were last known to stand for, so the same array handed over again is
        /// told by its address and no part of it is read.
        private var parts: [MessagePart]
        let context: MessageContext
        let toolIDs: [String]
        /// The agents' cards among the rows, by the calls that sent them.
        private var cards: [String: SubagentCard]
        private(set) var rows: [ChatRow]
        /// Where among the rows the brain's own stands.
        private let brainIndex: Int?
        /// Where among the rows each agent's card stands, by the agent.
        private let cardIndexes: [String: Int]
        var lastUsed: Int

        init(
            message: ChatMessage, context: MessageContext, toolIDs: [String],
            cards: [String: SubagentCard], rows: [ChatRow], lastUsed: Int
        ) {
            fingerprint = SegmentRowMemo.fingerprint(of: message)
            role = message.role
            isStreaming = message.isStreaming
            completedAt = message.completedAt
            parts = message.parts
            self.context = context
            self.toolIDs = toolIDs
            self.cards = cards
            self.rows = rows
            brainIndex = rows.firstIndex { row in
                if case .brain = row.content { return true }
                return false
            }
            cardIndexes = cards.isEmpty
                ? [:]
                : rows.enumerated().reduce(into: [:]) { places, place in
                    if case .subagent(let card) = place.element.content { places[card.agentID] = place.offset }
                }
            self.lastUsed = lastUsed
        }

        /// Puts the brain's row as it stands now in the place of the one the rows were made with:
        /// its message was built again for it, and every agent's card the message sent with it.
        func wear(_ brain: BrainRow?) {
            guard let brain, let brainIndex, case .brain(let worn) = rows[brainIndex].content, worn != brain
            else { return }
            let row = rows[brainIndex]
            rows[brainIndex] = ChatRow(
                id: NeuralOpenPolicy.rowID(turnID: brain.turnID), messageID: row.messageID, role: row.role,
                content: .brain(brain))
        }

        /// Puts the agents' cards as they stand now in the places of the ones the rows were made with,
        /// and says whether that was all it took: a call whose agent is no longer listed, or is
        /// another one, has its message built again. What came back to a call is the message's own
        /// and stays on its card.
        func wear(_ latest: [String: SubagentCard]) -> Bool {
            for (call, worn) in cards where latest[call] != worn {
                guard let card = latest[call], card.agentID == worn.agentID,
                    let index = cardIndexes[card.agentID], case .subagent(let shown) = rows[index].content
                else { return false }
                var next = card
                next.spawnSummary = shown.spawnSummary
                let row = rows[index]
                rows[index] = ChatRow(
                    id: row.id, messageID: row.messageID, role: row.role, content: .subagent(next))
                cards[call] = card
            }
            return true
        }

        /// Whether the rows are still the message's.
        func stands(for message: ChatMessage) -> Bool {
            if TranscriptScans.isSame(parts, message.parts), role == message.role,
                isStreaming == message.isStreaming, completedAt == message.completedAt
            {
                return true
            }
            guard fingerprint == SegmentRowMemo.fingerprint(of: message) else { return false }
            parts = message.parts
            return true
        }
    }

    private var entries: [String: Entry] = [:]
    private var messageEntries: [String: MessageEntry] = [:]
    /// The calls that wear a card of their own, as of the last build.
    private var claimed: Set<String> = []
    /// What the passes over the transcript found in each of its messages.
    let scans = TranscriptScans()
    /// The times between the messages, as written.
    let stamps = TranscriptStamps()
    private var build = 0
    private var touched = 0
    private(set) var messageHits = 0
    private(set) var messageBuilds = 0
    private(set) var answersRead = 0
    private var kept: [String: Entry] = [:]
    private var links: [String: Links] = [:]
    private var keptLinks: [String: Links] = [:]
    private var answers: [String: Answer] = [:]
    private var keptAnswers: [String: Answer] = [:]

    /// Says which calls wear a card of their own in the build that begins. Rows are kept only of a
    /// message none of whose calls did, save for the agents' cards its rows were made with, so they
    /// go when one of its calls is claimed, which happens once for a call: asking every call of the
    /// conversation on every token whether it had been was most of a millisecond of nothing.
    func claim(_ calls: Set<String>) {
        guard calls != claimed else { return }
        let fresh = calls.subtracting(claimed)
        claimed = calls
        guard !fresh.isEmpty else { return }
        messageEntries = messageEntries.filter { !$0.value.toolIDs.contains(where: fresh.contains) }
    }

    /// The rows a message made last time, when nothing it depends on has moved: the message is
    /// the one the rows were made from, its context is the same, no call in it has since been
    /// claimed by a card of its own (``claim(_:)``), and the agents it sent are the ones it had. A
    /// transcript is built again for every token, and a settled message is the same rows every
    /// time, the ones that sent agents among them: a page of finished agents was built again for
    /// every word of the answer under it, each card reading its agent's report from end to end. An
    /// agent that took a step changes its own card and nothing else (``MessageEntry/wear(_:)``).
    ///
    /// The same parts are the same message. Where they are others, a conversation read again from
    /// the server, what is asked is a fingerprint rather than the message: comparing a long
    /// transcript by value re-read megabytes to learn that only the last message had grown. The
    /// fingerprint hashes identity plus each part's length and ends, which moves whenever the words
    /// do and costs nothing to read.
    func rows(
        forMessage message: ChatMessage, context: MessageContext, cards: [String: SubagentCard] = [:],
        brain: BrainRow? = nil
    ) -> [ChatRow]? {
        guard let hit = messageEntries[message.id], hit.context == context,
            hit.stands(for: message), hit.wear(cards)
        else { return nil }
        if hit.lastUsed != build {
            hit.lastUsed = build
            touched += 1
        }
        messageHits += 1
        hit.wear(brain)
        return hit.rows
    }

    /// Remembers the rows a settled, plain message made.
    func keep(
        message: ChatMessage, context: MessageContext, toolIDs: [String],
        cards: [String: SubagentCard] = [:], rows: [ChatRow]
    ) {
        messageBuilds += 1
        if messageEntries[message.id]?.lastUsed != build { touched += 1 }
        messageEntries[message.id] = MessageEntry(
            message: message, context: context, toolIDs: toolIDs, cards: cards, rows: rows,
            lastUsed: build)
    }

    /// What a message looks like to the memo without reading it: the fields that move when its
    /// words do, with lengths and ends rather than the bytes.
    static func fingerprint(of message: ChatMessage) -> Int {
        var hasher = Hasher()
        hasher.combine(message.id)
        hasher.combine(message.role)
        hasher.combine(message.isStreaming)
        hasher.combine(message.completedAt)
        hasher.combine(message.parts.count)
        for part in message.parts {
            hasher.combine(part.id)
            switch part.kind {
            case .text(let value), .reasoning(let value):
                hasher.combine(0)
                hasher.combine(value.utf8.count)
                hasher.combine(Int(value.utf8.first ?? 0))
                hasher.combine(Int(value.utf8.last ?? 0))
            case .tool(let call):
                hasher.combine(1)
                hasher.combine(call.status)
                hasher.combine(call.name)
                if let output = call.output {
                    hasher.combine(output.utf8.count)
                    hasher.combine(Int(output.utf8.last ?? 0))
                } else {
                    hasher.combine(-1)
                }
                hasher.combine(call.background)
            case .file(let file):
                hasher.combine(2)
                hasher.combine(file)
            case .compaction(let compaction):
                hasher.combine(3)
                hasher.combine(compaction)
            case .note(let note):
                hasher.combine(4)
                hasher.combine(note.subject)
            case .unknown(let type):
                hasher.combine(5)
                hasher.combine(type)
            }
        }
        return hasher.finalize()
    }

    func rows(
        for id: String, text: String, role: MessageRole, sealed: Bool,
        split: () -> [ChatRow]
    ) -> [ChatRow] {
        if let hit = entries[id] ?? kept[id], hit.sealed == sealed, hit.role == role,
            hit.text == text
        {
            kept[id] = hit
            return hit.rows
        }
        let rows = split()
        kept[id] = Entry(text: text, role: role, sealed: sealed, rows: rows)
        return rows
    }

    /// The addresses written in one prose row, in order. A row still being written is asked
    /// with the growing rule, which drops an address that runs to the end of the text, and is
    /// never remembered, because the next word may be the rest of it.
    func addresses(forRow id: String, text: String, growing: Bool) -> [String] {
        guard !growing else { return LinkEmbedPolicy.candidates(in: text, growing: true) }
        if let hit = links[id] ?? keptLinks[id], hit.text == text {
            keptLinks[id] = hit
            return hit.addresses
        }
        let found = LinkEmbedPolicy.candidates(in: text)
        keptLinks[id] = Links(text: text, addresses: found)
        return found
    }

    /// What came back to the call that sent an agent off. Telling it reads the whole of the call's
    /// output, and a turn still being written is one message, built again for every word with every
    /// agent it has sent.
    func answer(of call: ToolCall) -> String? {
        if let hit = answers[call.id] ?? keptAnswers[call.id], hit.call == call {
            keptAnswers[call.id] = hit
            return hit.said
        }
        answersRead += 1
        let said = call.agentAnswer
        keptAnswers[call.id] = Answer(call: call, said: said)
        return said
    }

    /// Lets every held row go, for a change that moves rows whose words stay the same: a picture
    /// from the web that turned out not to be there, or link previews switched on or off.
    func forget() {
        entries = [:]
        kept = [:]
        messageEntries = [:]
        links = [:]
        keptLinks = [:]
        answers = [:]
        keptAnswers = [:]
    }

    /// Ends one build. A part this build never asked about has left the conversation (or the
    /// window being drawn), so it is dropped instead of being carried for the life of the chat.
    /// A message's rows are marked where they stand rather than moved into a new table, so a build
    /// that finds every message settled writes nothing but a counter; the table is swept of what
    /// no build has asked for only once those have grown to half again its live size.
    func sweep() {
        if messageEntries.count > touched + max(64, touched / 2) {
            let current = build
            messageEntries = messageEntries.filter { $0.value.lastUsed == current }
        }
        build += 1
        touched = 0
        entries = kept
        kept = [:]
        links = keptLinks
        keptLinks = [:]
        answers = keptAnswers
        keptAnswers = [:]
    }
}
