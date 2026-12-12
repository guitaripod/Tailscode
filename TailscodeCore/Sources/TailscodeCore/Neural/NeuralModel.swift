import CodingAgentKit
import Foundation

/// How one step of a turn stands. A waiting step is the turn stopped for the person; a stalled one
/// is work the machine found stuck.
public enum NeuralStatus: Sendable, Hashable {
    case ok
    case running
    case failed
    case stopped
    case waitingApproval
    case waitingAnswer
    case stalled
}

/// What became of a step's error once the turn's ending is known. Megatron reports the outcome,
/// not the mechanism: an error the agent got past is part of the way and wears no alarm, and only
/// the error a turn failed on is a failure.
public enum NeuralErrorFate: Sendable, Hashable {
    /// A later step of the same file or command passed.
    case fixed
    /// The turn went on past it: more calls came after it, or the agent answered.
    case movedOn
    /// The newest error of a turn still running, which the agent has not got past yet.
    case open
    /// The person or the machine stopped the turn while it stood.
    case cutOff
    /// The turn failed on it: it was the last thing the turn did, and no answer came after it.
    case endedTurn

    /// An error the turn got past, fixed or left behind: counted as part of the way.
    public var isDetour: Bool { self == .fixed || self == .movedOn }
}

/// How a turn ended, or that it has not.
public enum NeuralOutcome: Sendable, Hashable {
    case running
    case settled
    case failed
    case stopped
    case interrupted
    case answerless
}

/// The call a step was read from, so a readout can reach the whole of what it printed and the
/// strings an edit replaced without the step copying either. A `ToolCall` is a value whose strings
/// are shared storage, so holding it costs a few retains and never a copy of the output.
///
/// Equality is the call's identity at the revision a transcript fingerprint reads (the status, the
/// length of the output and how much the input holds), never a comparison of the text, so asking
/// whether two turns are the same stays as cheap as it was before a step held its call.
public struct NeuralStepCall: Sendable, Hashable {
    public let call: ToolCall

    public init(_ call: ToolCall) {
        self.call = call
    }

    public static func == (lhs: NeuralStepCall, rhs: NeuralStepCall) -> Bool {
        lhs.call.id == rhs.call.id && lhs.call.status == rhs.call.status
            && lhs.call.output?.utf8.count == rhs.call.output?.utf8.count
            && weight(of: lhs.call.input) == weight(of: rhs.call.input)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(call.id)
        hasher.combine(call.status)
        hasher.combine(call.output?.utf8.count)
    }

    /// How much an input holds: its fields and the length of each string among them.
    private static func weight(of input: JSONValue?) -> Int {
        guard let input else { return -1 }
        guard case .object(let fields) = input else { return 0 }
        var total = fields.count
        for value in fields.values {
            switch value {
            case .string(let text): total &+= text.utf8.count
            case .array(let items): total &+= items.count
            case .object(let inner): total &+= inner.count
            default: total &+= 1
            }
        }
        return total
    }
}

/// One node of the brain: a thought, a tool call, or something the agent said on the way.
public struct NeuralStep: Identifiable, Sendable, Hashable {
    /// `"messageID:partID"`, the part's own identity, so a step survives a rebuild.
    public let id: String
    /// Its place in the turn, from zero.
    public var index: Int
    public var zone: NeuralZone
    public var status: NeuralStatus
    /// The ordinal of the message it arrived in: steps sharing one are calls made together.
    public var group: Int
    public var messageID: String
    public var at: Date?
    /// The tool's name, or "Thinking" or "Said".
    public var title: String
    /// The argument in one line: a command, a path, a pattern.
    public var detail: String
    /// The words of a thought or a note.
    public var text: String
    /// The first lines of what the call printed, at most four.
    public var outputLines: [String]
    public var added: Int?
    public var removed: Int?
    /// The file path or command another step may share.
    public var tieKey: String?
    public var tieIsCommand: Bool
    /// A glyph worn inside a waiting node: a pause for an approval, a question mark.
    public var mark: Character?
    /// A failure a later step retried to success.
    public var recovered: Bool
    /// What became of the step's error, set by its turn (`NeuralVerdict.settle`); nil for a step
    /// without one.
    public var fate: NeuralErrorFate?
    /// The call also draws a card of its own (a subagent, a board), which the client keeps.
    public var isCard: Bool
    /// A note the chat already showed and keeps showing where it was read: the turn's opening
    /// words, or words that outgrew `NeuralTurns.heldAnswerBytes` before the next call, until the
    /// agent writes a newer account of the work (`NeuralTurns.supersedes(bytes:)`). The brain
    /// still counts it, and the client keeps its row.
    public var inChat: Bool
    /// The tool call the step was read from; nil for a thought or a note. The readout reads the
    /// full output and an edit's strings from it.
    public var call: NeuralStepCall?

    /// An error the turn got past, fixed or left behind.
    public var isDetour: Bool { status == .failed && (fate?.isDetour ?? recovered) }

    /// The error a failed turn ended on: the only step Megatron calls failed. A step no turn has
    /// settled reads as failed unless a retry passed.
    public var failedTurn: Bool { status == .failed && (fate.map { $0 == .endedTurn } ?? !recovered) }

    /// What the message this step arrived in cost, in dollars as the server priced it, carried by
    /// the message's first step so a run of steps sums to what its messages cost. Nil for the
    /// other steps of the message and where the server priced nothing.
    public var costUSD: Double?

