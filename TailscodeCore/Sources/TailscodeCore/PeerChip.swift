import CodingAgentKit
import Foundation

/// One model or one of their chats the person mentioned with `@`, as the composer holds it: an
/// atomic token in the box. A model's runs exactly what it names, the model through its door on its
/// server at its level, in its role; a chat's names that conversation, which the lead may read and
/// ask (docs/chat-links.md). The roster a send carries is these chips and nothing the client guessed.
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
    /// The conversation the chip stands for, nil for a model. Its `name` is the chat's whole title,
    /// and `model` and `label` are the chat's own.
    public var chat: PeerChatRef?

    public static let copyLimit = 4
    /// How much of a chat's title a chip shows.
    public static let titleLimit = 28

    public init(
        name: String, model: String, label: String, level: String? = nil, role: PeerRole = .work,
        copies: Int = 1, server: PeerServerRef, local: Bool = false, leadModel: Bool = false,
        chat: PeerChatRef? = nil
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
        self.chat = chat
    }

    /// What the chip says: "another Opus" for the lead's own model, a chat's title cut to
    /// ``titleLimit``, the name otherwise.
    public var shownName: String {
        if chat != nil { return Self.cut(name) }
        return leadModel ? Localized.text("another %@", name) : name
    }

    /// The name the face is picked by: a chat wears its model's, never one read out of its title.
    public var faceName: String { chat == nil ? name : label }

    /// A title no longer than a chip shows, ended where a word ends when one does near the limit.
    public static func cut(_ title: String) -> String {
        guard title.count > titleLimit else { return title }
        let head = title.prefix(titleLimit - 1)
        let whole = head.lastIndex(of: " ").map { head[..<$0] } ?? head
        let kept = whole.count >= titleLimit / 2 ? whole : head
        return kept.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–—.")) + "…"
    }

    /// The copies mark beside the name, nil for one.
    public var copiesMark: String? { copies > 1 ? "×\(copies)" : nil }

    /// The machine in small type, only when it is not the lead's: a chip on the lead's own server
    /// names no machine.
    public var machineMark: String? { server.address == nil ? nil : server.name }

    /// Whether two chips name the same model through the same door on the same server, which is
    /// one chip with copies rather than two, or the same chat, which is one chip.
    public func isSameModel(as other: PeerChip) -> Bool {
        guard chat == nil, other.chat == nil else {
            return chat?.sessionID == other.chat?.sessionID && server.id == other.server.id
        }
        return model == other.model && server.id == other.server.id && leadModel == other.leadModel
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

    /// A title as a handle: its first words, at most five and ``titleLimit`` characters, so the
    /// words a chat is called by in a message stay short enough to read.
    static func handle(ofTitle title: String) -> String {
        var kept = ""
        for (index, word) in handle(of: title).split(separator: "-").enumerated() {
            guard index < 5, kept.isEmpty || kept.count + 1 + word.count <= titleLimit else { break }
            kept += (kept.isEmpty ? "" : "-") + word.prefix(titleLimit)
        }
        return kept.isEmpty ? "chat" : kept
    }

    /// The handle the lead reads for each chip, in order. Two different models with one name get
    /// the machine appended to those not on the lead's server (`opus-arch`), and a pair that still
    /// collides is told apart by its place (`opus-2`), so every handle names one chip.
    public static func handles(_ chips: [PeerChip]) -> [String] {
        let bases = chips.map { $0.chat == nil ? handle(of: $0.name) : handle(ofTitle: $0.name) }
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
    /// limit, and `merged` names the chip that should flash; a new one is added at the end. A chat is
    /// one chat however often it is picked.
    public static func adding(_ chip: PeerChip, to chips: [PeerChip]) -> (chips: [PeerChip], merged: Int?) {
        guard let index = chips.firstIndex(where: { $0.isSameModel(as: chip) }) else {
            return (chips + [chip], nil)
        }
        guard chip.chat == nil else { return (chips, index) }
        var updated = chips
        updated[index].copies = min(updated[index].copies + 1, copyLimit)
        return (updated, index)
    }

    /// The roster a send carries, one entry per chip with its handle, and the grant the client got
    /// from each other server, by server id.
    /// - Parameter speaking: the chips the message is spoken to (``speaking(_:in:)``), which answer
    ///   in the chat themselves. Empty for a server that takes no guests.
    public static func roster(
        _ chips: [PeerChip], grants: [String: String] = [:], speaking: Set<Int> = []
    ) -> [PeerRosterEntry] {
        zip(chips, handles(chips)).enumerated().map { index, pair in
            let (chip, handle) = pair
            return PeerRosterEntry(
                handle: handle, name: chip.chat == nil ? chip.shownName : chip.name, server: chip.server,
                model: chip.model, label: chip.label,
                level: chip.level, role: chip.chat == nil ? chip.role : .ask, copies: chip.copies > 1 ? chip.copies : nil,
                grant: chip.server.address == nil ? nil : grants[chip.server.id], local: chip.local ? true : nil,
                chat: chip.chat, speaks: speaking.contains(index) ? true : nil)
        }
    }

    /// The chips a message is spoken to, by index: the models it opens with (docs/guests.md). "@opus
    /// why?" is put to Opus, who answers in the chat; "have @opus check it" is work the chat's own
    /// model hands out. Several copies, a checker and a chat are never spoken to.
    public static func speaking(_ chips: [PeerChip], in words: String) -> Set<Int> {
        let opening = Set(PeerMark.opening(words, handles: handles(chips)))
        return Set(zip(chips.indices, zip(chips, handles(chips))).compactMap { index, pair in
            let (chip, handle) = pair
            let speaks = chip.chat == nil && chip.copies == 1 && chip.role != .check && opening.contains(handle)
            return speaks ? index : nil
        })
    }

    /// The chip that puts the next words to a guest already in the conversation, the way it was
    /// brought in.
    /// - Parameter servers: what this device holds, for the guest's own server and its row there.
    public init(guest: ChatSpeaker, servers: [PeerServerCatalog]) {
        let server = servers.first { $0.server.id == guest.server }?.server
            ?? servers.first { $0.server.name == guest.machine }?.server
            ?? PeerServerRef(id: guest.server, name: guest.machine)
        let called = Self.called(guest.name)
        self.init(
            name: called.name, model: guest.model, label: called.name, level: guest.level, server: server,
            local: guest.local == true, leadModel: called.another)
    }

    /// The chip a roster entry was made from, for a message that comes back to the box unsent.
    public init(_ entry: PeerRosterEntry) {
        let called = entry.chat == nil ? Self.called(entry.name) : (name: entry.name, another: false)
        self.init(
            name: called.name, model: entry.model, label: entry.label ?? called.name, level: entry.level, role: entry.role,
            copies: entry.copies ?? 1, server: entry.server, local: entry.local == true, leadModel: called.another,
            chat: entry.chat)
    }

    /// A name as it went out, taken back apart: "another Opus" is Opus beside a lead of the same model.
    /// Read as a name of its own it would be a second model with a conversation of its own.
    private static func called(_ shown: String) -> (name: String, another: Bool) {
        let mark = "\u{1}"
        let parts = Localized.text("another %@", mark).components(separatedBy: mark)
        guard parts.count == 2, shown.count > parts[0].count + parts[1].count, shown.hasPrefix(parts[0]),
            shown.hasSuffix(parts[1])
        else { return (shown, false) }
        return (String(shown.dropFirst(parts[0].count).dropLast(parts[1].count)), true)
    }

    /// The chats a roster names on each other server, by server id: what that server's grant for
    /// this conversation opens, beside runs of its models. A server named only for its models has
    /// an empty list, so asking for every key asks each server once.
    public static func chatsByServer(_ roster: [PeerRosterEntry]) -> [(server: PeerServerRef, chats: [String])] {
        var order: [PeerServerRef] = []
        var chats: [String: [String]] = [:]
        for entry in roster where entry.server.address != nil {
            if chats[entry.server.id] == nil { order.append(entry.server) }
            chats[entry.server.id, default: []] += [entry.chat?.sessionID].compactMap { $0 }
        }
        return order.map { ($0, chats[$0.id] ?? []) }
    }
}
