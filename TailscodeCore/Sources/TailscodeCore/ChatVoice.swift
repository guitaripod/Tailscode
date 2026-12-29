import CodingAgentKit
import Foundation

/// What a model in a shared conversation is doing, or did with its turn: the small mark cut into the
/// corner of its face (docs/guests.md). Live acts are read from the part being written; a settled
/// one says what the turn came to, counted from its own calls.
public enum VoiceAct: Sendable, Hashable, CaseIterable {
    case thinking, reading, searching, writing, running, talking, waiting
    case failed
    case said, looked, changed, handedOver

    /// The turn is still going.
    public var isLive: Bool {
        switch self {
        case .thinking, .reading, .searching, .writing, .running, .talking, .waiting: return true
        case .failed, .said, .looked, .changed, .handedOver: return false
        }
    }

    /// The mark and the way it moves, in the shape every client already draws.
    public var icon: ActivityIcon {
        switch self {
        case .thinking: return ActivityIcon(symbol: "brain", glyph: "✦", tone: .live, motion: .working)
        case .reading: return ActivityIcon(symbol: "book.fill", glyph: "≡", tone: .live, motion: .working)
        case .searching: return ActivityIcon(symbol: "magnifyingglass", glyph: "⌕", tone: .live, motion: .working)
        case .writing: return ActivityIcon(symbol: "pencil", glyph: "✎", tone: .live, motion: .working)
        case .running: return ActivityIcon(symbol: "terminal.fill", glyph: "›", tone: .live, motion: .working)
        case .talking: return ActivityIcon(symbol: "ellipsis.bubble.fill", glyph: "…", tone: .live, motion: .working)
        case .waiting: return ActivityIcon(symbol: "hand.raised.fill", glyph: "!", tone: .attention, motion: .attention)
        case .failed: return ActivityIcon(symbol: "exclamationmark", glyph: "!", tone: .danger, motion: .still)
        case .said: return ActivityIcon(symbol: "text.bubble.fill", glyph: "❝", tone: .quiet, motion: .still)
        case .looked: return ActivityIcon(symbol: "magnifyingglass", glyph: "⌕", tone: .quiet, motion: .still)
        case .changed: return ActivityIcon(symbol: "pencil", glyph: "✎", tone: .quiet, motion: .still)
        case .handedOver: return ActivityIcon(symbol: "arrowshape.turn.up.right.fill", glyph: "↪", tone: .quiet, motion: .still)
        }
    }

    /// What the face acts out: it talks with its work pose, and sits awake once it has spoken.
    public var pose: ActivityIcon? { isLive || self == .failed ? icon : nil }

    /// The act for a screen reader.
    public var spoken: String {
        switch self {
        case .thinking: return Localized.text("thinking")
        case .reading: return Localized.text("reading")
        case .searching: return Localized.text("searching")
        case .writing: return Localized.text("editing files")
        case .running: return Localized.text("running a command")
        case .talking: return Localized.text("answering")
        case .waiting: return Localized.text("waiting for you")
        case .failed: return Localized.text("failed")
        case .said: return Localized.text("answered")
        case .looked: return Localized.text("looked and answered")
        case .changed: return Localized.text("changed files")
        case .handedOver: return Localized.text("asked back")
        }
    }

    static func live(_ kind: ToolCallSummary.Kind) -> VoiceAct {
        switch kind {
        case .fileRead, .webFetch, .skill: return .reading
        case .fileSearch, .webSearch: return .searching
        case .fileEdit, .fileWrite: return .writing
        case .question: return .waiting
        case .shell, .taskTracking, .subagent, .workflow, .other: return .running
        }
    }
}

/// One of the models in a shared conversation: who it is and what its face is drawn from. The crest
/// is made when it is drawn, so an avatar the person changes shows at once.
public struct ChatParty: Sendable, Hashable {
    /// The name the person reads, "Opus".
    public var name: String
    public var model: String
    public var providerID: String?
    public var level: String?
    /// The guest it is, nil for the conversation's own model.
    public var guest: ChatSpeaker?

    public init(name: String, model: String, providerID: String? = nil, level: String? = nil, guest: ChatSpeaker? = nil) {
        self.name = name
        self.model = model
        self.providerID = providerID
        self.level = level
        self.guest = guest
    }

