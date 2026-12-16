import CodingAgentKit
import Foundation

/// Work the agent left running when its turn ended, read into the card every client docks under
/// the transcript.
///
/// The closing message a model writes when it hands work to the background is the one thing the
/// card exists not to depend on: it says whatever the model chose to say, and often only names the
/// job id. These words come from the server's own structured report of what is running, since when
/// and whether the machine has found it stuck, so a person always sees what is going on and that
/// the agent speaks again when it ends.
public struct BackgroundTurn: Sendable, Hashable {
    /// What is running, in the agent's own words when the server named the one task, else a plain
    /// count.
    public let title: String
    /// When it began and what happens next, as one sentence.
    public let detail: String
    /// The machine's own finding that the work is stuck, or nil when it has said nothing of the
    /// kind.
    public let stalled: String?
    /// Everything above as one sentence, for a screen reader.
    public let spoken: String
    public let tasks: Int
    public let stalledWork: Bool

    /// The face of live background work and of the same work found stuck: the vocabulary every
    /// state in this app is drawn in, never a symbol a client invents.
    public static var symbol: String { ActivityKind.inBackground(tasks: 1).icon.symbol }
    public static var glyph: String { ActivityKind.inBackground(tasks: 1).icon.glyph }
    public static var tone: ActivityTone { ActivityKind.inBackground(tasks: 1).icon.tone }
    public static var stalledSymbol: String { ActivityKind.stalled(tasks: 1).icon.symbol }
    public static var stalledGlyph: String { ActivityKind.stalled(tasks: 1).icon.glyph }
    public static var stalledTone: ActivityTone { ActivityKind.stalled(tasks: 1).icon.tone }

    public var drawnSymbol: String { stalledWork ? Self.stalledSymbol : Self.symbol }
    public var drawnGlyph: String { stalledWork ? Self.stalledGlyph : Self.glyph }
    public var drawnTone: ActivityTone { stalledWork ? Self.stalledTone : Self.tone }
}

public enum BackgroundTurnReading {
    /// How much of a task label is kept before it is shortened.
    public static let titleLimit = 120

    /// Reads what the server reported into the card, or `nil` when nothing is running in the
    /// background.
    public static func read(_ work: BackgroundWork?, now: Date = Date()) -> BackgroundTurn? {
        guard let work, work.tasks > 0 else { return nil }
        let title = title(for: work)
        let detail = detail(for: work, now: now)
        let stalled = work.stalled
            ? Localized.text("Looks stuck — nothing has moved for a while.") : nil
        let spoken = [title, detail, stalled].compactMap { $0 }.joined(separator: " ")
        return BackgroundTurn(
            title: title, detail: detail, stalled: stalled, spoken: spoken, tasks: work.tasks,
            stalledWork: work.stalled)
    }

    private static func title(for work: BackgroundWork) -> String {
        let label = work.task?
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first.map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !label.isEmpty {
            return label.count > titleLimit ? String(label.prefix(titleLimit - 1)) + "…" : label
        }
        return work.tasks == 1
            ? Localized.text("A task is running in the background")
            : Localized.text("%d tasks are running in the background", work.tasks)
    }

    private static func detail(for work: BackgroundWork, now: Date) -> String {
        let next =
            work.stalled
            ? Localized.text("the agent is still waiting on it")
            : Localized.text("the agent picks this back up when it finishes and reports")
        guard let since = work.since else {
            return work.stalled
                ? Localized.text("The agent is still waiting on it.")
                : Localized.text("The agent picks this back up when it finishes and reports.")
        }
        return Localized.text("Started %@ · %@", startedClock(since, asOf: now), next)
    }

    /// When the work began as a clock time on this device, which never needs redrawing as the
    /// minutes pass.
    static func startedClock(_ date: Date, asOf now: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        let calendar = Calendar.current
        let sameDay = calendar.isDate(date, inSameDayAs: now)
        if sameDay { return formatter.string(from: date) }
        formatter.dateStyle = .short
        return formatter.string(from: date)
    }
}
