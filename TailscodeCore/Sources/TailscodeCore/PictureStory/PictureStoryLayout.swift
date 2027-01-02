import Foundation

/// Where everything on a story's page stands, for all three clients: the newest scene first, each with
/// its words, the picture that shows where it ended up at its own shape, the one it was put right from
/// beside it, and the way there as small squares in whatever room those leave.
///
/// A narrow page puts the words over the pictures and a wide one beside them. A client measures text and
/// says which shapes it knows; everything else is arithmetic, so a page is as tall as it will be before
/// a picture has loaded and only the tiles near what is seen are ever built.
public struct PictureStoryLayout: Sendable, Equatable {
    public enum Text: Sendable, Hashable {
        case title
        case now
        case byline
        case says
        case saw
        case meta

        /// The type it is set in, and the most lines it is given.
        public var role: TypeRole {
            switch self {
            case .title: .headline
            case .now: .cardBody
            case .byline: .panelFootnote
            case .says: .cardTitle
            case .saw: .seamFootnote
            case .meta: .seamFootnote
            }
        }

        public var lines: Int {
            switch self {
            case .title, .now: 3
            case .says: 2
            case .saw: 5
            case .byline, .meta: 1
            }
        }

        /// How far its white stands back from the page, from one down.
        public var ink: Double {
            switch self {
            case .title, .says: 1
            case .now: 0.82
            case .saw: 0.7
            case .byline: 1
            case .meta: 0.5
            }
        }
    }

    public enum Kind: Sendable, Equatable {
        /// Empty words are ones a model is writing now (`holdsRoom`).
        case text(Text, String)
        /// A picture of the turn, by its place in it: at its own shape, or a small square.
        case lead(Int)
        case before(Int)
        case tile(Int)
        /// The square that counts what has no room and opens the scene, over the picture it stands for.
        case more(Int, over: Int)
        /// The words that fold an opened scene again.
        case fewer
    }

    public struct Item: Sendable, Equatable, Identifiable {
        /// The scene it belongs to by `PictureStory.Scene.id`, or -1 for the page's own head.
        public let scene: Int
        public let kind: Kind
        public let x: Double
        public let y: Double
        public let width: Double
        public let height: Double

        /// Steady while the page is laid out again: a picture keeps its view as scenes come over it.
        public var id: String {
            switch kind {
            case .text(let text, _): "\(scene):\(text)"
            case .lead(let index), .before(let index), .tile(let index): "p\(index)"
            case .more: "\(scene):more"
            case .fewer: "\(scene):fewer"
            }
        }

        /// The picture it draws, for the ones that draw one.
        public var picture: Int? {
            switch kind {
            case .lead(let index), .before(let index), .tile(let index), .more(_, let index): index
            case .text, .fewer: nil
            }
        }
    }

    /// The words of a wide page stand beside its pictures from this width on.
    public static let beside = 640.0
    public static let gap = 6.0
    public static let foldHeight = 36.0
    static let aspects = 0.42...3.6
    /// How far two pictures' shapes may differ and still be shown as one put right from the other.
    static let kin = 0.12

    public let items: [Item]
    public let height: Double
    public let width: Double
    /// The scenes that show a Before beside their After.
    public let paired: Set<Int>

