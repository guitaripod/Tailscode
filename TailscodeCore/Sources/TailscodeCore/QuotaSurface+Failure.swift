import CodingAgentKit
import Foundation

/// What a turn that failed says about the limits it ran into.
extension QuotaSurface {
    /// The message StatusFacts should show for a failed turn: the wall in one line when the
    /// failure is one, the failure's own words when it is not, and nothing at all for a wall the
    /// chat has already moved away from.
    public static func statusFailureMessage(
        failure: String?, quotas: [UsageQuota], model: String? = nil, named name: String? = nil,
        selection: ModelSelection? = nil, failedOn: ModelSelection? = nil, now: Date = Date()
    ) -> String? {
        guard let failure else { return nil }
        switch read(
            failure: failure, quotas: quotas, model: model, named: name, selection: selection,
            failedOn: failedOn, now: now)
        {
        case .wall(let exhaustion): return short(exhaustion)
        case .moved: return nil
        case .words: return failure
        }
    }

    /// The quotas whose provider actually bills the model a chat would send with — read from the
    /// model's own door (its provider id) with the family as fallback, by the same rule the
    /// chooser wears walls with. A wall that is not in front of the model this chat is on is a
    /// fact for the gauges, not a banner over the conversation.
    public static func billingQuotas(
        in quotas: [UsageQuota], selection: ModelSelection?, model: String? = nil,
        named name: String? = nil
    ) -> [UsageQuota] {
        quotas.filter { QuotaBinding.bills($0, selection: selection, model: model, named: name) }
    }

    /// The wall standing in front of this turn, or nil when nothing is.
    ///
    /// A failure string is a guess and the gauges are a measurement, so the measurement decides.
    /// The guess is only ever needed for the one case it was written for: the turn died of a wall
    /// the gauges have not caught up with yet. Where a provider is answering and reports room, the
    /// account demonstrably has room, and whatever killed the turn was something else — which is
    /// the whole difference between telling somebody to switch model and wait, and letting them
    /// read the sentence that actually says what went wrong.
    ///
    /// The measurement is asked of the provider the failure names, never of the account: a full
    /// Claude weekly is not the explanation for a turn that died on opencode-go, and a live
    /// opencode-go reading is not permission to dismiss Claude's wall.
    ///
    /// A turn that died of something else keeps its own sentence. A standing wall is an answer to
    /// *why the next send will not go*, never to *why this one failed*: a model the server does not
    /// have, a refused connection, a tool that exited non-zero are each the only thing worth reading
    /// on that screen, and covering one with a countdown belonging to a provider the turn never
    /// reached is how a person is sent to wait three hours for a wall that was never in their way.
    /// So a failure is answered only where it is itself a wall; the pre-emptive reading is what
    /// `failureMessage == nil` asks for, and nothing else may summon it.
    public static func resolve(
        failureMessage: String?, quotas: [UsageQuota], model: String? = nil,
        named name: String? = nil, selection: ModelSelection? = nil,
        failedOn: ModelSelection? = nil, now: Date = Date()
    ) -> QuotaExhaustion? {
        guard let message = failureMessage else {
            let billed = billingQuotas(in: quotas, selection: selection, model: model, named: name)
            return hottestExhausted(in: billed, model: model, named: name, now: now)
        }
        if case .wall(let wall) = read(
            failure: message, quotas: quotas, model: model, named: name, selection: selection,
            failedOn: failedOn, now: now)
        {
            return wall
        }
        return nil
    }

