import CodingAgentKit
import Foundation

/// Which of the words an agent wrote in a turn stand in the chat, read once for the turn and for
/// its outline, so the two cannot disagree. `ID` is whatever the reader names a part by.
///
/// A turn runs from the person's message to their next one. Work the agent left running wakes it
/// again inside it, and each time it closes with words of its own, so one prompt can have many:
/// - The first words it closed on answer the person, and always stay.
/// - Later ones report how the work goes. A line of that stays until the next words take its place;
///   a report of `NeuralTurns.heldAnswerBytes` or more, or a line that asks something or carries
///   code, stays until words of that size do.
/// - Notes on the way to a call: the opening words were shown at once (nothing holds them), later
///   ones once they outgrew `NeuralTurns.heldAnswerBytes`. Taking a line the person has read back
///   with nothing in its place is what reads as output that vanished, so those stay until words of
///   that size too (`NeuralTurns.supersedes(bytes:)`). Shorter ones were held and never shown.
///
/// Whatever no longer stands is a SAY step of the turn's brain, so nothing said is lost.
struct NeuralTurnWords<ID: Hashable> {
    struct Reading {
        /// The words that stand where they were read, though the turn went on after them.
        var shown = Set<ID>()
        /// The words that stand after the turn's last step.
        var answers: [ID] = []
        /// The words after the last step that are held back (`NeuralTurns.holdsTrailingWords`).
        var held: [ID] = []
    }

    private var answer: [ID] = []
    private var reports: [ID] = []
    private var lines: [ID] = []
    private var closedSinceStep: [ID] = []
    private var said: [ID] = []
    private var run: [ID] = []
    private var bytes = 0
    private var keepsItsPlace = false
    private var sawStep = false

    mutating func say(_ id: ID, _ words: String) {
        run.append(id)
        if !sawStep { said.append(id) }
        bytes += words.utf8.count
        if bytes < NeuralTurns.heldAnswerBytes, Self.asksOrShows(words) { keepsItsPlace = true }
    }

    /// A call or a thought follows whatever was said.
    mutating func step() {
        if !run.isEmpty {
            if NeuralTurns.supersedes(bytes: bytes) { clear() }
            if NeuralTurns.wasShown(bytes: bytes, afterStep: sawStep) { stand(asReport: answer.isEmpty) }
        }
        endRun()
        closedSinceStep.removeAll(keepingCapacity: true)
        sawStep = true
    }

    /// Work it left running wakes the agent again: whatever was said closed what it was doing.
    mutating func wake() {
        guard !run.isEmpty else { return }
        if NeuralTurns.supersedes(bytes: bytes) { clear() } else if !answer.isEmpty { lines.removeAll() }
        if answer.isEmpty { answer = run } else { stand(asReport: false) }
        closedSinceStep += run
        endRun()
    }

    /// A turn with no step has no brain to hold anything, so all it said stands.
    func settle(running: Bool) -> Reading {
        guard sawStep else { return Reading(answers: said) }
        let holds = NeuralTurns.holdsTrailingWords(running: running, hasSteps: true, bytes: bytes)
        var reading = Reading(shown: Set(answer), held: holds ? run : [])
        if !NeuralTurns.supersedes(bytes: bytes) {
            reading.shown.formUnion(reports)
            if run.isEmpty || holds || answer.isEmpty { reading.shown.formUnion(lines) }
        }
        reading.answers = closedSinceStep.filter(reading.shown.contains) + (holds ? [] : run)
        return reading
    }

    private mutating func stand(asReport: Bool) {
        if asReport || keepsItsPlace || bytes >= NeuralTurns.heldAnswerBytes { reports += run } else { lines += run }
    }

    private mutating func clear() {
        reports.removeAll(keepingCapacity: true)
        lines.removeAll(keepingCapacity: true)
    }

    private mutating func endRun() {
        run.removeAll(keepingCapacity: true)
        bytes = 0
        keepsItsPlace = false
    }

    private static func asksOrShows(_ words: String) -> Bool {
        words.contains("?") || words.contains("\u{FF1F}") || words.contains("```")
    }
}

/// Where a turn's messages were woken again by work the agent had left running.
struct NeuralWakes {
    private var reported = false

    /// Whether `message` is the first the agent wrote after such work reported back.
    mutating func wakes(_ message: ChatMessage) -> Bool {
        if message.opensHarnessTurn {
            reported = true
            return false
        }
        guard reported, message.role == .assistant else { return false }
        reported = false
        return true
    }

    /// Where the last stretch of the turn begins, the whole turn when nothing woke it.
    static func lastStretch(of messages: [ChatMessage]) -> Int {
        var wakes = NeuralWakes()
        var start = 0
        for (index, message) in messages.enumerated() where wakes.wakes(message) { start = index }
        return start
    }

    /// The message the turn ends on: a report nobody has answered yet is not one of the agent's.
    static func closing(_ messages: [ChatMessage]) -> ChatMessage {
        messages.last { !$0.opensHarnessTurn } ?? messages[messages.count - 1]
    }

    /// When the turn's last message ended. A server that stamps no end says how long a stretch took,
    /// which is what tells the end of a turn that was woken.
    static func ended(_ messages: [ChatMessage]) -> Date? {
        let last = closing(messages)
        return lastStretch(of: messages) > 0 ? end(of: last) : last.completedAt
    }

    private static func end(of message: ChatMessage) -> Date? {
        message.completedAt ?? message.duration.map { message.createdAt.addingTimeInterval($0) }
    }

    /// How long the agent was idle in the turn, waiting for the work it left running to report back.
    static func waited(in messages: [ChatMessage], running: Bool) -> TimeInterval {
        var total: TimeInterval = 0
        var pending: TimeInterval = 0
        var ended: Date?
        for message in messages {
            if message.opensHarnessTurn {
                if let end = ended { pending = max(0, message.createdAt.timeIntervalSince(end)) }
                ended = nil
            } else if message.role == .assistant {
                total += pending
                pending = 0
                ended = end(of: message)
            }
        }
        return running ? total + pending : total
    }
}
