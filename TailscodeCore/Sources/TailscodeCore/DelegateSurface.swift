import CodingAgentKit
import Foundation

/// The door into the dispatcher: one title, one symbol, one promise, so a phone, a Mac and a Linux
/// desk name the same thing the same way wherever the road starts.
public enum DelegateEntryPoint {
    public static var title: String { Localized.text("Delegate") }

    /// The title on a menu row, where the ellipsis is the convention for "this opens something".
    public static var menuTitle: String { Localized.text("Delegate…") }

    public static var symbol: String { "arrow.triangle.branch" }

    public static var glyph: String { "⇶" }

    public static var subtitle: String {
        Localized.text("Hand a bounded task to a cheaper tier and get back a verified patch.")
    }

    /// The row on a server's own screen, which is the first place anyone meets the daemon.
    public static var serverRowTitle: String { Localized.text("Delegate runs") }

    public static var newPacketTitle: String { Localized.text("New packet") }
}

/// What Pro has to do with it. Delegation is part of Pro on the clients that sell it, and its least
/// prominent selling point: it is listed last among the perks and never leads the general sheet.
/// A free copy that walks into it meets the rehearsal (`DelegateRehearsal`): the whole feature on
/// the scripted machine, with the purchase one press away. A client with no store sells nothing
/// and gates nothing.
public enum DelegateProGate {
    /// The demo world is not the real thing, so it is never behind the price: a copy that has not
    /// bought Pro still works the whole feature on the scripted machines.
    public static func allows(isPro: Bool, sells: Bool, demo: Bool = false) -> Bool { isPro || !sells || demo }

    public static var requirement: String {
        Localized.text("Delegating work to your machines' cheaper tiers is part of Tailscode Pro.")
    }

    public static var pitch: String {
        Localized.text(
            "Write a packet, pick how far up the ladder it may climb, and watch a local or cheap-cloud model earn the frontier's job — every attempt verified before it lands in your tree.")
    }

    public static var perk: ProOffer.Perk {
        ProOffer.Perk(
            symbol: DelegateEntryPoint.symbol,
            text: Localized.text(
                "Delegate: send bounded tasks to your own local and cheap-cloud tiers, verified before they land"))
    }
}

/// The words the daemon's own vocabulary is read in. A tier is a rung, a mode is a posture, and a
/// status is one of six settled words, so no client spells them for itself.
public enum DelegateWords {
    public static func mode(_ mode: DelegateMode) -> String {
        switch mode {
        case .normal: return Localized.text("Normal")
        case .conserve: return Localized.text("Conserve")
        case .rush: return Localized.text("Rush")
        }
    }

    public static func modeDetail(_ mode: DelegateMode) -> String {
        switch mode {
        case .normal: return Localized.text("The class's own start and ceiling")
        case .conserve: return Localized.text("Start one rung lower and ask before the top")
        case .rush: return Localized.text("Start one rung higher")
        }
    }

    public static func effort(_ effort: DelegateEffort) -> String {
        switch effort {
        case .low: return Localized.text("Low")
        case .medium: return Localized.text("Medium")
        case .high: return Localized.text("High")
        }
    }

    public static func status(_ status: DelegateRunStatus) -> String {
        switch status {
        case .running: return Localized.text("Running")
        case .passed: return Localized.text("Passed")
        case .failed: return Localized.text("Failed")
        case .held: return Localized.text("Held")
        case .cancelled: return Localized.text("Cancelled")
        case .error: return Localized.text("Error")
        }
    }

    public static func attemptStatus(_ status: DelegateAttemptStatus) -> String {
        switch status {
        case .pass: return Localized.text("passed")
        case .fail: return Localized.text("failed")
        case .timeout: return Localized.text("timed out")
        case .scope: return Localized.text("out of scope")
        case .error: return Localized.text("never started")
        }
    }

    public static func tone(_ status: DelegateRunStatus) -> ActivityTone {
        switch status {
        case .running: return .live
        case .passed: return .live
        case .held: return .attention
        case .failed, .error: return .danger
        case .cancelled: return .quiet
        }
    }

    public static func tone(_ status: DelegateAttemptStatus) -> ActivityTone {
        switch status {
        case .pass: return .live
        case .fail, .timeout, .scope: return .danger
        case .error: return .quiet
        }
    }

