import CodingAgentKit
import Foundation

/// What the box knows about the servers its chips run on, for the lines above the field.
public struct PeerLineFacts: Sendable, Hashable {
    /// Why a chip's model cannot run where it names.
    public enum Unready: Sendable, Hashable {
        case signedOut
        case needsKey
        case missing
    }

    /// The lead's model word, "Opus".
    public var lead: String
    /// Files the lead's tree has changed and not committed.
    public var uncommitted: Int
    /// Servers, by id, where no checkout of the project was found.
    public var noCheckout: Set<String>
    /// Servers, by id, that do not answer.
    public var away: Set<String>
    /// Chips, by index, whose agent is not ready on their server.
    public var unready: [Int: Unready]
    /// Chips, by index, whose provider refused their model lately on their server.
    public var refused: [Int: ModelRefusal]
    /// Chats, by session id, that are at work right now, where a question waits its turn.
    public var working: Set<String>
    /// Chips, by index, the message is spoken to, which answer in the chat themselves
    /// (``PeerChip/speaking(_:in:)``). Always empty on a server that takes no guests.
    public var speaking: Set<Int>

    public init(
        lead: String, uncommitted: Int = 0, noCheckout: Set<String> = [], away: Set<String> = [],
        unready: [Int: Unready] = [:], refused: [Int: ModelRefusal] = [:], working: Set<String> = [],
        speaking: Set<Int> = []
    ) {
        self.working = working
        self.speaking = speaking
        self.lead = lead
        self.uncommitted = uncommitted
        self.noCheckout = noCheckout
        self.away = away
        self.unready = unready
        self.refused = refused
    }

    /// The facts every client reads the same way from the catalogs it holds: a chip's server that
    /// does not answer is away, a model its server's catalog no longer lists is missing, and a
    /// model whose provider refused it lately, while that stands, is refused. A chat is there
    /// whether or not its model is still offered, so only its server is looked for.
    public init(
        lead: String, uncommitted: Int = 0, noCheckout: Set<String> = [], chips: [PeerChip],
        catalogs: [PeerServerCatalog], working: Set<String> = [], speaking: Set<Int> = [], now: Date = Date()
    ) {
        var away: Set<String> = []
        var unready: [Int: Unready] = [:]
        var refused: [Int: ModelRefusal] = [:]
        for (index, chip) in chips.enumerated() {
            guard let catalog = catalogs.first(where: { $0.server.id == chip.server.id }) else {
                if chip.server.address != nil { unready[index] = .missing }
                continue
            }
            if chip.server.address != nil, !catalog.reachable { away.insert(chip.server.id) }
            guard !catalog.models.isEmpty, chip.chat == nil else { continue }
            guard let row = catalog.row(for: chip) else {
                unready[index] = .missing
                continue
            }
            if let refusal = row.refusal, refusal.stands(at: now) { refused[index] = refusal }
        }
        self.init(
            lead: lead, uncommitted: uncommitted, noCheckout: noCheckout, away: away, unready: unready,
            refused: refused, working: working, speaking: speaking)
    }
}

/// One line above the field, drawn only while it is true (docs/model-swarm.md §3.3).
public struct PeerLine: Sendable, Hashable {
    public enum Kind: Int, Sendable, Hashable, Comparable {
        case answers
        case leads
        case asks
        case checks
        case carries
        case noCheckout
        case away
        case refused
        case unready

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// A run of the line's words, strong for a name.
    public struct Piece: Sendable, Hashable {
        public var text: String
        public var strong: Bool
    }

    public var kind: Kind
    public var symbol: String
    public var pieces: [Piece]

    public var text: String { symbol + " " + pieces.map(\.text).joined() }

    public static let limit = 3

