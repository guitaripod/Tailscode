import CodingAgentKit
import Foundation
import TailscodeCore

/// The one-line accounts a shared transcript carries for work that is not prose: a run of steps, a
/// workflow, a spawned agent. Each is the same reading the screen gives it, written without the
/// commands, outputs and results behind it — a transcript is read by someone who cannot open
/// Megatron, so what it keeps is what the work came to, not the plumbing it took to get there.
enum ChatTranscriptLines {
    /// A run of steps as its collapsed row reads: the count and the tool mix, or a lone call and
    /// what it touched.
    static func activity(_ steps: [ActivityStep]) -> String {
        let reading = ActivityLine.read(steps, streaming: false)
        let detail = reading.detail.map { " · " + $0 } ?? ""
        return "_" + reading.lead + detail + "_"
    }

    /// A workflow as one line: its name, how it stands and how long it took, then the opening of
    /// the answer it came back with. Never the script's JSON, and never a phrase per phase.
    static func workflow(_ run: WorkflowRun, at now: Date = Date()) -> String {
        var line = "**" + String(localized: "Workflow · \(run.name)") + "**"
            + " — " + run.headline(at: now)
        if let elapsed = run.elapsed(at: now) { line += " · " + WorkflowRun.duration(elapsed) }
        if let result = WorkflowAnswer.text(run.result, limit: 240),
            let said = sentence(result, limit: 200), !said.hasPrefix("{"), !said.hasPrefix("[")
        {
            line += " — " + said
        }
        return cut(line, limit: 280)
    }

    /// A turn's finished workflows as they stand on screen: a line each while they are folded, and
    /// only the count over the cards that follow it while they are open.
    static func workflows(_ row: WorkflowGroupRow, at now: Date = Date()) -> String {
        guard !row.expanded, !row.runs.isEmpty else {
            return "_" + row.reading.title + " · " + row.reading.detail + "_"
        }
        return row.runs.map { "- " + workflow($0, at: now) }.joined(separator: "\n")
    }

    /// A spawned agent as one line: what it was asked to do and how its answer opens. Its steps
    /// and its whole report stay in the app.
    static func subagent(_ card: SubagentCard) -> String {
        var line = "_" + String(localized: "Agent")
            + (card.agentType.map { " · \($0)" } ?? "") + "_: " + card.title
        if let answer = card.answer, let said = sentence(answer, limit: 160) {
            line += " — " + said
        }
        return cut(line, limit: 240)
    }

    /// A peer card as a line of the copied transcript: "_Astra · arch · work_: Fixed the median".
    static func peer(_ run: PeerRun, lead: String) -> String {
        var line = "_" + [run.name, run.machine, PeerReading.role(run.role)].joined(separator: " · ") + "_"
        let said = run.state == .done ? run.headline : PeerReading.line(run, now: Date())
        if let said, let first = sentence(said, limit: 160) { line += ": " + first }
        if let patch = PeerReading.patch(run) { line += " (" + patch + ")" }
        return cut(line, limit: 240)
    }

    /// The first sentence of a passage, on one line, cut at a word. Nil for words that are only
    /// whitespace or a markdown fence.
    static func sentence(_ text: String, limit: Int) -> String? {
        let line =
            text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("```") }
        guard let line else { return nil }
        var sentence = line
        let endings = [". ", "! ", "? "].compactMap { sentence.range(of: $0)?.upperBound }
        if let first = endings.min() {
            sentence = String(sentence[..<first]).trimmingCharacters(in: .whitespaces)
        }
        return cut(sentence, limit: limit)
    }

    /// A line no wider than a phone reads without turning it into a paragraph.
    static func cut(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}
