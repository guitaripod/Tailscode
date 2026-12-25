import CodingAgentKit
import Foundation

/// One turn of a device chat as its model is given it.
public struct DeviceChatTurn: Sendable, Hashable {
    public enum Speaker: Sendable, Hashable { case person, model }

    public let speaker: Speaker
    public let text: String
    public let pictures: [URL]

    public init(_ speaker: Speaker, _ text: String, pictures: [URL] = []) {
        self.speaker = speaker
        self.text = text
        self.pictures = pictures
    }
}

/// Something the model may look up while it answers. It only ever reads: nothing here sends, runs
/// or changes anything, so words it was shown can talk it into nothing worse than a wrong answer.
public struct DeviceChatTool: Sendable {
    public let name: String
    /// What it is for, written for the model.
    public let purpose: String
    public let argument: String
    public let argumentPurpose: String
    /// What it looks for, as the person knows it: a chat by its whole title.
    public let seeks: @Sendable (String) -> String
    /// Asked once before every run, which only follows when it is granted. A lookup that is turned
    /// away is no step of the answer.
    public let leave: @Sendable (String) async -> DeviceChatLeave
    public let run: @Sendable (String) async -> String

    public init(
        name: String, purpose: String, argument: String, argumentPurpose: String,
        seeks: @escaping @Sendable (String) -> String,
        leave: @escaping @Sendable (String) async -> DeviceChatLeave = { _ in .granted },
        run: @escaping @Sendable (String) async -> String
    ) {
        self.name = name
        self.purpose = purpose
        self.argument = argument
        self.argumentPurpose = argumentPurpose
        self.seeks = seeks
        self.leave = leave
        self.run = run
    }
}

/// Whether the model may look something up now.
public enum DeviceChatLeave: Sendable, Hashable {
    case granted
    /// It has this already, in words for the model.
    case held(String)
    /// It has looked up all it may. Telling it so is not enough, a small model asks again until its
    /// window is full, so the answer is begun anew without tools from ``DeviceChatAsk/closing``.
    case spent
}

/// Everything one answer is made from.
public struct DeviceChatAsk: Sendable {
    public let instructions: String
    /// Oldest first, ending with what the person just said.
    public let turns: [DeviceChatTurn]
    public let tools: [DeviceChatTool]
    public let answerTokens: Int
    /// For the answer that is written once the model may look up no more: what the person just said
    /// with everything that was looked up for it, and instructions that name no tools.
    public let closing: @Sendable () async -> (instructions: String, turn: DeviceChatTurn)

    public init(
        instructions: String, turns: [DeviceChatTurn], tools: [DeviceChatTool], answerTokens: Int,
        closing: @escaping @Sendable () async -> (instructions: String, turn: DeviceChatTurn)
    ) {
        self.instructions = instructions
        self.turns = turns
        self.tools = tools
        self.answerTokens = answerTokens
        self.closing = closing
    }
}

/// What arrives while an answer is written.
public enum DeviceChatPiece: Sendable, Hashable {
    /// The whole answer so far, which the model may still reword.
    case answer(String)
    case toolStarted(id: String, seeks: String)
    case toolEnded(id: String, output: String)
    /// What the answer read and wrote, in tokens.
    case usage(read: Int, written: Int)
}

/// The words a model wrote without the marks it leaves among them. The one inside an older iPad
/// writes `<ctrl46>` where it means a quotation mark, and others of the kind for nothing.
public enum DeviceChatMarks {
    /// - Parameter isWhole: whether nothing more comes. Until then a mark that has only begun is
    ///   held back, or it would stand in the answer for a moment.
    public static func plain(_ written: String, isWhole: Bool = true) -> String {
        guard written.contains("<") else { return written }
        var words = written.replacing(/<ctrl46>/, with: "\"").replacing(/<ctrl\d+>/, with: "")
        if !isWhole, let begun = words.firstRange(of: /<(c(t(r(l\d*)?)?)?)?$/) { words.removeSubrange(begun) }
        return words
    }
}

/// Why the model gave no answer, or stopped in the middle of one.
public enum DeviceChatFailure: Error, Sendable, Hashable {
    case tooLong
    case refused
    case language
    case notReady
    /// The system holds a model back that is asked from behind or too often.
    case heldBack
    case broken(String)
}

/// Whether the device can answer.
public enum DeviceChatReadiness: Sendable, Hashable {
    case ready
    /// Apple Intelligence is switched off in the system's settings.
    case off
    /// The system is still fetching the model.
    case fetching
    /// This device has no such model, or not in the language the app speaks.
    case missing
}

/// The model inside the device, as a chat asks it. A seam rather than a type here, because the
/// framework that runs it is on Apple's platforms only: a client that can link it hands the desk
/// one (``DeviceChatDesk/use(_:)``), and a check hands it one that answers without a model.
public protocol DeviceChatModel: Sendable {
    /// Read often and from any thread, so it answers from what it last read.
    var readiness: DeviceChatReadiness { get }
    /// How many tokens it holds at once, its instructions and its answer included.
    var window: Int { get }
    var seesPictures: Bool { get }
    /// The tokens a turn takes.
    func weight(of turn: DeviceChatTurn) async -> Int
    /// The tokens the instructions and the tools take.
    func weight(of instructions: String, tools: [DeviceChatTool]) async -> Int
    func answer(_ ask: DeviceChatAsk) -> AsyncThrowingStream<DeviceChatPiece, any Error>
    /// A few words a conversation that began with `words` may be listed by.
    func title(for words: String) async -> String?
}
