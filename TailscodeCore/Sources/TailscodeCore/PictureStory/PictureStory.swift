import Foundation

/// A turn's pictures as a story: a few scenes, each named for what came of it, with the one picture
/// that shows where it ended up in front and the way there small beside it.
///
/// An agent looks at one picture between two sentences, so a feed of a day's work is hundreds of
/// headings over single squares. The code cuts them into scenes where the agent spoke, and the model
/// inside the device reads what was said around each and names what came of it (`PictureStoryAsk`). The
/// names are the model's; every picture, count, order and time is the turn's own, and with no model
/// the same page stands on the agent's own words.
///
/// It is a beta (`BetaFeature.pictureStory`), and only where a device has a model of its own: a server's
/// is never asked, since it would be at work for every page that opens.
public struct PictureStory: Sendable, Equatable {
    public struct Scene: Sendable, Equatable, Codable {
        public let says: String
        /// What was noticed in these pictures and what became of it.
        public let saw: String?
        /// The pictures of the scene, as places in the turn's own order.
        public let from: Int
        public let to: Int
        /// The picture that shows where the scene ended up.
        public let lead: Int
        /// The first version in the scene of the picture `lead` is the last of.
        public let before: Int?
        public let isModelWritten: Bool

        public var count: Int { to - from + 1 }
        public var pictures: ClosedRange<Int> { from...to }
        /// The scene's identity while its turn grows: where it begins never moves.
        public var id: Int { from }
    }

    public let title: String?
    public let now: String?
    /// In the order the agent worked.
    public let scenes: [Scene]
    /// Which model wrote the words and where, or is reading for them now; nil while they are the
    /// agent's own and nobody reads.
    public let byline: String?
    /// Whether a model is reading some of the turn now.
    public let isWriting: Bool

    public static let empty = PictureStory(title: nil, now: nil, scenes: [], byline: nil, isWriting: false)

    static func byline(_ writer: String, _ place: String) -> String {
        NeuralGistWords.mark + " " + NeuralGistWords.byline(writer: writer, place: place)
    }

    /// Whether a turn has enough behind it for a story: fewer pictures than this are seen at a glance.
    public static let fewestPictures = 5

    public static func isWorthTelling(_ feed: PictureFeed) -> Bool {
        feed.count >= fewestPictures && feed.sections.count > 1
    }

    /// What a beta report says of a page: its size and who named it, never a word of it.
    public func reportLines(pictures: Int) -> [String] {
        ["Pictures: \(pictures)", "Scenes: \(scenes.count)", "Named by: \(byline ?? "the agent's own words")"]
    }

    /// The page with no model: the scenes the code cuts, named by what the agent said as each began.
    public static func outline(of feed: PictureFeed) -> PictureStory {
        let reel = PictureReel(feed)
        return PictureStory(
            title: nil, now: nil, scenes: reel.chapters.flatMap { reel.outline($0) }, byline: nil,
            isWriting: false)
    }
}

/// The words beside a scene that no model writes.
public enum PictureStoryWords {
    /// The page's own name beside the plain squares it can be left for.
    public static var story: String { Localized.text("Story") }
    /// What a client that has no story yet says in its place.
    public static var comingToLinux: String { Localized.text("Story is coming to Linux") }
    public static var before: String { Localized.text("Before") }
    public static var after: String { Localized.text("After") }
    public static var fewer: String { Localized.text("Show less") }
    public static func more(_ count: Int) -> String { "+\(count)" }
    public static func spokenMore(_ count: Int) -> String { Localized.text("Show %@ more", "\(count)") }

    /// "14 pictures · 18:10", counted and read off the turn.
    public static func meta(count: Int, at date: Date) -> String {
        let counted = PictureGalleryReading.label(count: count)
        guard date > .distantPast else { return counted }
        return counted + " \u{00B7} " + date.formatted(date: .omitted, time: .shortened)
    }
}

/// A turn's pictures in one line, with what was said between them, and where a long turn is cut so
/// that a model reads it a stretch at a time. The cuts are found from the first picture on, so a turn
/// that grows only ever adds to its last stretch and what was told of the others stands.
struct PictureReel: Sendable {
    struct Frame: Sendable {
        let picture: SeenPicture
        /// What the agent said just before it, where it is the first picture after those words.
        let said: String?
        let at: Date
    }

    /// The pictures a stretch holds before it is cut where the agent next speaks, and at the most.
    static let roomy = 64
    static let most = 96
    static let roomyLength = 9_000
    static let mostLength = 13_000

    let frames: [Frame]
    let chapters: [ClosedRange<Int>]

