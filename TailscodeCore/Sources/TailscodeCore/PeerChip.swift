import CodingAgentKit
import Foundation

/// One model the person mentioned with `@`, as the composer holds it: an atomic token in the box
/// that runs exactly what it names, the model through its door on its server at its level, in its
/// role. The roster a send carries is these chips and nothing the client guessed.
public struct PeerChip: Sendable, Hashable, Codable {
    /// The name the chip shows: the party slot's name or the model's word.
    public var name: String
    /// The model as the peer's bridge takes it: `opus`, or an agent's `codex/gpt-6.3-astra`.
    public var model: String
    /// The model with its door, as the person reads it: "GPT-6.3 Astra via Codex".
    public var label: String
    public var level: String?
    public var role: PeerRole
    /// How many of it run, 1 to ``copyLimit``: each copy is its own run and chat.
    public var copies: Int
    public var server: PeerServerRef
    /// The model runs on the machine itself, so its runs cost nothing.
    public var local: Bool
    /// The chip names another instance of the lead's own model.
    public var leadModel: Bool

    public static let copyLimit = 4

    public init(
        name: String, model: String, label: String, level: String? = nil, role: PeerRole = .work,
        copies: Int = 1, server: PeerServerRef, local: Bool = false, leadModel: Bool = false
    ) {
        self.name = name
        self.model = model
        self.label = label
        self.level = level
        self.role = role
        self.copies = min(max(copies, 1), Self.copyLimit)
        self.server = server
        self.local = local
        self.leadModel = leadModel
    }

    /// What the chip says: "another Opus" for the lead's own model, its name otherwise.
    public var shownName: String { leadModel ? Localized.text("another %@", name) : name }

    /// The copies mark beside the name, nil for one.
    public var copiesMark: String? { copies > 1 ? "×\(copies)" : nil }

    /// The machine in small type, only when it is not the lead's: a chip on the lead's own server
    /// names no machine.
    public var machineMark: String? { server.address == nil ? nil : server.name }

    /// Whether two chips name the same model through the same door on the same server, which is
    /// one chip with copies rather than two.
    public func isSameModel(as other: PeerChip) -> Bool {
        model == other.model && server.id == other.server.id && leadModel == other.leadModel
    }

    /// A name as a handle: lower case, a hyphen for every run of spaces, and nothing a lead could
    /// misread as punctuation.
    public static func handle(of name: String) -> String {
        var handle = ""
        var gap = false
        for character in name.lowercased() {
            if character.isLetter || character.isNumber || character == "." {
                if gap, !handle.isEmpty { handle.append("-") }
                handle.append(character)
                gap = false
            } else {
                gap = true
            }
        }
        while handle.hasSuffix(".") { handle.removeLast() }
        return handle.isEmpty ? "peer" : handle
    }

    /// The handle the lead reads for each chip, in order. Two different models with one name get
    /// the machine appended to those not on the lead's server (`opus-arch`), and a pair that still
    /// collides is told apart by its place (`opus-2`), so every handle names one chip.
    public static func handles(_ chips: [PeerChip]) -> [String] {
        let bases = chips.map { handle(of: $0.name) }
        var counts: [String: Int] = [:]
        for base in bases { counts[base, default: 0] += 1 }
        var handles = chips.indices.map { index -> String in
            let base = bases[index]
            guard counts[base, default: 0] > 1, let machine = chips[index].machineMark else { return base }
            return base + "-" + handle(of: machine)
        }
        var seen: [String: Int] = [:]
        for index in handles.indices {
            let taken = seen[handles[index], default: 0]
            seen[handles[index]] = taken + 1
            if taken > 0 { handles[index] += "-\(taken + 1)" }
        }
        return handles
    }

    /// The chips after the person picks `chip`: a model already in the box gains a copy, up to the
    /// limit, and `merged` names the chip that should flash; a new one is added at the end.
    public static func adding(_ chip: PeerChip, to chips: [PeerChip]) -> (chips: [PeerChip], merged: Int?) {
        guard let index = chips.firstIndex(where: { $0.isSameModel(as: chip) }) else {
            return (chips + [chip], nil)
        }
        var updated = chips
        updated[index].copies = min(updated[index].copies + 1, copyLimit)
        return (updated, index)
    }

    /// The roster a send carries, one entry per chip with its handle, and the grant the client got
    /// from each other server, by server id.
    public static func roster(_ chips: [PeerChip], grants: [String: String] = [:]) -> [PeerRosterEntry] {
        zip(chips, handles(chips)).map { chip, handle in
            PeerRosterEntry(
                handle: handle, name: chip.shownName, server: chip.server, model: chip.model, label: chip.label,
                level: chip.level, role: chip.role, copies: chip.copies > 1 ? chip.copies : nil,
                grant: chip.server.address == nil ? nil : grants[chip.server.id], local: chip.local ? true : nil)
        }
    }
}