    /// The lines for the chips in the box, at most ``limit``: the leads line always, or for a box
    /// that names only chats the line that says what may be done with them, then the ones that stop
    /// or change a send before the ones that only inform, shown in the table's order.
    public static func lines(_ chips: [PeerChip], facts: PeerLineFacts) -> [PeerLine] {
        guard !chips.isEmpty else { return [] }
        let models = chips.filter { $0.chat == nil }
        let chats = chips.filter { $0.chat != nil }
        let speaking = chips.indices.filter(facts.speaking.contains).map { chips[$0] }
        var found: [PeerLine] = []
        if !speaking.isEmpty {
            found.append(answers(speaking, facts: facts))
        } else if !models.isEmpty {
            found.append(leads(models, facts: facts))
        }
        if !found.isEmpty {
            found[0].pieces.append(Piece(text: " · " + Localized.text("this message only"), strong: false))
        }
        if !chats.isEmpty { found.append(asks(chats, facts: facts)) }
        let work = chips.filter { $0.role == .work }
        let checkers = speaking.isEmpty ? chips.filter { $0.role == .check } : []
        if !checkers.isEmpty, !work.isEmpty {
            let one = checkers.count == 1 && checkers[0].copies == 1
            let format = one
                ? Localized.text("%@ checks every change before %@ applies it")
                : Localized.text("%@ check every change before %@ applies it")
            found.append(line(.checks, "✓", format, [names(checkers), [Piece(text: facts.lead, strong: true)]]))
        }
        let carried = work.filter { $0.server.address != nil && !facts.noCheckout.contains($0.server.id) }
        if facts.uncommitted > 0, !carried.isEmpty {
            let machines = unique(carried.map(\.server.name))
            let format = facts.uncommitted == 1
                ? Localized.text("Your uncommitted file goes with them to %@")
                : Localized.text("Your %d uncommitted files go with them to %@")
            let words = facts.uncommitted == 1
                ? String(format: format, joined(machines))
                : String(format: format, facts.uncommitted, joined(machines))
            found.append(PeerLine(kind: .carries, symbol: "⇢", pieces: [Piece(text: words, strong: false)]))
        }
        let homeless = models.filter { $0.server.address != nil && facts.noCheckout.contains($0.server.id) && $0.role != .ask }
        for machine in unique(homeless.map(\.server.name)) {
            let these = homeless.filter { $0.server.name == machine }
            found.append(
                line(.noCheckout, "⚠", Localized.text("%@ has no copy of this project: %@ can only answer"),
                    [[Piece(text: machine, strong: false)], names(these)]))
        }
        let waiting = chips.filter { $0.server.address != nil && facts.away.contains($0.server.id) }
        for machine in unique(waiting.map(\.server.name)) {
            let these = waiting.filter { $0.server.name == machine }
            let format = these.count == 1 && these[0].copies == 1
                ? Localized.text("%@ doesn't answer: %@ waits up to 10 minutes for it")
                : Localized.text("%@ doesn't answer: %@ wait up to 10 minutes for it")
            found.append(line(.away, "◌", format, [[Piece(text: machine, strong: false)], names(these)]))
        }
        for (index, refusal) in facts.refused.sorted(by: { $0.key < $1.key })
        where chips.indices.contains(index) && facts.unready[index] == nil {
            let chip = chips[index]
            let why = PeerReading.refusal(refusal, machine: chip.server.name)
            found.append(
                line(.refused, refusal.blocks ? "✕" : "◌", Localized.text("%1$@ may fail: %2$@"),
                    [[Piece(text: chip.shownName, strong: true)], [Piece(text: why, strong: false)]]))
        }
        for (index, reason) in facts.unready.sorted(by: { $0.key < $1.key }) where chips.indices.contains(index) {
            let chip = chips[index]
            let format: String
            switch reason {
            case .signedOut: format = Localized.text("%@ is not signed in on %@")
            case .needsKey: format = Localized.text("%@ needs a key on %@")
            case .missing: format = Localized.text("%@ is not on %@")
            }
            found.append(
                line(.unready, "✕", format,
                    [[Piece(text: chip.shownName, strong: true)], [Piece(text: chip.server.name, strong: false)]]))
        }
        guard found.count > limit else { return found }
        let kept = [found[0]] + found.dropFirst().sorted { $0.kind > $1.kind }.prefix(limit - 1)
        return kept.sorted { $0.kind < $1.kind }
    }

    /// Whether a send must wait: a chip names a model that cannot run where it says.
    public static func blocksSend(_ facts: PeerLineFacts) -> Bool { !facts.unready.isEmpty }

    /// The chips as they go out: a Work or Check chip on a server with no checkout becomes Ask,
    /// because there is no project there to change or check.
    public static func sent(_ chips: [PeerChip], facts: PeerLineFacts) -> [PeerChip] {
        chips.map { chip in
            guard chip.role != .ask, chip.server.address != nil, facts.noCheckout.contains(chip.server.id) else {
                return chip
            }
            var demoted = chip
            demoted.role = .ask
            return demoted
        }
    }

    /// "❝ Opus answers you here", and from which machine when it is another one, where it reads and
    /// changes nothing.
    private static func answers(_ chips: [PeerChip], facts: PeerLineFacts) -> PeerLine {
        guard chips.count == 1, let chip = chips.first else {
            return line(.answers, "❝", Localized.text("%@ answer you here, one after the other"), [names(chips)])
        }
        guard chip.server.address != nil else {
            return line(.answers, "❝", Localized.text("%@ answers you here"), [names(chips)])
        }
        return line(
            .answers, "❝", Localized.text("%1$@ answers you here from %2$@ and changes nothing"),
            [names(chips), [Piece(text: chip.server.name, strong: false)]])
    }

