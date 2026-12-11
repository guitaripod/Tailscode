import CodingAgentKit
import Foundation

/// How a chat row shows the pull request it opened, the same on three desks.
///
/// The mark after the title is one glyph whose ink says where the pull request stands, in the
/// order a person acts on it: something to fix outranks something still running, which outranks
/// a review nobody has given yet. Approved with every check through, the glyph turns from the
/// pull to the merge, because merging is the one thing left to do.
public struct PullRequestFace: Hashable, Sendable {
    public enum Tone: Hashable, Sendable, CaseIterable {
        case draft
        case open
        case pending
        case blocked
        case ready

        /// The SF Symbol an Apple client draws.
        public var symbol: String {
            self == .ready ? "arrow.triangle.merge" : "arrow.triangle.pull"
        }
    }

    public let tone: Tone
    public let number: Int
    public let repository: String
    public let url: String

    public init(_ pull: PullRequest) {
        number = pull.number
        repository = pull.repository
        url = pull.url
        tone = Self.tone(of: pull)
    }

    /// The face of the pull request the chat is in review for, nil when none is open.
    public init?(_ session: AgentSession) {
        guard let pull = session.openPullRequest else { return nil }
        self.init(pull)
    }

    static func tone(of pull: PullRequest) -> Tone {
        if pull.draft { return .draft }
        if pull.checks == .failing || pull.review == .changes { return .blocked }
        if pull.checks == .pending { return .pending }
        if pull.review == .approved { return .ready }
        return .open
    }

    /// "#412", set beside the glyph on every client.
    public var glyph: String { "#\(number)" }

    /// The mark as a text client sets it: the pull, or a tick once it is ready to merge, and the
    /// number.
    public var stamp: String { "\(tone == .ready ? "✓" : ChatRowInk.TitleMark.pullRequest.glyph) \(glyph)" }

    /// Where it stands, for a screen reader and a pointer resting on the mark.
    public var spoken: String {
        let name = Localized.text("Pull request %@", glyph)
        switch tone {
        case .draft: return Localized.text("%@, draft", name)
        case .open: return Localized.text("%@, open", name)
        case .pending: return Localized.text("%@, checks running", name)
        case .blocked: return Localized.text("%@, needs changes", name)
        case .ready: return Localized.text("%@, ready to merge", name)
        }
    }

    /// The row's menu item that opens it on GitHub.
    public var openTitle: String { Localized.text("Open Pull Request %@", glyph) }

    public var link: URL? { URL(string: url) }
}