    public init(
        id: String, index: Int, zone: NeuralZone, status: NeuralStatus = .ok, group: Int,
        messageID: String, at: Date? = nil, title: String, detail: String = "", text: String = "",
        outputLines: [String] = [], added: Int? = nil, removed: Int? = nil, tieKey: String? = nil,
        tieIsCommand: Bool = false, mark: Character? = nil, recovered: Bool = false,
        isCard: Bool = false, inChat: Bool = false, call: NeuralStepCall? = nil
    ) {
        self.id = id
        self.index = index
        self.zone = zone
        self.status = status
        self.group = group
        self.messageID = messageID
        self.at = at
        self.title = title
        self.detail = detail
        self.text = text
        self.outputLines = outputLines
        self.added = added
        self.removed = removed
        self.tieKey = tieKey
        self.tieIsCommand = tieIsCommand
        self.mark = mark
        self.recovered = recovered
        self.isCard = isCard
        self.inChat = inChat
        self.call = call
    }
}

/// Everything an agent did before its final message, and where its final message is.
public struct NeuralTurn: Identifiable, Sendable, Hashable {
    /// The id of the turn's first assistant message.
    public let id: String
    /// The steps, each error's fate settled from the outcome whenever either changes.
    public var steps: [NeuralStep] {
        didSet { NeuralVerdict.settle(&steps, outcome: outcome, answered: !answerPartIDs.isEmpty) }
    }
    /// The trailing text parts after the last tool or reasoning part: the answer, never a step.
    public var answerPartIDs: [String] {
        didSet { NeuralVerdict.settle(&steps, outcome: outcome, answered: !answerPartIDs.isEmpty) }
    }
    /// The parts the brain consumes. A client skips their own rows.
    public var memberPartIDs: Set<String>
    /// The messages the turn covers: its own, and any note the server wrote while it ran. A client
    /// matches these to the turn so a row the brain does not draw as a step — a picture a tool
    /// handed back, a note between two of its steps — goes with the brain instead of standing
    /// beside it.
    public var memberMessageIDs: Set<String>
    public var outcome: NeuralOutcome {
        didSet { NeuralVerdict.settle(&steps, outcome: outcome, answered: !answerPartIDs.isEmpty) }
    }
    public var startedAt: Date?
    public var endedAt: Date?
    public var modelID: String?
    public var effort: String?
    /// What every message of the turn cost together, the answer's included, in dollars as the
    /// server priced them: an estimate of the metered price, never a bill. Nil where nothing
    /// was priced.
    public var costUSD: Double?

    public init(
        id: String, steps: [NeuralStep] = [], answerPartIDs: [String] = [],
        memberPartIDs: Set<String> = [], memberMessageIDs: Set<String> = [],
        outcome: NeuralOutcome = .settled, startedAt: Date? = nil,
        endedAt: Date? = nil, modelID: String? = nil, effort: String? = nil, costUSD: Double? = nil
    ) {
        self.id = id
        self.steps = steps
        self.answerPartIDs = answerPartIDs
        self.memberPartIDs = memberPartIDs
        self.memberMessageIDs = memberMessageIDs
        self.outcome = outcome
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.modelID = modelID
        self.effort = effort
        self.costUSD = costUSD
        NeuralVerdict.settle(&self.steps, outcome: outcome, answered: !answerPartIDs.isEmpty)
    }

    /// How the turn ended in the reader's terms: one that ended on an error without a word after
    /// it failed, and every other ending is its own.
    public var reportedOutcome: NeuralOutcome {
        switch outcome {
        case .answerless, .settled: return steps.contains(where: \.failedTurn) ? .failed : outcome
        case .running, .failed, .stopped, .interrupted: return outcome
        }
    }
}

/// The thirteen things the masks light. The order is the shader's.
public enum NeuralChannel: Int, CaseIterable, Sendable {
    case think, sense, act, shell, delegate, say, link, star, seam, eye, rib, ear, visor

    public static let count = 13

    public init(zone: NeuralZone) {
        self = NeuralChannel(rawValue: zone.rawValue) ?? .think
    }
}

public struct NeuralRGB: Sendable, Hashable {
    public var r: Float
    public var g: Float
    public var b: Float

    public init(_ r: Float, _ g: Float, _ b: Float) {
        self.r = r
        self.g = g
        self.b = b
    }
}

/// What a renderer needs to draw one instant of the head: every number a shader reads, computed
/// once in Core so Metal and the CPU compositor cannot disagree.
public struct NeuralFrame: Sendable, Equatable {
    public static let restIntensity: [Float] = [
        0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.55, 0.6, 0.3, 0.5, 0.62, 0.15, 0.25,
    ]

    public var intensity: [Float] = NeuralFrame.restIntensity
    public var toneOverride: [NeuralTone?] = Array(repeating: nil, count: NeuralChannel.count)
    public var sweep: Float = 0
    public var sweepAmount: Float = 0
    public var sweepTone: NeuralTone = .quiet
    public var crunch: Float = 0
    /// How many of the five visor bars are lit; the server's choice lights none and sets `hollow`.
    public var effort: Float = 5
    public var hollow: Bool = false
    public var rainbow: Bool = false
    /// How many of the six neck ribs are lit, from the bottom, fractions allowed.
    public var ribs: Float = 0
    /// Whether the fibres carry the outward ripple.
    public var ripple: Float = 0
    /// Where the work is, for the ripple's centre.
    public var active: NeuralPoint?
    /// Whether the head carries the background-work satellite; a settled frame holds it still.
    public var orbit: Bool = false
    /// True when nothing in this frame will change on its own, so no further frame is needed.
    public var settled: Bool = true

    public init() {}
}
