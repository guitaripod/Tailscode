import Foundation

/// A turn as a transcript that leaves the app reads it: the same title, stages and counts Megatron
/// shows, and never the commands behind them.
///
/// A shared transcript is read by someone who was not there and cannot open the brain, so a wall of
/// `[Bash …]` lines is not the work — it is the tool's plumbing. What a person needs from a turn
/// that is already over is what it did and how much of it, which is exactly the account the closed
/// Megatron card carries. This writes that account from the turn's own words, with no model filed
/// and no request made.
public enum NeuralTurnSummary {
    /// The lines an exported turn carries: the in-short title and its stages where the turn has
    /// enough said in it to be told, then how much work it took. Empty for a turn with no work.
    public static func lines(
        model: NeuralBrainModel, prompt: String?, answer: String?, at now: Date = Date()
    ) -> [String] {
        let turn = model.turn
        guard !turn.steps.isEmpty else { return [] }
        let account = NeuralAccount.make(model: model, now: now, answer: answer, prompt: prompt)
        let gist = NeuralGistOutline.make(
            account: account, stepCount: turn.steps.count,
            running: turn.outcome == .running, prompt: prompt, answer: answer, at: now)
        var lines: [String] = []
        if let gist {
            if !gist.title.isEmpty {
                lines.append("**" + Localized.text("In short") + " — " + gist.title + "**")
            }
            lines.append(contentsOf: gist.stages.map { "- " + $0.says })
        }
        if let counts = counts(NeuralReading.line(for: turn, now: now)) { lines.append(counts) }
        return lines
    }

    /// How much work a turn took as one quiet line, and nothing at all where there is nothing worth
    /// counting: a turn that ran one call and answered is its answer, and the names of the tools
    /// are the plumbing the rest of this file leaves out. A clock or a tool's name alone does not
    /// earn a line of its own.
    private static func counts(_ reading: NeuralReading.Line) -> String? {
        let worked =
            reading.tools > 1 || reading.thoughts != nil || reading.notes != nil
            || reading.failure != nil || reading.tally != nil
        guard worked else { return nil }
        var facts = [reading.count]
        if !reading.detail.isEmpty { facts.append(reading.detail) }
        return "_" + facts.joined(separator: " · ") + "_"
    }
}
