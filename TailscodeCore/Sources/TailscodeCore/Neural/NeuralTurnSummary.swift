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
    /// enough said in it to be told, then the counts Megatron's collapsed row wears. Empty for a
    /// turn with no work.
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
        let reading = NeuralReading.line(for: turn, now: now)
        var facts = [reading.count]
        if !reading.detail.isEmpty { facts.append(reading.detail) }
        if !reading.toolMix.isEmpty { facts.append(reading.toolMix) }
        lines.append("_" + facts.joined(separator: " · ") + "_")
        return lines
    }
}
