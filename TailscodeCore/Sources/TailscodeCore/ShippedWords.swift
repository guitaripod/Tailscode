import CodingAgentKit
import Foundation

/// How far a commit got, as a row says it in one or two words.
public enum ShippedReach: Sendable, Equatable {
    /// A tag holds it.
    case released(String)
    /// A remote has it and no tag does yet.
    case pushed
    /// It exists on the machine that made it and nowhere else.
    case local
    /// The repository has no remote, so there is nowhere for it to have gone.
    case kept

    public init(_ commit: WorkCommit) {
        if let release = commit.release, !release.isEmpty {
            self = .released(release)
        } else if let pushed = commit.pushed {
            self = pushed ? .pushed : .local
        } else {
            self = .kept
        }
    }

    public var words: String {
        switch self {
        case .released(let tag): return Localized.text("in %@", tag)
        case .pushed: return Localized.text("pushed")
        case .local: return Localized.text("not pushed")
        case .kept: return Localized.text("committed")
        }
    }

    /// Whether a row should draw the eye to it: work that has left nobody's machine yet.
    public var needsNotice: Bool { self == .local }
}

/// Every word the Shipped results say, the same on three clients.
public enum ShippedWords {
    public static var section: String { Localized.text("Shipped") }

    /// The section's heading: what it is, that the rows are only the closest when no commit says
    /// every word, and how many more there are when not all are shown.
    public static func header(count: Int, total: Int, closest: Bool = false) -> String {
        let name = closest ? Localized.text("Shipped · closest") : Localized.text("Shipped")
        return total > count ? name + " · " + Localized.text("%d of %d", count, total) : name
    }

    /// A commit's subject as a row's title: its first clause, since a subject written to explain
    /// itself opens with what changed and goes on to why. Cut at a word where even that runs long.
    public static func label(_ subject: String, limit: Int = 78) -> String {
        var text = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        for mark in [": ", ". ", "; ", " \u{2014} ", " - "] {
            if let cut = text.range(of: mark),
                text.distance(from: text.startIndex, to: cut.lowerBound) >= 12
            {
                text = String(text[..<cut.lowerBound])
                break
            }
        }
        guard text.count > limit else { return text }
        var cut = String(text.prefix(limit))
        if let space = cut.lastIndex(of: " "),
            cut.distance(from: cut.startIndex, to: space) > limit / 2
        {
            cut = String(cut[..<space])
        }
        return cut.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:")) + "\u{2026}"
    }

    /// The line under a row's title: the path that matched when one did, how long ago, the
    /// conversation, and where it lives. The short facts lead because a narrow list cuts the end
    /// of the line, and a title can lose its tail where an age cannot. The server is named only
    /// where there is more than one.
    public static func detail(_ row: ShippedSearch.Row, namesServer: Bool, now: Date = Date()) -> String {
        var parts: [String] = []
        if let path = row.path { parts.append((path as NSString).lastPathComponent) }
        parts.append(GitState.age(row.commit.at, now: now))
        let title = row.commit.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { parts.append(title) }
        parts.append(row.commit.project)
        if namesServer { parts.append(row.entry.profileName) }
        return parts.joined(separator: " · ")
    }

    /// What a screen reader says for a row, whole.
    public static func spoken(_ row: ShippedSearch.Row, namesServer: Bool, now: Date = Date()) -> String {
        var text = label(row.commit.subject) + ", " + ShippedReach(row.commit).words + ". "
            + detail(row, namesServer: namesServer, now: now)
        if let why = row.why { text += ". " + why }
        return text
    }

    /// One line under the section when a server is still reading its history, so a commit that
    /// is missing reads as not known yet. Nil when every server that can answer has answered
    /// whole: a server that cannot say at all is not mentioned, because nothing is wrong with it.
    public static func caveat(_ index: ShippedSearch.Index) -> String? {
        let reading = index.outcomes.filter { $0.coverage == .read(complete: false) }.map(\.name)
        let failed = index.outcomes.filter { $0.coverage == .failed }.map(\.name)
        var notes: [String] = []
        if !reading.isEmpty {
            notes.append(
                Localized.text("%@ is still reading its history", reading.joined(separator: ", ")))
        }
        if !failed.isEmpty {
            notes.append(Localized.text("%@ did not answer", failed.joined(separator: ", ")))
        }
        return notes.isEmpty ? nil : notes.joined(separator: " · ")
    }

    public static func ranked(by writer: String, place: String) -> String {
        Localized.text("Read by %@ %@", writer, place)
    }

    public static func reading(_ writer: String) -> String {
        Localized.text("%@ is reading these…", writer)
    }

    public static func offer(_ candidate: YourModelCandidate) -> String {
        Localized.text(
            "%@ is running on %@", candidate.label,
            YourModelWords.inSentence(candidate.machine))
    }

    public static var offerAction: String { Localized.text("Let it read these") }
    public static var offerDismiss: String { Localized.text("Not now") }

    public static var offerHint: String {
        Localized.text(
            "Your own model picks the commit you mean. Only your words and these commits' subjects go to it, on your network.")
    }

    /// Under the rows when nobody could read them: a model of the person's own would.
    public static var invite: String {
        Localized.text("Your own model can pick the commit you mean")
    }

    public static var inviteAction: String { Localized.text("Set Up…") }

    public static var inviteHint: String {
        Localized.text(
            "A model you run on your own machine reads these commits and puts the one you mean first. Nothing leaves your network.")
    }

    /// The foot of the rows shown while typing, which runs the whole search: how many more
    /// commits there are, and that Return asks inside every chat too.
    public static func more(_ count: Int) -> String {
        count > 0
            ? Localized.text("%d more · Return searches inside every chat", count)
            : Localized.text("Return searches inside every chat")
    }

    public static var useTitle: String { Localized.text("Pick the chat you mean") }

    public static var useSubtitle: String {
        Localized.text(
            "When you search, it reads the commits that matched and puts the one you mean first.")
    }

    public static var openChat: String { Localized.text("Open the chat that made this") }

    public static func madeBy(_ title: String) -> String {
        Localized.text("Made in “%@”", title)
    }

    /// How many commits a conversation made and how far the furthest got, for a chat's own row.
    public static func tally(_ commits: [WorkCommit]) -> String? {
        guard !commits.isEmpty else { return nil }
        let count = commits.count == 1
            ? Localized.text("1 commit") : Localized.text("%d commits", commits.count)
        let unpushed = commits.filter { $0.pushed == false }.count
        if unpushed > 0 { return count + " · " + Localized.text("%d not pushed", unpushed) }
        if let release = commits.compactMap(\.release).first {
            return count + " · " + Localized.text("in %@", release)
        }
        return count
    }
}