    init(_ feed: PictureFeed) {
        frames = feed.sections.flatMap { section in
            section.pictures.enumerated().map { index, picture in
                Frame(picture: picture, said: index == 0 ? section.words : nil, at: section.at)
            }
        }
        var cuts: [ClosedRange<Int>] = []
        var start = 0
        var length = 0
        for (index, frame) in frames.enumerated() {
            let held = index - start
            let speaks = frame.said != nil
            if held > 0,
                held >= Self.most || length >= Self.mostLength
                    || (speaks && (held >= Self.roomy || length >= Self.roomyLength))
            {
                cuts.append(start...(index - 1))
                start = index
                length = 0
            }
            length += min(frame.said?.count ?? 0, PictureStoryAsk.saidLimits[0]) + 70
        }
        if start < frames.count { cuts.append(start...(frames.count - 1)) }
        chapters = cuts
    }

    /// The most scenes a stretch is told in. A turn read in several stretches has fewer to each, so a
    /// day's work is not a page of forty headings.
    func most(_ chapter: ClosedRange<Int>) -> Int {
        let most: Int
        switch chapter.count {
        case ..<4: most = 1
        case ..<8: most = 2
        case ..<14: most = 3
        case ..<24: most = 4
        case ..<40: most = 5
        case ..<70: most = 6
        default: most = 7
        }
        return chapters.count > 1 ? min(most, 4) : most
    }

    /// The scenes the code cuts a stretch into: about even shares, each beginning where the agent said
    /// something.
    func parts(_ chapter: ClosedRange<Int>) -> [ClosedRange<Int>] {
        let count = most(chapter)
        let speaks = chapter.dropFirst().filter { frames[$0].said != nil }
        var starts: [Int] = []
        for share in 1..<max(count, 1) {
            let wanted = chapter.lowerBound + chapter.count * share / count
            guard let nearest = speaks.min(by: { abs($0 - wanted) < abs($1 - wanted) }), !starts.contains(nearest)
            else { continue }
            starts.append(nearest)
        }
        let edges = [chapter.lowerBound] + starts.sorted() + [chapter.upperBound + 1]
        return zip(edges, edges.dropFirst()).map { $0...($1 - 1) }
    }

    func outline(_ chapter: ClosedRange<Int>) -> [PictureStory.Scene] {
        parts(chapter).map { scene($0) }
    }

    /// A stretch of pictures as one scene: by the name a model gave it, with what the agent said it saw
    /// there, or in the agent's own words.
    func scene(_ part: ClosedRange<Int>, named name: String? = nil) -> PictureStory.Scene {
        let lead = lead(part)
        let series = frames[lead].picture.series
        let first = part.first { frames[$0].picture.series == series }
        return PictureStory.Scene(
            says: name ?? opening(part), saw: name == nil ? nil : verdict(part), from: part.lowerBound,
            to: part.upperBound, lead: lead, before: first.flatMap { $0 < lead ? $0 : nil },
            isModelWritten: name != nil)
    }

    /// The picture a scene leads with: the last the chat shows, or its last.
    func lead(_ part: ClosedRange<Int>) -> Int {
        part.last { frames[$0].picture.isShown } ?? part.upperBound
    }

    /// What the agent said as a scene began, or what its first step was for.
    private func opening(_ part: ClosedRange<Int>) -> String {
        let said = part.lazy.compactMap { frames[$0].said }.first
        let words = NeuralGistOutline.lead(of: said, limit: Self.openingLimit, period: false)
        if words.count >= Self.shortestOpening { return words }
        if let said, !words.isEmpty { return NeuralGistAsk.clean(said, limit: Self.openingLimit, period: false) }
        let step = NeuralGistOutline.lead(
            of: part.lazy.compactMap { frames[$0].picture.caption }.first, limit: Self.openingLimit, period: false)
        return step.isEmpty ? frames[part.lowerBound].picture.kindWords : step
    }

    /// What the agent said once it had looked at a scene's last pictures, which is where it says what
    /// it saw in them.
    func verdict(_ part: ClosedRange<Int>) -> String? {
        let after = lead(part) + 1
        guard after < frames.count, after <= part.upperBound + 1,
            let said = (after...min(part.upperBound + 1, frames.count - 1)).lazy.compactMap({ frames[$0].said }).first
        else { return nil }
        let words = NeuralGistOutline.lead(of: said, limit: PictureStoryAsk.sawLimit, period: true)
        return words.isEmpty ? nil : words
    }

    private static let openingLimit = 84
    /// A first sentence shorter than this ("Built.") names nothing, and is read on into the next.
    private static let shortestOpening = 14
}