    /// "⇄ Opus can read and ask Pixie marketing film", and what a chat at work means for a question.
    private static func asks(_ chats: [PeerChip], facts: PeerLineFacts) -> PeerLine {
        var asks = line(
            .asks, "⇄", Localized.text("%1$@ can read and ask %2$@"), [[Piece(text: facts.lead, strong: true)], names(chats)])
        let busy = chats.filter { $0.chat.map { facts.working.contains($0.sessionID) } == true }
        if !busy.isEmpty {
            let wait = chats.count == 1
                ? Localized.text("a question waits until it is free") : Localized.text("a question waits while a chat works")
            asks.pieces.append(Piece(text: " · " + wait, strong: false))
        }
        return asks
    }

    /// "◆ Opus leads · Astra and 2 Qwen on arch, Neon here": every chip, grouped by machine, the
    /// lead's own last as "here".
    private static func leads(_ chips: [PeerChip], facts: PeerLineFacts) -> PeerLine {
        var pieces = [Piece(text: facts.lead, strong: true), Piece(text: " " + Localized.text("leads") + " · ", strong: false)]
        let remote = unique(chips.filter { $0.server.address != nil }.map(\.server.name))
        var groups: [(machine: String?, chips: [PeerChip])] = remote.map { machine in
            (machine, chips.filter { $0.server.address != nil && $0.server.name == machine })
        }
        let here = chips.filter { $0.server.address == nil }
        if !here.isEmpty { groups.append((nil, here)) }
        for (index, group) in groups.enumerated() {
            if index > 0 { pieces.append(Piece(text: ", ", strong: false)) }
            pieces += names(group.chips)
            let place = group.machine.map { Localized.text("on %@", $0) } ?? Localized.text("here")
            pieces.append(Piece(text: " " + place, strong: false))
        }
        return PeerLine(kind: .leads, symbol: "◆", pieces: pieces)
    }

    /// Names joined as a sentence: "Astra and 2 Qwen", "Astra, Neon and Flint".
    private static func names(_ chips: [PeerChip]) -> [Piece] {
        var pieces: [Piece] = []
        for (index, chip) in chips.enumerated() {
            if index > 0 {
                let joiner = index == chips.count - 1 ? " " + Localized.text("and") + " " : ", "
                pieces.append(Piece(text: joiner, strong: false))
            }
            pieces += named(chip)
        }
        return pieces
    }

    /// One chip in a sentence: "Astra", "2 Qwen", "another Opus", "2 more Opus".
    private static func named(_ chip: PeerChip) -> [Piece] {
        guard chip.copies > 1 else { return [Piece(text: chip.shownName, strong: true)] }
        guard chip.leadModel else {
            return [Piece(text: "\(chip.copies) ", strong: false), Piece(text: chip.name, strong: true)]
        }
        return line(.leads, "", Localized.text("%1$@ more %2$@"), [
            [Piece(text: chip.copies.formatted(), strong: false)], [Piece(text: chip.name, strong: true)],
        ]).pieces
    }

    private static func joined(_ words: [String]) -> String {
        guard words.count > 1 else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " " + Localized.text("and") + " " + words.last!
    }

    private static func unique(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.filter { seen.insert($0).inserted }
    }

    /// A line from a format whose places take the given runs of pieces: `%@` in order, and `%1$@`
    /// by number, for a language that puts them the other way round.
    static func line(_ kind: Kind, _ symbol: String, _ format: String, _ fills: [[Piece]]) -> PeerLine {
        var pieces: [Piece] = []
        var rest = Substring(format)
        var next = 0
        while let marker = rest.range(of: #"%([0-9]+\$)?@"#, options: .regularExpression) {
            let before = String(rest[..<marker.lowerBound])
            if !before.isEmpty { pieces.append(Piece(text: before, strong: false)) }
            let token = rest[marker]
            let index = token.count > 2 ? (Int(token.dropFirst().prefix { $0.isNumber }) ?? 1) - 1 : next
            if fills.indices.contains(index) { pieces += fills[index] }
            next += 1
            rest = rest[marker.upperBound...]
        }
        if !rest.isEmpty { pieces.append(Piece(text: String(rest), strong: false)) }
        return PeerLine(kind: kind, symbol: symbol, pieces: pieces)
    }
}
