import Foundation

/// One way to press something, as caps: the strokes one after another, each the caps held together.
public struct KeyLegend: Hashable, Sendable {
    public let strokes: [[String]]
    /// The cap a run of numbered keys ends on, for nine actions read as one: `1` to `9`.
    public let through: String?

    public init(strokes: [[String]], through: String? = nil) {
        self.strokes = strokes
        self.through = through
    }

    init(_ chords: [KeyChord], on platform: SummonPlatform) {
        self.init(strokes: chords.map { $0.caps(on: platform) })
    }

    /// The legend as a screen reader says it.
    public var spoken: String {
        let keys = strokes.map { $0.joined(separator: " ") }.joined(separator: ", ")
        return through.map { "\(keys) – \($0)" } ?? keys
    }
}

/// The sheet under `?`. With nothing typed it is a card to read: every key that does something, and
/// vim's own when the prompt box speaks it. A few letters turn it into a way to do anything by name,
/// whether it has a key or not.
public struct KeySheet: Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        /// The heading it stands under, for a row shown away from it.
        public let group: String
        /// Every way to press it, the first one first. Empty for an action no key is on.
        public let legends: [KeyLegend]
        /// What choosing the row does, or nothing for one that only says what a key means.
        public let action: KeyAction?
    }

    public struct Section: Equatable, Sendable {
        public let title: String
        public let rows: [Row]
    }

    public let sections: [Section]
    private let entries: [Entry]

    /// `held` is the key of the platform's own menu bar for a shortcut, as caps, which stands after
    /// the ones a person can move.
    public init(
        keys: ShortcutSet, vim: Bool, platform: SummonPlatform, held: (String) -> [String]? = { _ in nil }
    ) {
        let definitions = ShortcutRegistry.all.filter { !ShortcutSet.unavailable.contains($0.id) }
        let bound = Dictionary(grouping: keys.bindings, by: \.id)
        let rows = definitions.map { definition in
            let chords = (bound[definition.id] ?? []).map(\.chords)
            let own = held(definition.id).map { [KeyLegend(strokes: [$0])] } ?? []
            return Row(
                id: definition.id, title: definition.title, group: definition.category.title,
                legends: (chords.map { KeyLegend($0, on: platform) } + own).reduce(into: []) { legends, legend in
                    if !legends.contains(legend) { legends.append(legend) }
                },
                action: definition.action)
        }
        let grammar = vim ? VimReference.sections(on: platform) : []
        let commands = vim ? VimReference.commands : []
        sections =
            ShortcutCategory.allCases.compactMap { category in
                let members = zip(definitions, rows).filter { $0.0.category == category && !$0.1.legends.isEmpty }
                return members.isEmpty ? nil : Section(title: category.title, rows: Self.folded(members.map(\.1)))
            } + grammar + (vim ? [VimReference.commandSection(of: rows)] : [])
        entries =
            rows.map { row in
                Entry(
                    row, spellings: (bound[row.id] ?? []).map(\.chords),
                    commands: commands.first { $0.does == row.id }?.names ?? [])
            } + grammar.flatMap { section in section.rows.map { Entry($0, spellings: [], commands: []) } }
    }

    /// Every action there is, one row for each, in the order they are written down.
    var everything: [Row] { entries.map(\.row) }

    /// What answers to a few typed words, the closest first: by name, by the group it is in, by the
    /// very key it is on, or by what vim calls it.
    public func found(_ query: String) -> [Row] { weighed(query, naming: false).map(\.row) }

    /// The same with how well each answers. While `naming`, one letter is the start of a name and
    /// never the key that is written with it.
    func weighed(_ query: String, naming: Bool) -> [(row: Row, weight: Int)] {
        let typed = NameMatch.typed(query)
        guard !typed.words.isEmpty else { return [] }
        let pressed = naming && typed.whole.count == 1 ? nil : typed.whole
        return entries.enumerated()
            .compactMap { index, entry in entry.weight(of: typed.words, pressed: pressed).map { (entry.row, $0, index) } }
            .sorted { ($1.1, $0.2) < ($0.1, $1.2) }
            .map { (row: $0.0, weight: $0.1) }
    }

    /// Nine numbered actions on nine numbered keys are one line of a card, not nine.
    private static func folded(_ rows: [Row]) -> [Row] {
        var out: [Row] = []
        var rest = rows[...]
        while let first = rest.first {
            var run = [first]
            for row in rest.dropFirst() {
                guard row.follows(run[run.count - 1]) else { break }
                run.append(row)
            }
            rest = rest.dropFirst(run.count)
            out += run.count > 2 ? [first.standing(for: run)] : run
        }
        return out
    }

    private struct Entry: Sendable {
        let row: Row
        private let name: NameMatch
        private let spellings: Set<String>
        private let commands: [VimReference.CommandName]

        init(_ row: Row, spellings chords: [[KeyChord]], commands: [VimReference.CommandName]) {
            self.row = row
            self.commands = commands
            name = NameMatch(title: row.title, note: row.group)
            let caps = row.legends.flatMap { legend in
                [
                    legend.strokes.map { $0.joined(separator: "+") }.joined(separator: " "),
                    legend.strokes.map { $0.joined() }.joined(),
                ]
            }
            spellings = Set(chords.flatMap { [KeySpec.display($0), KeySpec.spec($0)] } + caps)
        }

        /// How well the row answers, or nothing when one of the words is nowhere in it.
        func weight(of words: [String], pressed: String?) -> Int? {
            if let pressed, isOn(pressed) { return 1000 }
            if words.count == 1, commands.contains(where: { $0.answers(to: words[0]) }) { return 900 }
            return name.weight(of: words)
        }

        private func isOn(_ key: String) -> Bool {
            spellings.contains(key) || spellings.contains { $0.count > 1 && $0.lowercased() == key.lowercased() }
        }
    }
}

extension KeySheet.Row {
    private var number: Int? {
        switch action {
        case .preset(let number), .openChat(let number): return number
        default: return nil
        }
    }

    /// The keys held or pressed before the number this action is on, or nothing when it is not on
    /// its own number and nothing else.
    private var stem: [[String]]? {
        guard let number, legends.count == 1, var strokes = Optional(legends[0].strokes),
            strokes.last?.last == "\(number)"
        else { return nil }
        strokes[strokes.count - 1].removeLast()
        return strokes
    }

    private func name(_ first: Int, _ last: Int) -> String {
        if case .preset = action { return Localized.text("Pinned model and level %d to %d", first, last) }
        return Localized.text("Open chat %d to %d in the list", first, last)
    }

    /// Whether this is the same action as the one before it, one number on, on the next number key.
    fileprivate func follows(_ before: Self) -> Bool {
        guard let number, let previous = before.number, number == previous + 1, let stem else { return false }
        return stem == before.stem && name(1, 2) == before.name(1, 2)
    }

    /// One row that speaks for a run of them, which this one begins.
    fileprivate func standing(for run: [Self]) -> Self {
        guard let first = number, let last = run.last?.number else { return self }
        return Self(
            id: id, title: name(first, last), group: group,
            legends: [KeyLegend(strokes: legends[0].strokes, through: "\(last)")], action: nil)
    }
}