    public init(_ speaker: ChatSpeaker) {
        self.init(name: speaker.name, model: speaker.model, level: speaker.level, guest: speaker)
    }

    public var chip: ModelChip { ModelChip(name: name, family: ModelTint.family(model), effort: level) }

    /// The living face it wears, its corner left free for ``VoiceAct``. A model reached through
    /// another agent (`codex/…`) is that agent's.
    public func crest(own type: AgentType) -> AgentCrest {
        let door = guest == nil ? providerID.flatMap(BrandMark.door) ?? type.mark : model.split(separator: "/").count > 1
            ? model.split(separator: "/").first.flatMap { BrandMark.door(String($0)) } : .claudeCode
        let maker = BrandMark.maker(id: model, providerID: providerID) ?? BrandMark.maker(id: name, providerID: nil)
        return AgentCrest.dressed(
            agent: door, name: name, maker: maker, tier: PowerTier.read(effort: level), model: model,
            providerID: providerID
        ).bareheaded
    }

    /// The same face lying flat, for where it is the one spoken to.
    public func look(own type: AgentType) -> MarkLook? { crest(own: type).hero.map { MarkLook($0) } }
}

extension ChatMessage {
    /// An answer of the conversation's own model. A guest's says nothing of the model the chat runs
    /// on, the level it runs at or how full its memory is (docs/guests.md), so whatever reads those
    /// off an answer reads one of these.
    public var isOwnAnswer: Bool { role == .assistant && speaker == nil }
}

/// The line over a model's words in a conversation more than one model speaks in: whose they are,
/// what it is doing, and whom it answers when that is another model.
public struct ChatVoice: Sendable, Hashable {
    public var party: ChatParty
    public var act: VoiceAct
    /// The model that put something to it; nil when it answers the person.
    public var answers: ChatParty?

    public init(party: ChatParty, act: VoiceAct, answers: ChatParty? = nil) {
        self.party = party
        self.act = act
        self.answers = answers
    }

    public var name: String { party.name }

    /// The small words after the name: the machine a guest answers from when it is not the chat's.
    public func detail(chatServer: String?) -> String? {
        guard let guest = party.guest, !guest.machine.isEmpty, guest.server != chatServer else { return nil }
        return guest.machine
    }

    /// "to Optimus Crime", beside the thread between the two faces.
    public var toWords: String? { answers.map { Localized.text("to %@", $0.name) } }

    public var spoken: String {
        let who = answers.map { Localized.text("%1$@ to %2$@", party.name, $0.name) } ?? party.name
        return who + ", " + act.spoken
    }

    /// What a press on a guest's line does: the next words go to it.
    public var pressWords: String? { party.guest == nil ? nil : Localized.text("Answer %@", party.name) }
}

/// Whose words each stretch of a shared conversation is, kept as the transcript grows.
///
/// A conversation nobody was brought into has none, so it reads as it always did. From the first
/// guest on, a line stands over every guest's turn, and over the chat's own model only where it
/// follows somebody else: a guest that has left does not label the rest of the chat. Read once per
/// settled message, as ``ModelSeamTracker`` is, because a rebuild runs on every streamed token.
public struct ChatVoiceTracker: Sendable {
    private struct Walk: Sendable {
        /// The message the stretch being read opened at, and what its turn came to so far.
        var head: String?
        var speaker: String?
        var last: ChatParty?
        var handedBy: ChatParty?
        var guests = false
        var opened = true
        var act = VoiceAct.said
    }

    private var settled = 0
    private var lastID: String?
    /// How many models the names were read from: a catalog often arrives after the messages, and a
    /// name read without one is an id.
    private var known = 0
    private var own: ModelSelection?
    private var walk = Walk()
    private var voices: [String: ChatVoice] = [:]
    private var parties: [ChatSpeaker] = []

    public init() {}

    /// The models brought in so far, in the order they first spoke.
    public private(set) var guests: [ChatParty] = []