    /// - Parameters:
    ///   - shape: a picture's width over its height, once the client has seen it.
    ///   - isGone: a picture neither the server nor this device has any more. It is not drawn while its
    ///     scene has another; the feed's plain squares still say it was there.
    ///   - opened: the scenes the person opened, by their ids.
    ///   - holdsRoom: keeps the room of what is on its way, so the scenes stand where they will once it is
    ///     there: the title and the sentence under it while a model is writing them, and a Before that has not
    ///     been seen yet, which is taken to have its After's shape until it has.
    ///   - measure: how tall some text is at a width, in the client's own type and at most the lines it
    ///     draws.
    public init(
        story: PictureStory, dates: [Date], width: Double, opened: Set<Int> = [], shape: (Int) -> Double?,
        isGone: (Int) -> Bool = { _ in false }, holdsRoom: Bool = false,
        measure: @escaping (Text, String, Double) -> Double
    ) {
        self.width = width
        let isWide = width >= Self.beside
        var pen = Pen(measure: measure)
        let headWidth = min(width, 620)
        if let title = story.title {
            pen.write(.title, title, x: 0, width: headWidth, gap: 0)
        } else if holdsRoom, story.isWriting {
            pen.hold(.title, width: (headWidth * 0.5).rounded(), gap: 0)
            pen.hold(.now, width: (headWidth * 0.82).rounded(), gap: 4)
        }
        if let now = story.now { pen.write(.now, now, x: 0, width: headWidth, gap: 4) }
        if let byline = story.byline { pen.write(.byline, byline, x: 0, width: headWidth, gap: 6) }
        let starts = Set(story.scenes.compactMap { dates.indices.contains($0.from) ? dates[$0.from] : nil })
        for scene in story.scenes.reversed() {
            if pen.y > 0 { pen.y += isWide ? 40 : 34 }
            pen.scene = scene.id
            let top = pen.y
            let column = isWide ? min(300, (width * 0.3).rounded()) : width
            let meta = PictureStoryWords.meta(
                count: scene.count, at: starts.count > 1 ? dates[scene.from] : .distantPast)
            pen.write(.says, scene.says, x: 0, width: column, gap: 0)
            if let saw = scene.saw { pen.write(.saw, saw, x: 0, width: column, gap: 3) }
            pen.write(.meta, meta, x: 0, width: column, gap: 4)
            let wordsEnd = pen.y
            let left = isWide ? column + 28 : 0
            pen.y = isWide ? top : pen.y + 10
            Self.stand(
                scene, in: &pen, x: left, width: width - left, most: isWide ? 340 : 270, small: isWide ? 76 : 60,
                isOpened: opened.contains(scene.id), holdsRoom: holdsRoom, shape: shape, isGone: isGone)
            pen.y = max(pen.y, wordsEnd)
        }
        items = pen.items
        height = pen.y
        paired = Set(pen.items.compactMap { if case .before = $0.kind { $0.scene } else { nil } })
    }

    /// The items a stretch of the page shows.
    public func items(from top: Double, to bottom: Double) -> [Item] {
        items.filter { $0.y < bottom && $0.y + $0.height > top }
    }

    private struct Pen {
        let measure: (Text, String, Double) -> Double
        var items: [Item] = []
        var y = 0.0
        var scene = -1

        mutating func write(_ text: Text, _ words: String, x: Double, width: Double, gap: Double) {
            guard !words.isEmpty else { return }
            let height = measure(text, words, width).rounded(.up)
            y += gap
            put(.text(text, words), x: x, y: y, width: width, height: height)
            y += height
        }

        /// The room of one line that is being written.
        mutating func hold(_ text: Text, width: Double, gap: Double) {
            let height = measure(text, " ", width).rounded(.up)
            y += gap
            put(.text(text, ""), x: 0, y: y, width: width, height: height)
            y += height
        }

        mutating func put(_ kind: Kind, x: Double, y: Double, width: Double, height: Double) {
            items.append(Item(scene: scene, kind: kind, x: x, y: y, width: width, height: height))
        }
    }

