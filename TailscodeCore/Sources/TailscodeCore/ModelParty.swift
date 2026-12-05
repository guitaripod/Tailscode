import CodingAgentKit
import Foundation

/// One of the six places a person keeps a model: the model at a level, taken as one decision, a
/// name if they gave it one, and the server it was filed on.
public struct PartySlot: Sendable, Hashable {
    public var preset: ModelPreset
    public var name: String?
    /// The server this slot runs on, by profile id. The same model through the same door is often
    /// offered by several servers, and which one a slot means is the person's to say: it is the
    /// server the model was picked on, or the one they chose since. Nil is a slot that follows
    /// their use (`ModelRoutes.choose`), which is what every slot filed before servers were kept
    /// is.
    public var home: String?

    public init(preset: ModelPreset, name: String? = nil, home: String? = nil) {
        self.preset = preset
        self.name = name
        self.home = home
    }
}

public enum PartyPlacement: Sendable, Equatable {
    case placed(Int)
    case full
}

/// The six models a person carries, on this device.
///
/// Six, always: the grid shows six places filled or hollow so its shape never moves under a thumb,
/// and order is the person's — slot one is ⌃⌥1, and a swipe along the pill walks the filled ones as
/// a ring. It starts empty on every client: a model is in the party because the person put it
/// there, never because it was already pinned. Pins and stars keep their own lists, which are the
/// box, and an empty party rings through the pins exactly as before there was one.
public enum ModelParty {
    public static let size = 6
    public static let nameLimit = 24
    static let storageKey = "tailscode.modelParty"
    static let seedRetiredKey = "tailscode.modelParty.seedRetired"
    public static let didChange = Notification.Name("tailscode.modelParty.didChange")

    private struct Entry: Codable {
        let model: String
        let effort: String
        let name: String?
        let home: String?
    }

    public static func slots() -> [PartySlot?] {
        retireSeedOnce()
        guard let raw = UserDefaults.standard.string(forKey: storageKey) else { return hollow }
        return decode(raw)
    }

    private static var hollow: [PartySlot?] { Array(repeating: nil, count: size) }

    private static func decode(_ raw: String) -> [PartySlot?] {
        let entries =
            raw.data(using: .utf8).flatMap { try? JSONDecoder().decode([Entry?].self, from: $0) }
            ?? []
        return (0..<size).map { index -> PartySlot? in
            guard index < entries.count, let entry = entries[index],
                let selection = ModelSelection(string: entry.model),
                let effort = PresetEffort(raw: entry.effort)
            else { return nil }
            return PartySlot(
                preset: ModelPreset(selection: selection, effort: effort), name: entry.name,
                home: entry.home)
        }
    }

