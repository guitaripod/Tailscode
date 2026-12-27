import Foundation

/// What the model has written for a page so far. It grows while it is written, a word at a time,
/// and is kept once it is whole.
public struct JournalTelling: Codable, Sendable, Equatable {
    public struct Line: Codable, Sendable, Equatable {
        public var text: String
        public var kind: JournalKind?
        /// The piece's weight when this was written (`JournalPage.Piece.weight`).
        public var weight: Int

        public init(text: String, kind: JournalKind? = nil, weight: Int = 0) {
            self.text = text
            self.kind = kind
            self.weight = weight
        }

        /// Whether the piece is still the one this was written about: a chat that has gone on has
        /// more to say, and one more commit to forty is not more.
        func stillTells(_ piece: JournalPage.Piece) -> Bool {
            abs(piece.weight - weight) < (piece.changes.isEmpty ? 1 : max(1, piece.weight / 5))
        }
    }

    public var headline: String?
    /// The piece the headline is about.
    public var lead: String?
    public var lede: String?
    public var names: [String]
    public var lines: [String: Line]
    public var writer: String
    public var place: String
    public var language: String
    public var writtenAt: Date

    public init(
        headline: String? = nil, lead: String? = nil, lede: String? = nil, names: [String] = [],
        lines: [String: Line] = [:], writer: String, place: String, language: String, writtenAt: Date
    ) {
        self.headline = headline
        self.lead = lead
        self.lede = lede
        self.names = names
        self.lines = lines
        self.writer = writer
        self.place = place
        self.language = language
        self.writtenAt = writtenAt
    }

    public var isEmpty: Bool { headline == nil && lede == nil && lines.isEmpty }
}

/// The pages already written, kept so a day is written once: a day that is over never changes, and
/// today is written on from where it was. A file a page, holding the model's own sentences and the
/// ids of the chats they are about.
public struct JournalShelf: Sendable {
    public static let standard = JournalShelf(
        folder: (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("Tailscode", isDirectory: true)
            .appendingPathComponent("journal", isDirectory: true))

    static let keep: TimeInterval = 120 * 86_400
    static let cap = 2 << 20

    private let folder: URL

    public init(folder: URL) { self.folder = folder }

    private func file(_ span: JournalSpan) -> URL { folder.appendingPathComponent(span.key + ".json") }

    public func telling(_ span: JournalSpan, language: String) -> JournalTelling? {
        let file = file(span)
        guard let data = try? Data(contentsOf: file),
            let telling = try? JSONDecoder().decode(JournalTelling.self, from: data), telling.language == language
        else { return nil }
        CacheDiet.used(file)
        return telling
    }

    public func keep(_ telling: JournalTelling, for span: JournalSpan) {
        guard !telling.isEmpty, let data = try? JSONEncoder().encode(telling) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(span), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    public func forget(_ span: JournalSpan) { try? FileManager.default.removeItem(at: file(span)) }

    public func prune(now: Date = Date()) { CacheDiet.prune(folder, keep: Self.keep, cap: Self.cap, now: now) }
}