    /// The line over each stretch, keyed by the id of the message it opens at.
    /// - Parameter own: the model the chat runs on, which names an answer that does not say who
    ///   wrote it: an agent's conversation leaves the model to the session's record.
    /// - Parameter waiting: the runs that wait for the person, whose guest raises its hand.
    public mutating func update(
        _ messages: [ChatMessage], catalog: [ModelInfo], own: ModelSelection? = nil, waiting: Set<String> = []
    ) -> [String: ChatVoice] {
        if known != catalog.count || own != self.own || settled > messages.count
            || (settled > 0 && messages[settled - 1].id != lastID)
        {
            self = ChatVoiceTracker()
            known = catalog.count
            self.own = own
        }
        var live = walk
        var fresh: [String: ChatVoice] = [:]
        var index = settled
        var committing = true
        while index < messages.count {
            let message = messages[index]
            if message.isStreaming || index == messages.count - 1 { committing = false }
            read(message, catalog: catalog, waiting: waiting, walk: &live, into: &fresh)
            if committing {
                settled = index + 1
                lastID = message.id
                walk = live
                voices.merge(fresh) { _, new in new }
                fresh = [:]
            }
            index += 1
        }
        return fresh.isEmpty ? voices : voices.merging(fresh) { _, new in new }
    }

    private mutating func read(
        _ message: ChatMessage, catalog: [ModelInfo], waiting: Set<String>, walk: inout Walk,
        into found: inout [String: ChatVoice]
    ) {
        if message.handsFloorOver, let speaker = message.speaker {
            let from = walk.last ?? ChatParty(speaker)
            if let head = walk.head, var voice = found[head] ?? voices[head] {
                voice.act = .handedOver
                found[head] = voice
            }
            walk.handedBy = from
            walk.opened = true
            walk.head = nil
            return
        }
        guard message.role == .assistant else {
            guard message.role == .user || message.reportsWorkBack else { return }
            for speaker in message.addressed ?? [] { meet(speaker) }
            walk.handedBy = nil
            walk.opened = true
            walk.head = nil
            return
        }
        let speaker = message.speaker?.handle
        if let guest = message.speaker {
            meet(guest)
            walk.guests = true
        }
        let changes = speaker != walk.speaker
        if walk.guests, walk.head == nil || changes, walk.opened || changes {
            if speaker != nil || changes || walk.handedBy != nil {
                walk.head = message.id
                walk.act = .said
                let party = party(of: message, catalog: catalog)
                walk.last = party
                found[message.id] = ChatVoice(party: party, act: .said, answers: walk.handedBy)
            }
        }
        if walk.head == nil, !walk.guests { walk.last = party(of: message, catalog: catalog) }
        walk.speaker = speaker
        walk.opened = false
        walk.handedBy = nil
        guard let head = walk.head, var voice = found[head] ?? voices[head] else { return }
        voice.act = act(of: message, so: &walk.act, waiting: waiting)
        found[head] = voice
    }

    private mutating func meet(_ speaker: ChatSpeaker) {
        guard !parties.contains(where: { $0.handle == speaker.handle }) else { return }
        parties.append(speaker)
        guests.append(ChatParty(speaker))
    }

    private func party(of message: ChatMessage, catalog: [ModelInfo]) -> ChatParty {
        if let guest = message.speaker { return ChatParty(guest) }
        let said = message.modelID.flatMap { $0.isEmpty ? nil : $0 }
            .map { ModelSelection(providerID: message.providerID ?? "", modelID: $0) }
        guard let selection = said ?? own else {
            return ChatParty(name: Localized.text("the lead"), model: "", level: message.reasoningEffort)
        }
        return ChatParty(
            name: ModelBadge.word(for: selection, in: catalog), model: selection.modelID,
            providerID: selection.providerID.isEmpty ? nil : selection.providerID, level: message.reasoningEffort)
    }

    /// What a message says of its turn: the part being written while it is going, else the most the
    /// turn's calls came to.
    private func act(of message: ChatMessage, so far: inout VoiceAct, waiting: Set<String>) -> VoiceAct {
        for part in message.parts {
            guard case .tool(let call) = part.kind else { continue }
            switch ToolKinds.kind(of: call) {
            case .fileEdit, .fileWrite: far = .changed
            case .taskTracking, .question: break
            default: if far != .changed { far = .looked }
            }
        }
        guard message.isStreaming else { return message.error?.isEmpty == false ? .failed : far }
        if let run = message.speaker?.run, waiting.contains(run) { return .waiting }
        for part in message.parts.reversed() {
            switch part.kind {
            case .text(let text): if !text.isEmpty { return .talking }
            case .reasoning: return .thinking
            case .tool(let call): return call.status == .running ? .live(ToolKinds.kind(of: call)) : .thinking
            default: continue
            }
        }
        return .thinking
    }
}
