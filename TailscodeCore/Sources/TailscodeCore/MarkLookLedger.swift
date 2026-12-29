import CodingAgentKit
import Foundation

/// The chosen icons as a person's devices share them: every choice on its own, under the thing it was
/// made for, with the moment it was made.
///
/// A choice this version cannot read, a character that came with a later one, stays in here as it was
/// written and goes on to the next device, so an older app in between never loses it.
struct MarkLookLedger: Sendable, Equatable {
    static let shelf = "icons"

    var choices: [String: SharedChoice]

    init(choices: [String: SharedChoice] = [:]) {
        self.choices = choices
    }

    /// What is stored on this device. Icons chosen before devices shared them have no moment, so they
    /// count as older than any that has one: they are kept where nothing else was chosen, and never
    /// undo a choice made since.
    init(shared: Data?, looks: Data?) {
        if let shared, let read = try? JSONDecoder().decode([String: SharedChoice].self, from: shared) {
            self.init(choices: read)
            return
        }
        self.init()
        guard let looks, let old = try? JSONDecoder().decode(MarkLooks.self, from: looks) else { return }
        record(from: .automatic, to: old, now: Date(timeIntervalSince1970: 0))
    }

    private static let cornerKey = "corner"
    private static let packKey = "pack"
    /// What the person counts limits and costs in (``QuotaUnit``). It is no icon, and it travels here
    /// because this is the shelf every server already keeps.
    private static let unitKey = "unit"
    private static let modelPrefix = "model:"
    private static let housePrefix = "house:"

    /// A choice for one model, with the name it goes by.
    private struct ModelWords: Codable {
        let name: String
        let choice: MarkChoice
    }

    /// Files what changed between two readings of the choices. Taking all of them back takes back the
    /// ones this version cannot read as well.
    mutating func record(from before: MarkLooks, to after: MarkLooks, now: Date = Date()) {
        guard !after.isAutomatic else {
            for (key, held) in choices where held.value != nil && key != Self.unitKey { put(nil, at: key, now) }
            return
        }
        let held = Dictionary(before.models.map { ($0.id, $0) }) { first, _ in first }
        for model in after.models where held[model.id] != model {
            put(Self.words(ModelWords(name: model.name, choice: model.choice)), at: Self.modelPrefix + model.id, now)
        }
        for id in Set(held.keys).subtracting(after.models.map(\.id)) { put(nil, at: Self.modelPrefix + id, now) }
        for house in Set(before.houses.keys).union(after.houses.keys) where before.houses[house] != after.houses[house] {
            put(after.houses[house].flatMap(Self.words), at: Self.housePrefix + house.rawValue, now)
        }
        if before.corner != after.corner { put(after.corner.rawValue, at: Self.cornerKey, now) }
        if before.pack != after.pack { put(after.pack?.rawValue, at: Self.packKey, now) }
    }

    private mutating func put(_ value: String?, at key: String, _ now: Date) {
        choices[key] = .made(value, over: choices[key], now: now)
    }

    var unit: QuotaUnit {
        choices[Self.unitKey]?.value.flatMap { Self.read(QuotaUnit.self, $0) } ?? .standard
    }

    mutating func record(unit: QuotaUnit, now: Date = Date()) {
        put(unit == .standard ? nil : Self.words(unit), at: Self.unitKey, now)
    }

    /// The choices this version can read.
    var looks: MarkLooks {
        var models: [(at: Int, model: MarkLooks.Model)] = []
        var houses: [BrandMark: MarkChoice] = [:]
        for (key, held) in choices {
            guard let value = held.value else { continue }
            if key.hasPrefix(Self.modelPrefix), let words = Self.read(ModelWords.self, value), !words.choice.isAutomatic {
                let id = String(key.dropFirst(Self.modelPrefix.count))
                models.append((held.at, MarkLooks.Model(id: id, name: words.name, choice: words.choice)))
            } else if let house = BrandMark(rawValue: String(key.dropFirst(Self.housePrefix.count))),
                key.hasPrefix(Self.housePrefix), let choice = Self.read(MarkChoice.self, value), !choice.isAutomatic
            {
                houses[house] = choice
            }
        }
        models.sort { $0.at != $1.at ? $0.at < $1.at : $0.model.id < $1.model.id }
        return MarkLooks(
            models: models.map(\.model), houses: houses,
            corner: choices[Self.cornerKey]?.value.flatMap(MarkCorner.init(rawValue:)) ?? .agent,
            pack: choices[Self.packKey]?.value.flatMap(AvatarPack.init(rawValue:)))
    }

    /// Written with its keys in order, so the same choice is the same words on every device.
    private static func words<T: Encodable>(_ value: T) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) }
    }

    private static func read<T: Decodable>(_ type: T.Type, _ words: String) -> T? {
        try? JSONDecoder().decode(type, from: Data(words.utf8))
    }
}
