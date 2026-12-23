import CodingAgentKit
import Foundation

/// The questions the person skipped on this device, by the call that asked each.
///
/// A skip writes nothing: the agent in the terminal goes on waiting, and a listing that names its
/// question goes on naming it. The person has answered as far as they are concerned, so the chat is
/// not raised for that question here again, and is for the next one it asks.
public enum SkippedQuestions {
    static let storageKey = "tailscode.questions.skipped"
    static let limit = 200

    public static func note(_ questionID: String) {
        let kept = all().filter { $0 != questionID }
        UserDefaults.standard.set(Array(([questionID] + kept).prefix(limit)), forKey: storageKey)
    }

    static func contains(_ questionID: String) -> Bool { all().contains(questionID) }

    private static func all() -> [String] {
        UserDefaults.standard.stringArray(forKey: storageKey) ?? []
    }
}

extension AgentSession {
    /// The question the listing says this chat waits on, unless the person skipped it here.
    public var openQuestion: AskedQuestion? {
        asks.flatMap { SkippedQuestions.contains($0.id) ? nil : $0 }
    }
}