    /// How long something took, at the grain a person reads it: a tenth under ten seconds, whole
    /// seconds under a minute, then minutes and hours — "6.4s", "41s", "2m 42s", "1h 4m".
    public static func seconds(_ milliseconds: Int) -> String {
        let tenths = (Double(max(milliseconds, 0)) / 100).rounded() / 10
        if tenths < 10 { return String(format: "%.1fs", tenths) }
        let whole = Int((Double(milliseconds) / 1000).rounded())
        if whole < 60 { return "\(whole)s" }
        if whole < 3600 {
            return whole % 60 == 0 ? "\(whole / 60)m" : "\(whole / 60)m \(whole % 60)s"
        }
        let minutes = whole / 60
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    /// A clock that is still running, in whole seconds so it ticks once and never flickers.
    public static func elapsed(_ seconds: Int) -> String {
        seconds < 10 ? "\(seconds)s" : Self.seconds(seconds * 1000)
    }

    /// The names a ladder's rungs are spoken by, from the labels the machine's own config gives
    /// them. Two rungs that share a label keep their codes, or a sentence could mean either.
    public static func tierNames(_ tiers: [DelegateTier]) -> [String: String] {
        let shared = Dictionary(grouping: tiers, by: \.label).filter { $0.value.count > 1 }.keys
        return Dictionary(
            tiers.filter { !$0.label.isEmpty && !shared.contains($0.label) }.map { ($0.tier, $0.label) },
            uniquingKeysWith: { first, _ in first })
    }

    /// The range a run may spend, said by name: one rung, or the first and the last.
    public static func range(_ start: String, _ ceiling: String, names: [String: String]) -> String {
        let first = names[start] ?? start
        return start == ceiling ? first : "\(first) → \(names[ceiling] ?? ceiling)"
    }

    /// A goal as a title: its first line whole when it is short, else its first sentence, else cut
    /// between words with an ellipsis, because a title that stops inside a word reads as a fault.
    public static func headline(_ goal: String, limit: Int = 120) -> String? {
        let first = goal.components(separatedBy: "\n").lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        guard let line = first else { return nil }
        guard line.count > limit else { return line }
        let head = line.prefix(limit)
        var cursor = head.startIndex
        while let stop = head[cursor...].firstIndex(where: { ".!?。！？".contains($0) }) {
            let next = head.index(after: stop)
            let ends = "。！？".contains(head[stop]) || (next < head.endIndex && head[next] == " ")
            if ends, head.distance(from: head.startIndex, to: next) >= 24 { return String(head[..<next]) }
            guard next < head.endIndex else { break }
            cursor = next
        }
        let cut = head.lastIndex(of: " ").map { head[..<$0] } ?? head
        return cut.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:—–-(")) + "…"
    }

    public static func attempts(_ count: Int) -> String {
        count == 1 ? Localized.text("1 attempt") : Localized.text("%d attempts", count)
    }

    public static func files(_ count: Int) -> String {
        count == 1 ? Localized.text("1 file") : Localized.text("%d files", count)
    }

    public static func filesApplied(_ count: Int) -> String {
        count == 1 ? Localized.text("1 file applied") : Localized.text("%d files applied", count)
    }

    public static func escalations(_ count: Int) -> String {
        count == 1 ? Localized.text("1 escalation") : Localized.text("%d escalations", count)
    }

    /// "after 1 escalation" / "after 3 escalations", for the line that says where a run passed.
    public static func afterEscalations(_ count: Int) -> String {
        count == 1 ? Localized.text("after 1 escalation") : Localized.text("after %d escalations", count)
    }

    /// What a run's summary adds that its other lines do not: the worker's own claim after the
    /// daemon's file count on a pass ("2 files: the no-op test passes"), the error itself on a run
    /// that broke, and nothing for the ladder phrases a timeline already tells.
    public static func summaryClaim(_ summary: String, status: DelegateRunStatus) -> String? {
        let line = summary.components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !line.isEmpty else { return nil }
        if status == .error { return line }
        guard status == .passed else { return nil }
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let head = line[..<colon]
        guard head.contains("file"), head.split(separator: " ").first.flatMap({ Int($0) }) != nil else { return nil }
        let claim = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return claim.isEmpty ? nil : claim
    }

    /// The end of a verifier's or worker's output — where the reason is — trimmed of blank lines
    /// and kept to what a row can show.
    public static func tail(_ text: String, lines limit: Int = 12) -> String? {
        let kept = text.components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: "\t", with: "    ") }
            .reversed()
            .drop { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            .reversed()
        guard !kept.isEmpty else { return nil }
        return kept.suffix(limit).joined(separator: "\n")
    }

    /// A model the way a rung can show it: the provider's prefix off ("llama-swap/qwen3.8-27b"
    /// reads "qwen3.8-27b"), since the rung's own label already says where it runs.
    public static func shortModel(_ model: String) -> String {
        guard let slash = model.lastIndex(of: "/") else { return model }
        let tail = model[model.index(after: slash)...]
        return tail.isEmpty ? model : String(tail)
    }

    /// A repository the way a row can name it: its last directory.
    public static func repoName(_ repo: String) -> String {
        let trimmed = repo.hasSuffix("/") ? String(repo.dropLast()) : repo
        return trimmed.split(separator: "/").last.map(String.init) ?? repo
    }

    public static func tokens(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1_000 { return String(format: "%.1fk", Double(count) / 1_000) }
        return String(count)
    }
}
