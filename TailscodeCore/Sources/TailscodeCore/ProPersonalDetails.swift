import Foundation

/// The Pro sheet and the invitation told about the person, where this copy of the app knows enough to say something
/// true: the turns their agents have finished on this device, how long those agents worked, the approvals and answers
/// given from here, the server they connect to, the servers resting since their Pro week. Every figure is one the app already keeps on the device and none of it is sent anywhere. Below its
/// threshold a line keeps the general wording, and `ProOffer`'s stance binds here too: a fact about their own use and
/// what they would get, never a countdown, never a reproach, and never a word about what the app needs.
public enum ProPersonalDetails: Sendable {
    /// What a copy of the app knows about the person it is shown to.
    public struct Facts: Sendable, Equatable {
        /// Turns that finished with an answer on this device. Clients read `ReviewPromptPolicy.successCount`, the count
        /// that never stops, and not the invitation's own, which is frozen once the card is settled.
        public var turns: Int
        /// The names of the saved servers this copy connects, in the order they were saved, the demo world's left out.
        public var connected: [String]
        /// The names of the saved servers resting since the Pro week.
        public var resting: [String]
        /// How long the person's agents worked on turns that finished here (`ProLedger`).
        public var agentSeconds: TimeInterval
        /// Approvals and answers given from this copy (`ProLedger`).
        public var decisions: Int

        public init(
            turns: Int = 0, connected: [String] = [], resting: [String] = [], agentSeconds: TimeInterval = 0,
            decisions: Int = 0
        ) {
            self.turns = turns
            self.connected = connected
            self.resting = resting
            self.agentSeconds = agentSeconds
            self.decisions = decisions
        }
    }

    /// Agent work before a line counts it, and approvals and answers before a line counts them.
    public static let secondsWorthCounting: TimeInterval = 3_600
    public static let decisionsWorthCounting = 5

    /// "37 hours of work by your agents, steered from here", once there is an hour of it.
    public static func workLine(_ facts: Facts) -> String? {
        guard facts.agentSeconds >= secondsWorthCounting else { return nil }
        let hours = Duration.seconds(facts.agentSeconds.rounded()).formatted(.units(allowed: [.hours], width: .wide))
        return Localized.text("%@ of work by your agents, steered from here", hours)
    }

    /// "58 approvals and answers given from here", once there are enough to count.
    public static func decisionsLine(_ facts: Facts) -> String? {
        guard facts.decisions >= decisionsWorthCounting else { return nil }
        return Localized.text("%lld approvals and answers given from here", facts.decisions)
    }

    /// The person's own use, read back under the headline where the sheet sells: the work and the decisions, the turns
    /// too once the headline is not already saying them. Empty until there is something worth counting.
    public static func receipt(_ facts: Facts, headlineCountsTurns: Bool = true) -> [String] {
        [headlineCountsTurns ? nil : turnsLine(facts), workLine(facts), decisionsLine(facts)].compactMap { $0 }
    }

    /// Finished turns before a line counts them: the invitation's own measure of enough use to know what a second
    /// machine would be worth.
    public static let turnsWorthCounting = ProInvitation.minimumTurns

    /// "142 turns finished with your agents", once there are enough to count.
    public static func turnsLine(_ facts: Facts) -> String? {
        guard facts.turns >= turnsWorthCounting else { return nil }
        return Localized.text("%lld turns finished with your agents", facts.turns)
    }

    /// What the sheet leads with: the person's own turns, or what Pro is.
    public static func headline(_ facts: Facts) -> String {
        turnsLine(facts) ?? ProOffer.headline
    }

    /// What the sheet leads with on a copy that may already hold Pro: what the person has, else `headline`.
    public static func headline(_ facts: Facts, isPro: Bool) -> String {
        isPro ? ProOffer.owned : headline(facts)
    }

    /// The line under the headline: what the buyer gets and keeps, or, for someone who holds Pro, their own turns
    /// once there are enough to count and otherwise nothing.
    public static func subline(_ facts: Facts, isPro: Bool) -> String? {
        isPro ? turnsLine(facts) : ProOffer.pitch
    }

    /// The unlimited-servers perk told with the person's own servers: the ones resting since the Pro week first, else
    /// the one server the free copy connects. Nothing to say with no server saved, or with several and none resting.
    public static func serversLine(_ facts: Facts) -> String? {
        if !facts.resting.isEmpty {
            return Localized.text(
                "Resting now: %@. Pro keeps every server connected, in one session list across your tailnet.",
                facts.resting.formatted(.list(type: .and)))
        }
        guard facts.connected.count == ProOffer.freeServerLimit, let name = facts.connected.first else { return nil }
        return Localized.text(
            "You connect to %@. Pro adds every other machine on your tailnet to the same session list.", name)
    }

    /// `ProOffer.perks` with the servers perk told about the person where there is something to tell. Steering leads. On
    /// a copy that connects one server, the Live Activity perk moves ahead of the servers line, because the card a second
    /// running session did not get is nearer to the person than the tailnet they have not met yet. A sheet opened by that
    /// very refusal asks for the same with `activityFirst`, whatever the server count.
    public static func perks(
        _ facts: Facts, liveActivities: Bool = false, activityFirst: Bool = false,
        cloudPictures: Bool = CloudWords.isOffered
    ) -> [ProOffer.Perk] {
        let general = ProOffer.perks(liveActivities: liveActivities, cloudPictures: cloudPictures)
        var ordered = general
        if liveActivities, activityFirst || facts.connected.count == 1,
            let activity = general.first(where: { $0.symbol == ProOffer.activitySymbol })
        {
            let rest = general.filter { $0.symbol != ProOffer.activitySymbol }
            ordered = Array(rest.prefix(1)) + [activity] + rest.dropFirst()
        }
        guard let servers = serversLine(facts) else { return ordered }
        let told = ProOffer.Perk(symbol: "server.rack", text: servers)
        return ordered.map { $0.symbol == "server.rack" ? told : $0 }
    }
}
