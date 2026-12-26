import Foundation

extension MarkLooks {
    /// A few out of every set, each given to one model, as somebody does it over time: what the demo world wears, and
    /// by that every picture of the app. The newest choice stands last, and a model nobody singled out keeps its own.
    public static let mixed = given(mix)

    /// The mix with models nobody makes given theirs last, so that they head the list of what a person chose: what a
    /// store's picture of the Avatars page shows, where no company's name stands beside a character under a headline
    /// about characters.
    public static let mixedLocal = given(mix + local)

    private static func given(_ choices: [(id: String, name: String, avatar: BrandMark)]) -> MarkLooks {
        var looks = MarkLooks.automatic
        for (id, name, avatar) in choices {
            looks.set(MarkChoice(mark: avatar), for: .model(id: id, name: name, maker: nil))
        }
        return looks
    }

    /// The looks a staged picture names: a pack worn whole, `mix`, `local`, or `cast` for the app's own alone.
    public static func staged(_ name: String) -> MarkLooks? {
        if name == "mix" { return .mixed }
        if name == "local" { return .mixedLocal }
        if name == "cast" { return .automatic }
        guard let pack = AvatarPack(rawValue: name) else { return nil }
        var looks = MarkLooks.automatic
        looks.pack = pack
        return looks
    }

    private static let mix: [(id: String, name: String, avatar: BrandMark)] = [
        ("deepseek-v4-pro", "DeepSeek V4 Pro", .starGreenRook),
        ("deepseek-reasoner", "DeepSeek Reasoner", .starGreenRook),
        ("kimi-k3", "Kimi K3", .jadeBishop),
        ("z-ai/glm-5-air:free", "GLM-5 Air", .roseKoi),
        ("qwen3-coder:30b", "Qwen3 Coder", .rubyKnight),
        ("claude-opus-5", "Opus 5", .roseDragon),
        ("qwen3:14b", "Qwen3 14B", .jadeRook),
        ("claude-haiku-4-5", "Haiku 4.5", .snowHare),
        ("qwen3-coder-30b-a3b", "Bolt", .starRedKnight),
        ("claude-opus-4-8", "Opus 4.8", .indigoDragon),
        ("gpt-5.1-codex", "GPT-5.1 Codex", .moonshot),
        ("claude-sonnet-5", "Sonnet 5", .ivoryQueen),
        ("claude-fable-5", "Fable 5", .starBlackKing),
        ("qwen3.6-27b", "Pennyroyal", .fernOwl),
    ]

    private static let local: [(id: String, name: String, avatar: BrandMark)] = [
        ("tamarind-3b", "Tamarind 3B", .roseKoi),
        ("fern-9b", "Fern 9B", .starGreenRook),
        ("wren-4b", "Wren 4B", .byteDance),
        ("cinder-12b", "Cinder 12B", .rubyKnight),
        ("foxglove-120b", "Foxglove 120B", .indigoDragon),
        ("saffron-24b", "Saffron 24B", .jadeRook),
        ("quill-7b", "Quill 7B", .snowHare),
        ("clover-70b", "Clover 70B", .starBlackKing),
        ("thistle-8b", "Thistle 8B", .roseDragon),
        ("harbor-32b", "Harbor 32B", .ivoryQueen),
        ("bramble-14b", "Bramble 14B", .moonshot),
        ("bolt-30b", "Bolt 30B", .starRedKnight),
        ("marigold-27b", "Marigold 27B", .fernOwl),
    ]
}

extension MarkCatalog {
    /// What the person gave an avatar or a decoration of its own, the newest first, or nil where they gave none. A
    /// collection grows one model at a time, so it stands at the head of the Avatars page and never in a fold.
    public func given(in looks: MarkLooks = .current) -> Section? {
        let listed = Dictionary(sections.flatMap(\.subjects).map { ($0.id, $0) }) { first, _ in first }
        let models = looks.models.reversed().map { held in
            let subject = MarkSubject.model(id: held.id, name: held.name, maker: BrandMark.maker(id: held.id, name: held.name))
            return listed[subject.id] ?? subject
        }
        let houses = looks.houses.keys.sorted { $0.company.localizedCaseInsensitiveCompare($1.company) == .orderedAscending }
        let subjects = models + houses.map(MarkSubject.house)
        guard !subjects.isEmpty else { return nil }
        return Section(id: Self.givenID, title: AvatarWords.given, footer: nil, subjects: subjects)
    }

    public static let givenID = "given"
}