    /// Early builds filled the party from the first six pins and stars on its first read, so a
    /// device that ran one holds models nobody chose. Once per device, a stored party that is
    /// exactly that fill (the current pins from slot one, in order, none named) is let go; one
    /// that differs in any slot was edited and stays.
    private static func retireSeedOnce() {
        guard !UserDefaults.standard.bool(forKey: seedRetiredKey) else { return }
        UserDefaults.standard.set(true, forKey: seedRetiredKey)
        guard let raw = UserDefaults.standard.string(forKey: storageKey) else { return }
        let held = decode(raw)
        let pins = ModelPresetStore.all().prefix(size).map { PartySlot(preset: $0) }
        let fill = (0..<size).map { $0 < pins.count ? pins[$0] : nil }
        guard held.contains(where: { $0 != nil }), held == fill else { return }
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    public static func slot(_ index: Int) -> PartySlot? {
        let all = slots()
        return all.indices.contains(index) ? all[index] : nil
    }

    /// The filled slots' presets, in slot order.
    public static func presets() -> [ModelPreset] {
        slots().compactMap { $0?.preset }
    }

    /// What a swipe along the pill and a step walk: the party, and while the party is empty the
    /// pins, exactly as before there was one.
    public static func ring() -> [ModelPreset] {
        let party = presets()
        return party.isEmpty ? ModelPresetStore.all() : party
    }

    /// The slot a chat running `model` at `effort` is in, if it is in one.
    public static func index(of model: ModelSelection?, effort: String?) -> Int? {
        slots().firstIndex { $0?.preset.matches(model: model, effort: effort) ?? false }
    }

    /// The name the person gave the slot a chat running `model` at `effort` is in. A slot holding
    /// exactly that pair answers, the one filed on `profileID` first, and answers with nothing
    /// when it was never named. A level no slot holds takes the name every slot of that model
    /// shares, so a model renamed once keeps its name as the level is stepped, and none where the
    /// slots of that model disagree or one of them is unnamed: then the names tell levels apart.
    public static func name(
        of model: ModelSelection?, effort: String?, on profileID: String? = nil
    ) -> String? {
        guard let model else { return nil }
        let held = slots().compactMap { $0 }.filter { $0.preset.selection == model }
        let exact = held.filter { $0.preset.matches(model: model, effort: effort) }
        if let first = exact.first {
            let filed = profileID.flatMap { id in exact.first { $0.home == id } }
            return (filed ?? first).name
        }
        let names = Set(held.map(\.name))
        guard names.count == 1, let shared = names.first else { return nil }
        return shared
    }

    /// Puts a model in the first hollow slot. The same model at the same level on the same server
    /// is never placed twice; and with six full nothing moves, so the surface can ask which one
    /// makes room. `home` is the server the model was picked on.
    @discardableResult
    public static func place(
        _ preset: ModelPreset, name: String? = nil, home: String? = nil
    ) -> PartyPlacement {
        var all = slots()
        if let existing = all.firstIndex(where: {
            $0?.preset == preset && ($0?.home == home || $0?.home == nil || home == nil)
        }) {
            return .placed(existing)
        }
        guard let hollow = all.firstIndex(where: { $0 == nil }) else { return .full }
        all[hollow] = PartySlot(preset: preset, name: normalized(name), home: filed(home))
        write(all)
        return .placed(hollow)
    }

    public static func replace(
        slot: Int, with preset: ModelPreset, name: String? = nil, home: String? = nil
    ) {
        var all = slots()
        guard all.indices.contains(slot) else { return }
        all[slot] = PartySlot(preset: preset, name: normalized(name), home: filed(home))
        write(all)
    }

    /// Files a slot on a server, or with nil lets it follow the person's use again.
    public static func setHome(slot: Int, _ profileID: String?) {
        var all = slots()
        guard all.indices.contains(slot), var held = all[slot] else { return }
        held.home = filed(profileID)
        all[slot] = held
        write(all)
    }

    /// Moves a slot to another place, the ones between closing up behind it: slot two dragged
    /// onto slot five leaves three, four and five one place earlier.
    public static func move(_ from: Int, to: Int) {
        var all = slots()
        guard all.indices.contains(from), all.indices.contains(to), from != to else { return }
        let held = all.remove(at: from)
        all.insert(held, at: to)
        write(all)
    }

    private static func filed(_ profileID: String?) -> String? {
        guard let profileID, !profileID.isEmpty else { return nil }
        return profileID
    }

    public static func release(slot: Int) {
        var all = slots()
        guard all.indices.contains(slot), all[slot] != nil else { return }
        all[slot] = nil
        write(all)
    }

    public static func rename(slot: Int, to name: String?) {
        var all = slots()
        guard all.indices.contains(slot), var held = all[slot] else { return }
        held.name = normalized(name)
        all[slot] = held
        write(all)
    }

    public static func setEffort(slot: Int, _ effort: PresetEffort) {
        var all = slots()
        guard all.indices.contains(slot), var held = all[slot] else { return }
        held.preset = ModelPreset(selection: held.preset.selection, effort: effort)
        all[slot] = held
        write(all)
    }

    /// Changes the door a slot goes through, keeping its level, its name and its server.
    public static func setSelection(slot: Int, _ selection: ModelSelection) {
        var all = slots()
        guard all.indices.contains(slot), var held = all[slot] else { return }
        held.preset = ModelPreset(selection: selection, effort: held.preset.effort)
        all[slot] = held
        write(all)
    }

    /// Two balls change places; a ball dropped on a hollow slot simply moves there.
    public static func swap(_ first: Int, _ second: Int) {
        var all = slots()
        guard all.indices.contains(first), all.indices.contains(second), first != second else {
            return
        }
        all.swapAt(first, second)
        write(all)
    }

    /// A name as it is kept: trimmed, one space between words, at most ``nameLimit`` characters,
    /// and nothing when nothing is left — which hands the card back to the model's own word.
    public static func normalized(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let words = raw.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        let joined = words.joined(separator: " ")
        guard !joined.isEmpty else { return nil }
        return String(joined.prefix(nameLimit)).trimmingCharacters(in: .whitespaces)
    }

    private static func write(_ slots: [PartySlot?]) {
        let entries = slots.map { slot in
            slot.map {
                Entry(
                    model: $0.preset.selection.rawValue, effort: $0.preset.effort.raw,
                    name: $0.name, home: $0.home)
            }
        }
        guard let data = try? JSONEncoder().encode(entries),
            let raw = String(data: data, encoding: .utf8)
        else { return }
        guard UserDefaults.standard.string(forKey: storageKey) != raw else { return }
        UserDefaults.standard.set(raw, forKey: storageKey)
        StoreNotice.post(didChange)
    }
}