    /// The wall a failure belongs to is the wall of the door the failed turn went through: stamped
    /// on the failed message itself (`failedOn`) where the backend records which provider ran each
    /// turn, else named in the message where the provider signs its refusals — the stamp outranks
    /// the signature, because a reseller's refusal quotes the vendor it fronts. Only with a
    /// door in hand can the reading say whether the wall is still in the way — a chat moved from
    /// opencode go's spent window to a model on the server's own GPU is not behind that window,
    /// and telling it to switch model or wait is advice it has already taken. A failure whose
    /// door nobody can name keeps the old reading: whichever quotas bill the model now in front.
    ///
    /// A turn that died on a local runtime has no wall to be behind, whatever limit word it used:
    /// a `429` from llama.cpp is a slot, not a plan, and its sentence is the whole of the news.
    public static func read(
        failure message: String, quotas: [UsageQuota], model: String? = nil,
        named name: String? = nil, selection: ModelSelection? = nil,
        failedOn: ModelSelection? = nil, now: Date = Date()
    ) -> FailureReading {
        guard isQuotaFailure(message) else { return .words }
        let failedDoor = failedOn.map { ModelGate.behind($0).providerID }
        if let failedDoor, ProviderIdentity.isUnmetered(failedDoor) { return .words }
        let hint = providerHint(in: message)
        let house =
            failedDoor.flatMap(ProviderIdentity.slug)
            ?? hint.flatMap(ProviderBrand.slug)
        if let house,
            !QuotaBinding.bills(house: house, selection: selection, model: model, named: name)
        {
            return .moved
        }
        let attributed: [UsageQuota]
        if let house {
            attributed = quotas.filter { ProviderBrand.slug($0.providerName) == house }
        } else if let hint {
            attributed = quotas.filter {
                ProviderBrand.slug($0.providerName) == ProviderBrand.slug(hint)
            }
        } else {
            if let selection,
                ProviderIdentity.isUnmetered(ModelGate.behind(selection).providerID)
            {
                return .words
            }
            attributed = billingQuotas(in: quotas, selection: selection, model: model, named: name)
        }
        if let gauge = hottestExhausted(in: attributed, model: model, named: name, now: now) {
            return .wall(gauge)
        }
        if hasReopened(windowNamedIn: message, among: attributed, now: now) { return .moved }
        guard !attributed.contains(where: \.live) else { return .words }
        let provider: String
        if let hint, house == nil || ProviderBrand.slug(hint) == house {
            provider = hint
        } else {
            provider = house.map(ProviderBrand.short) ?? Localized.text("Provider")
        }
        return .wall(
            QuotaExhaustion(
                provider: provider,
                window: windowHint(in: message) ?? Localized.text("Usage"),
                fraction: 1, resetsAt: parsedReset(in: message, now: now), trustedReset: false,
                source: .failure))
    }

    private static func providerHint(in message: String) -> String? {
        let lower = message.lowercased()
        if lower.contains("claude") || lower.contains("anthropic") { return "Claude" }
        if lower.contains("grok") || lower.contains("xai") { return "Grok" }
        if lower.contains("opencode") { return "OpenCode Go" }
        if lower.contains("deepseek") { return "DeepSeek" }
        if lower.contains("openai") || lower.contains("gpt") { return "OpenAI" }
        if lower.contains("gemini") || lower.contains("google") { return "Gemini" }
        return nil
    }

    /// Whether a window of the kind a failure names has reset since the reading that held it was
    /// taken — a stored week read as reset (``QuotaReset/isReopened(_:)``), or one whose own reset
    /// is behind us. The failure is then a picture of a wall that has since come down, and it is
    /// no longer the answer to why the next send would not go. A failure that names no kind is
    /// answered by any account-wide window that has reopened.
    private static func hasReopened(
        windowNamedIn message: String, among quotas: [UsageQuota], now: Date
    ) -> Bool {
        let named = windowKind(of: message.lowercased())
        return quotas.contains { quota in
            quota.gauges.contains { gauge in
                let reopened =
                    QuotaReset.isReopened(gauge) || (gauge.resetsAt.map { $0 <= now } ?? false)
                guard reopened, QuotaBinding.scope(of: gauge) == .account else { return false }
                guard let named else { return true }
                return windowKind(of: "\(gauge.key) \(gauge.label)".lowercased()) == named
            }
        }
    }

    /// Which kind of window lowercased words describe: a session, a week or a month.
    private static func windowKind(of words: String) -> String? {
        if words.contains("session") || words.contains("5-hour") || words.contains("5 hour")
            || words.contains("five_hour")
        {
            return "session"
        }
        if words.contains("week") || words.contains("seven_day") { return "week" }
        if words.contains("month") { return "month" }
        return nil
    }

    private static func windowHint(in message: String) -> String? {
        let lower = message.lowercased()
        if lower.contains("session") || lower.contains("5-hour") || lower.contains("5 hour usage")
        {
            return Localized.text("Session")
        }
        if lower.contains("week") { return Localized.text("Weekly") }
        if lower.contains("month") { return Localized.text("Monthly") }
        if lower.contains("opus") { return "Opus" }
        if lower.contains("sonnet") { return "Sonnet" }
        return nil
    }
}