    /// The pictures of a scene: the leads on one line at one height, and the rest where there is room.
    private static func stand(
        _ scene: PictureStory.Scene, in pen: inout Pen, x: Double, width: Double, most: Double, small: Double,
        isOpened: Bool, holdsRoom: Bool, shape: (Int) -> Double?, isGone: (Int) -> Bool
    ) {
        let held = scene.pictures.filter { !isGone($0) }
        guard !held.isEmpty else {
            pen.put(.lead(scene.lead), x: x, y: pen.y, width: min(width, 220), height: 72)
            pen.y += 72
            return
        }
        let front = held.contains(scene.lead) ? scene.lead : held.first { $0 > scene.lead } ?? held[held.count - 1]
        let before = scene.before.flatMap {
            front == scene.lead && held.contains($0) && isKin($0, front, shape, orUnknown: holdsRoom) ? $0 : nil
        }
        let leads = [before, front].compactMap { $0 }
        let known = leads.lazy.compactMap(shape).first ?? PictureShape.placeholderAspect
        let aspects = leads.map {
            min(max(shape($0) ?? known, Self.aspects.lowerBound), Self.aspects.upperBound)
        }
        let gaps = Double(leads.count - 1) * gap
        let tall = min(most, ((width - gaps) / aspects.reduce(0, +))).rounded(.down)
        let top = pen.y
        var used = x
        for (index, aspect) in zip(leads, aspects) {
            let wide = (tall * aspect).rounded(.down)
            pen.put(index == before ? .before(index) : .lead(index), x: used, y: top, width: wide, height: tall)
            used += wide + gap
        }
        pen.y = top + tall
        let rest = held.filter { !leads.contains($0) }
        guard !rest.isEmpty else { return }
        if isOpened { return open(rest, in: &pen, x: x, width: width) }
        let room = x + width - used
        let isBeside = room >= small
        let side = isBeside
            ? besideSide(count: rest.count, width: room, height: tall, small: small)
            : fitted(across: width, columns: max(1, Int((width + gap) / (small + gap))), most: small * 1.4)
        let step = side + gap
        let columns = max(1, Int(((isBeside ? room : width) + gap) / step))
        let rows = isBeside ? max(1, Int((tall + gap) / step)) : 1
        let shown = min(rest.count, columns * rows)
        let origin = (x: isBeside ? used : x, y: isBeside ? top : top + tall + gap)
        let hidden = rest.count - shown
        for (place, index) in rest.suffix(shown).enumerated() {
            let kind: Kind = hidden > 0 && place == 0 ? .more(hidden + 1, over: index) : .tile(index)
            pen.put(
                kind, x: origin.x + Double(place % columns) * step, y: origin.y + Double(place / columns) * step,
                width: side, height: side)
        }
        if !isBeside { pen.y = origin.y + side }
    }

    /// The largest square at which everything beside a scene's lead fits next to it, no taller than half of
    /// it so the lead leads; the smallest one where not everything fits.
    private static func besideSide(count: Int, width: Double, height: Double, small: Double) -> Double {
        let least = max(1, Int((width + gap) / (small + gap)))
        let most = max(small, ((height - gap) / 2).rounded(.down))
        for columns in 1...least {
            let side = fitted(across: width, columns: columns, most: most)
            if columns * Int((height + gap) / (side + gap)) >= count { return side }
        }
        return fitted(across: width, columns: least, most: most)
    }

    private static func fitted(across width: Double, columns: Int, most: Double) -> Double {
        min(((width + gap) / Double(columns) - gap).rounded(.down), most)
    }

    /// Every other picture of an opened scene, at the size of the feed's own squares.
    private static func open(_ rest: [Int], in pen: inout Pen, x: Double, width: Double) {
        let grid = PictureFeedLayout(
            count: rest.count, width: width, minimum: width >= beside * 0.7 ? 132 : PictureFeedLayout.phone)
        pen.y += gap
        for (place, index) in rest.enumerated() {
            let origin = grid.origin(of: place)
            pen.put(.tile(index), x: x + origin.x, y: pen.y + origin.y, width: grid.side, height: grid.side)
        }
        pen.y += grid.height + gap
        pen.put(.fewer, x: x, y: pen.y, width: min(width, 160), height: foldHeight)
        pen.y += foldHeight
    }

    /// Whether two pictures are of one thing as far as their shapes say. One whose shape is not known yet
    /// is not said to be: a pair is a claim, and it can wait for the pictures.
    private static func isKin(_ one: Int, _ other: Int, _ shape: (Int) -> Double?, orUnknown: Bool) -> Bool {
        guard let one = shape(one), let other = shape(other) else { return orUnknown }
        guard one > 0, other > 0 else { return false }
        return abs(one / other - 1) <= kin
    }
}
