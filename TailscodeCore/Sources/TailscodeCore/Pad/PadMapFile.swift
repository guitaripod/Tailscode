import Foundation

/// `controller.json`, beside `keybindings.json` and written the same way: an edit changes only the actions it
/// is about, and notes, and names from a newer build, come back out as they went in.
public enum PadMapFile {
    public enum Change: Equatable, Sendable {
        case bind([String])
        case restoreDefault
    }

    public enum Failure: Error, Equatable, Sendable {
        /// The file is there and is not a JSON object. Writing over it would destroy what somebody typed.
        case unreadable
    }

    public static var url: URL { ShortcutSet.configURL.deletingLastPathComponent().appendingPathComponent("controller.json") }

    public static func load() -> PadMap {
        guard let data = try? Data(contentsOf: url) else { return .standard }
        let (overrides, issues) = parse(data)
        return PadMap.build(overrides: overrides, said: issues)
    }

    /// What the file says, and what is wrong with it.
    public static func parse(_ data: Data) -> (overrides: [String: [String]], issues: [String]) {
        guard let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ([:], [Localized.text("controller.json is not valid JSON")])
        }
        var overrides: [String: [String]] = [:]
        var issues: [String] = []
        for (id, value) in parsed.sorted(by: { $0.key < $1.key }) where !id.hasPrefix("_") {
            guard PadRegistry.definition(id) != nil else {
                issues.append(Localized.text("unknown controller action \"%@\"", id))
                continue
            }
            switch value {
            case let spec as String: overrides[id] = spec.isEmpty ? [] : [spec]
            case let specs as [String]: overrides[id] = specs
            case is NSNull: overrides[id] = []
            default: issues.append(Localized.text("\"%@\" must be a string, a list or null", id))
            }
        }
        return (overrides, issues)
    }

    /// The bytes the file should hold after `changes`. Giving an action its own buttons back takes its name out
    /// of the file, so nothing is pinned that the app already says.
    public static func applying(_ changes: [String: Change], to existing: Data?) throws -> Data {
        var object = starter
        if let existing, !existing.isEmpty {
            guard let parsed = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] else { throw Failure.unreadable }
            object = parsed
        }
        for (id, change) in changes {
            switch change {
            case .restoreDefault: object[id] = nil
            case .bind(let specs): object[id] = written(specs)
            }
        }
        return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// How buttons stand in the file: one as a word, several as a list, none as null.
    private static func written(_ specs: [String]) -> Any {
        switch specs.count {
        case 0: return NSNull()
        case 1: return specs[0]
        default: return specs
        }
    }

    public static func write(_ changes: [String: Change]) throws {
        guard !changes.isEmpty else { return }
        let data = try applying(changes, to: try? Data(contentsOf: url))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// What the file starts out as: how to write it and what everything is on, and nothing bound.
    private static var starter: [String: Any] {
        [
            "_readme": [
                "Settings → Controller gives an action a button by pressing it; this file is the same thing as text.",
                "By name: \"chat.new\": \"y\", a list for several buttons, null for none.",
                "Buttons: a b x y up down left right l1 r1 l2 r2 l3 r3 menu options share p1 p2 p3 p4.",
                "\"hold+y\" is y held down, \"l1+a\" is a pressed while l1 is down.",
                "Keep one to some places: \"chat,asking:hold+y\" (list, chat, sheet, writing, asking, terminal, colosseum, raid).",
                "Names starting with _ are ignored. _defaults shows every action as shipped.",
            ],
            "_defaults": Dictionary(
                uniqueKeysWithValues: PadRegistry.all.map { definition -> (String, Any) in
                    (definition.id, written(definition.defaults))
                }),
        ]
    }
}
