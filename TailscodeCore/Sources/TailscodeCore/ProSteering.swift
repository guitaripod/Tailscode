import Foundation

/// Who may steer an agent from this copy: send a prompt, approve a tool call, answer a question, start a chat or a Master's
/// task (D48). Denying a tool call and skipping a question stay free everywhere (D50): a refusal runs nothing, and stopping
/// an agent is never behind the price.
///
/// A copy first downloaded from 2.0 on watches every session for free, its transcripts, the Agents board, its Live Activity
/// and its notifications, and steers them with Pro or during its Pro week, which its first steer starts. Every copy
/// downloaded before keeps steering free for good, and so do a copy that sells nothing and the demo world. Which side a
/// copy is on is read once from `AppTransaction.originalAppVersion`, written in the dialect of the platform that first
/// downloaded it: a `CFBundleVersion` build number on iPhone and iPad, a marketing version on the Mac.
public enum ProSteering: Sendable {
    /// The first iPhone and iPad build of 2.0. Every earlier release carried a lower number, and a release between 1.84 and
    /// 2.0 must stay below it.
    public static let firstGatedBuild = 300

    /// The first Mac version of 2.0.
    public static let firstGatedMarketingVersion = "2.0"

    /// Whether this copy was first downloaded before the gate. A version that cannot be read counts as before: the gate is
    /// for copies known to be new, never a guess that takes steering away from someone who had it.
    /// - Parameter originalPlatformIsMac: nil where StoreKit does not say, and then the value's own shape decides, since
    ///   no iPhone build of this app has ever carried a dot.
    public static func startedBeforeGate(originalAppVersion: String, originalPlatformIsMac: Bool?) -> Bool {
        let text = originalAppVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = numericParts(text) else { return true }
        if originalPlatformIsMac ?? text.contains(".") {
            guard let gate = numericParts(firstGatedMarketingVersion) else { return true }
            return precedes(parts, gate)
        }
        guard parts.count == 1 else { return true }
        return parts[0] < firstGatedBuild
    }

    /// Whether a steer goes ahead: Pro or its week, a copy that sells nothing, the demo world, or a copy from before the
    /// gate. `startedBeforeGate` is nil until StoreKit has answered, and an unanswered copy steers.
    public static func allows(hasProAccess: Bool, sellsPro: Bool, demo: Bool, startedBeforeGate: Bool?) -> Bool {
        hasProAccess || !sellsPro || demo || startedBeforeGate != false
    }

    /// What the Pro sheet leads with when a steer brought somebody there.
    public static var headline: String { Localized.text("Steer your agents from anywhere") }

    public static var pitch: String {
        Localized.text(
            "Watching every session stays free. Sending, approving and answering from iPhone and Mac is part of Tailscode Pro.")
    }

    /// What the empty prompt box says on a copy that may not steer: watching is the free part.
    public static var lockedHint: String { Localized.text("Watching is free. Sending is part of Pro.") }

    /// What the empty prompt box says while the Pro week of such a copy runs: its end, as a date.
    public static func weekHint(endsAt: Date) -> String {
        Localized.text("Your Pro week runs until %@", ProWeek.endDateText(endsAt))
    }

    /// What the Pro sheet leads with when an approval or an answer brought somebody there.
    public static var decisionHeadline: String { Localized.text("Decide from anywhere") }

    public static var decisionPitch: String {
        Localized.text(
            "Nothing runs until you decide. Approving and answering on every session, from iPhone and Mac, is part of Tailscode Pro.")
    }

    /// The line above the command an agent is waiting on, on the Pro sheet.
    public static var decisionWaiting: String { Localized.text("Waiting for you") }

    /// What a steer that cannot open the Pro sheet says instead: a notification reply, Siri, a control.
    public static var requirement: String {
        Localized.text("Sending, approving and answering from Tailscode is part of Pro. Open Tailscode to get it.")
    }

    public static var perk: ProOffer.Perk {
        ProOffer.Perk(
            symbol: "paperplane", text: Localized.text("Send, approve and answer on every session, from iPhone and Mac"))
    }

    /// What the Pro week is, said before it starts, for a copy whose steering is part of Pro.
    public static var weekOfferBody: String {
        Localized.text(
            "Sending, approving and answering, unlimited servers, Delegate and every Live Activity, for seven days. Nothing is charged and nothing renews. Afterwards you keep watching every session.")
    }

    /// The line the Pro sheet leads with while the week of such a copy runs.
    public static func weekRunningLine(endsAt: Date) -> String {
        Localized.text(
            "Your Pro week runs until %@. Get Pro to keep sending, approving and answering after that.",
            ProWeek.endDateText(endsAt))
    }

    /// The one note after the week of such a copy: what it keeps and what is Pro again, then what rests, if anything does.
    public static func weekEndedBody(kept: [String], resting: [String]) -> String {
        let line = Localized.text(
            "You keep watching every session. Sending, approving and answering are part of Tailscode Pro again.")
        return resting.isEmpty ? line : line + "\n\n" + ProWeek.endedBody(kept: kept, resting: resting)
    }

    /// The dotted numbers of `text`, or nil when any part is not a run of ASCII digits.
    private static func numericParts(_ text: String) -> [Int]? {
        guard !text.isEmpty else { return nil }
        var parts: [Int] = []
        for part in text.split(separator: ".", omittingEmptySubsequences: false) {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(part) else { return nil }
            parts.append(value)
        }
        return parts
    }

    /// Whether `lhs` is a lower version than `rhs`, a missing part counting as zero.
    private static func precedes(_ lhs: [Int], _ rhs: [Int]) -> Bool {
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left < right }
        }
        return false
    }
}
