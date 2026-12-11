import Foundation

/// What the agent is asked about the length of its replies, so words a person would not read are
/// never written, paid for or streamed. It rides beside each message (`SendPrompt.replyStyle`);
/// the server hands it to the agent after the person's words and never shows it back. Always in
/// English: it is read by the agent, and the agent answers in the person's language anyway.
public enum CleanBrief {
    /// The brief for the stop a message is sent at, nil when the agent is told nothing: every
    /// word, or the person turned telling off.
    public static func text(for level: CleanLevel, recipe: CleanRecipe) -> String? {
        guard recipe.tellsAgent, level > .everyWord else { return nil }
        let questions =
            "Put any question you need answered last, each on its own line ending in a question mark, offering choices as \"A, or B?\"."
        let shape: String
        switch level {
        case .everyWord:
            return nil
        case .edited:
            shape = "No preamble, no narration of what you are about to do, no recap of what you already said, no closing offers. Keep every fact."
        case .briefing:
            shape = "Lead with the verdict in one sentence, then at most five short bullets. \(questions)"
        case .telegram:
            shape = "Answer in at most two sentences. \(questions)"
        case .grunt:
            shape = "Answer in one line. \(questions)"
        }
        let rules = recipe.ruleLine.isEmpty ? "" : " The reader's own rules: \(recipe.ruleLine)"
        let code = level >= .telegram ? " Code, commands and paths still go in full." : ""
        return "Reply length chosen in Tailscode: \(level.id). \(shape)\(code)\(rules) This is about how you write replies, never about how you work."
    }

    /// The brief for a message sent now in a chat, as the person reads it on this surface.
    public static func current(chat: String?, surface: CleanSurface) -> String? {
        let recipe = CleanSetting.current
        return text(for: recipe.level(chat: CleanChatLevels.level(for: chat), surface: surface), recipe: recipe)
    }
}
