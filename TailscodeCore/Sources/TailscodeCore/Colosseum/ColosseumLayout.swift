import Foundation

/// The glass the Colosseum is looked at through, as a client measures it.
public struct ColosseumScreen: Sendable, Equatable {
    public struct Insets: Sendable, Equatable {
        public var top: Double
        public var left: Double
        public var bottom: Double
        public var right: Double

        public init(top: Double = 0, left: Double = 0, bottom: Double = 0, right: Double = 0) {
            self.top = top
            self.left = left
            self.bottom = bottom
            self.right = right
        }
    }

    /// Where a folding screen bends.
    public enum Fold: Sendable, Equatable {
        /// Held like a book: a page left of the bend and one right of it.
        case book(ClosedRange<Double>)
        /// Standing like a laptop: a page above the bend and one below it.
        case laptop(ClosedRange<Double>)
    }

    /// The strip down one side that the hardware keeps for a camera. No island stands in it, but
    /// under the camera there is room for buttons and for the stands.
    public struct Rail: Sendable, Equatable {
        public var isLeft: Bool
        /// How far down from the top of the glass the camera reaches.
        public var camera: Double

        public init(isLeft: Bool, camera: Double) {
            self.isLeft = isLeft
            self.camera = camera
        }
    }

    public var width: Double
    public var height: Double
    /// Pixels a point.
    public var scale: Double
    /// What the hardware and the system keep: a notch, a home bar, a camera.
    public var insets: Insets
    public var fold: Fold?
    public var rail: Rail?
    /// The buttons that are the client's own, which the world draws in the top right corner so that
    /// nothing has to lie over it.
    public var tools: [ColosseumControl.Kind]
    /// How far the window's own buttons reach into the top left corner, from the screen's edge.
    public var corner: Double
    /// How much larger than usual the person reads, `1` being the system's own size.
    public var textScale: Double
    /// Whether it is pressed with a finger rather than a pointer.
    public var touch: Bool
    /// Whether it is a small window somewhere else that somebody only glances into: nothing in it is read or
    /// pressed, and all of it is the fight's.
    public var isGlimpse: Bool

    public init(
        width: Double, height: Double, scale: Double = 1, insets: Insets = Insets(), fold: Fold? = nil, rail: Rail? = nil,
        tools: [ColosseumControl.Kind] = [], corner: Double = 0, textScale: Double = 1, touch: Bool = false, isGlimpse: Bool = false
    ) {
        self.width = max(1, width)
        self.height = max(1, height)
        self.scale = max(0.5, scale)
        self.insets = insets
        self.fold = fold
        self.rail = rail
        self.tools = tools
        self.corner = max(0, corner)
        self.textScale = min(1.6, max(0.8, textScale))
        self.touch = touch
        self.isGlimpse = isGlimpse
    }

    public var pixelWidth: Int { max(1, Int((width * scale).rounded())) }
    public var pixelHeight: Int { max(1, Int((height * scale).rounded())) }
    /// Whether this is the same glass as `other`, turned on its side.
    func isTurned(from other: ColosseumScreen) -> Bool { width == other.height && height == other.width && width != height }
    /// A screen too short for a headline of its own: a phone on its side, a strip of a window.
    var isShort: Bool { height < 480 }
    var isNarrow: Bool { width < 560 }
    /// A small window no taller than a button in a bar and several times as wide: everybody in one line, and not a word.
    var isStrip: Bool {
        let high = height - insets.top - insets.bottom
        return isGlimpse && high < 64 && width - insets.left - insets.right > high * 2.5
    }
    /// Room for the hour beside the stands' chips rather than instead of them.
    var isWide: Bool { width - insets.left - insets.right > 660 }
    /// How large one of the client's own buttons is to press.
    var tool: Double { touch ? (isShort ? 40 : 44) : (isShort ? 30 : 36) }

    /// How tall a chip in the stands is.
    var chip: Double { (isShort ? 26 : 32) * textScale }

    /// What is free of the camera's strip under it, where there is one the client's buttons fit in.
    var aside: ColosseumRect? {
        guard let rail else { return nil }
        let wide = rail.isLeft ? insets.left : insets.right, foot = height - max(insets.bottom, 10)
        guard wide >= tool + 8, foot - rail.camera > Double(tools.count) * (tool + 4) else { return nil }
        return ColosseumRect(x: rail.isLeft ? 0 : width - wide, y: rail.camera, width: wide, height: foot - rail.camera)
    }

    /// Where the stands are in that strip, under the buttons; nothing when they need a row of their own.
    var gallery: ColosseumRect {
        guard let aside, aside.width >= 72 else { return .zero }
        let top = aside.y + Double(tools.count) * (tool + 4) + 6
        guard aside.maxY - top >= 96 else { return .zero }
        return ColosseumRect(x: aside.x + 5, y: top, width: aside.width - 10, height: aside.maxY - top)
    }
}

/// Where everything in the Colosseum stands on one screen: an island for each agent, fitted so
/// that every one is as large as the others allow, the headline over them and the stands under.
/// The ground of an island splits it: over it the agent fights, under it, on a dark plate let into
/// the rock, stand its words, so nothing that moves ever crosses anything that is read.
public struct ColosseumLayout: Sendable, Equatable {
    public struct Isle: Sendable, Equatable {
        public var slot: Int
        public var cell: ColosseumRect
        /// The rock, from the ground line down to where its roots start.
        public var slab: ColosseumRect
        /// The plate the words stand on, and the columns they are set in.
        public var plate: ColosseumRect
        public var columns: [ColosseumRect]
        /// How large the island's own stones, blades and leaves are drawn.
        public var unit: Double
        /// How far back the turf reaches from the ground line.
        public var lawn: Double
        /// The fighter's height.
        public var size: Double
        /// Where the fighter's feet stand.
        public var home: ColosseumPoint
        /// Which way the island faces, toward the middle of the screen: `1` right, `-1` left.
        public var facing: Double
        /// The seed the rock is broken by, so an island is the same rock wherever it is laid.
        public var seed: Double
        /// The size its words are set in.
        public var text: Double
        /// Whether its plate is so wide for its height that its words stand in two halves under the title.
        var isStrip = false
        /// Whether its plate is so low that its title and its state share a line.
        var isLow = false
        /// Whether the buttons of one that asks stand beside the command rather than under it.
        var asksBeside = false

        public var ground: Double { slab.y }

        /// Puts its ground at `y`: the plate takes what is under it and the fighter what is over it.
        mutating func stand(at y: Double, on screen: ColosseumScreen) {
            rise(to: y)
            columns = ColosseumLayout.columns(of: plate, unit: unit, screen: screen)
        }

        /// The same with the words left where they are, which is all there is to one that is on its way.
        mutating func rise(to y: Double) {
            slab = ColosseumRect(x: cell.x, y: y, width: cell.width, height: cell.maxY - y)
            plate = ColosseumRect(
                x: slab.x + 12 * unit, y: slab.y + 17 * unit, width: slab.width - 24 * unit, height: slab.height - 32 * unit)
            size = max(min((y - cell.y) * 0.67, cell.width * 0.40, 250), min(30, cell.height * 0.18))
            home.y = y - lawn * 0.30
        }

        /// How far the rock goes down before its roots.
        var depth: Double { slab.height - 6 * unit }
        /// Everything the island is painted in, its roots and its turf among it.
        var painted: ColosseumRect {
            ColosseumRect(
                x: cell.x - 22 * unit, y: ground - lawn - 10 * unit, width: cell.width + 44 * unit,
                height: depth + 24 * unit + lawn + 10 * unit)
        }
        /// The room above the ground.
        public var stage: ColosseumRect {
            ColosseumRect(x: cell.x, y: cell.y, width: cell.width, height: slab.y - cell.y)
        }

        /// The x `share` of the way across from the island's outer edge to its inner one.
        func across(_ share: Double) -> Double {
            facing > 0 ? cell.x + cell.width * share : cell.maxX - cell.width * share
        }

        /// How far across from the outer edge `x` stands.
        func share(of x: Double) -> Double {
            facing > 0 ? (x - cell.x) / cell.width : (cell.maxX - x) / cell.width
        }

        var fighterShare: Double { share(of: home.x) }
        var monument: ColosseumPoint { ColosseumPoint(x: across(outerPad + monumentHalf), y: back(0.40)) }
        var monumentHalf: Double { 30 * unit / cell.width }
        var bannerWidth: Double { min(38 * unit, cell.width * 0.10) }
        var bannerX: Double { across(outerPad + monumentHalf * 2 + (8 * unit + bannerWidth / 2) / cell.width) }
        private var outerPad: Double { min(0.06, 20 * unit / cell.width) }

        /// The y of the turf `share` of the way from its front edge to its back.
        func back(_ share: Double) -> Double { ground - lawn * share }

        /// The stretches plants grow in, as shares across: behind the fighter's back first, then
        /// in front of it.
        var beds: [ClosedRange<Double>] {
            let half = size * 0.40 / cell.width
            let first = outerPad + monumentHalf * 2 + (16 * unit + bannerWidth) / cell.width
            let last = 1 - 16 * unit / cell.width
            var out: [ClosedRange<Double>] = []
            if fighterShare - half > first + 0.02 { out.append(first...(fighterShare - half)) }
            if last > fighterShare + half + 0.02 { out.append((fighterShare + half)...last) }
            return out
        }
    }

    public var screen: ColosseumScreen
    public var header: ColosseumRect
    public var stands: ColosseumRect
    public var isles: [Isle]
    /// Whether nothing runs and the one island is where the camp fire burns.
    public var isCamp: Bool
    /// In a raid, where the plates of the army begin when none of them has grown for a question; nil on the
    /// board.
    var shore: Double?

    /// How high the bank of earth at the front of the glass stands in the middle, what the stands
    /// are set against, and how much higher it is at the ends.
    var bank: (middle: Double, ends: Double) {
        guard !screen.isGlimpse else { return (screen.insets.bottom + max(5, screen.height * 0.065), 3) }
        let foot = stands.height > 0 ? screen.height - stands.y + 3 : screen.insets.bottom + (screen.isShort ? 8 : 16)
        return (foot, min(46, screen.height * 0.05))
    }

    /// The y of the bank's edge at `x`, but for its small lumps.
    func bank(at x: Double) -> Double {
        let across = x / screen.width * 2 - 1
        return screen.height - bank.middle - bank.ends * across * across * across * across
    }

    /// The strip of the screen the bank is painted in, whole pixels high.
    var front: ColosseumRect {
        let high = (min(screen.height, bank.middle + bank.ends + 14 * frontUnit) * screen.scale).rounded(.up) / screen.scale
        return ColosseumRect(x: 0, y: screen.height - high, width: screen.width, height: high)
    }

    /// How large the earth, the moss and the leaves at the front are drawn.
    var frontUnit: Double { ColosseumMath.clamp(min(screen.width / 1300, screen.height / 850), screen.isGlimpse ? 0.34 : 0.62, 1.5) }

    /// The layout for agents in `slots`, or for an empty Colosseum when there are none.
    /// `stands` is whether there is a row at the foot for them, which has to hang on nothing that
    /// comes and goes: an island moves for nobody else's sake.
    public static func make(screen: ColosseumScreen, slots: [Int], stands: Bool = true) -> ColosseumLayout {
        guard !screen.isGlimpse else { return glimpse(screen, slots: slots) }
        let safe = ColosseumRect(
            x: screen.insets.left, y: screen.insets.top,
            width: max(40, screen.width - screen.insets.left - screen.insets.right),
            height: max(40, screen.height - screen.insets.top - screen.insets.bottom))
        let margin = screen.width < 430 ? 12.0 : (screen.width < 900 ? 18 : min(34, screen.width * 0.018))
        let text = screen.textScale
        let headed = screen.isShort ? 30 * text : (screen.isNarrow ? 50 * text : 60 * text)
        let lead = screen.isShort ? 6.0 : (screen.isNarrow ? 4 : 14)
        let start = max(safe.x + margin, screen.corner)
        let heads = screen.aside == nil && !screen.tools.isEmpty
        let header = ColosseumRect(
            x: start, y: safe.y + lead, width: max(60, safe.maxX - margin - start - (heads ? Double(screen.tools.count) * screen.tool + 6 : 0)),
            height: max(headed, heads ? screen.tool : 0))
        let tall = stands ? screen.chip : 0
        let foot = ColosseumRect(
            x: safe.x + margin, y: safe.maxY - tall - (screen.insets.bottom > 0 ? 2 : (screen.isShort ? 6 : 12)),
            width: safe.width - margin * 2, height: tall)
        let top = header.maxY + (screen.isShort ? 2 : 8)
        let bottom = stands ? foot.y - (screen.isShort ? 14 : 20) : safe.maxY - (screen.insets.bottom > 0 ? 8 : (screen.isShort ? 14 : 26))
        let area = ColosseumRect(x: safe.x + margin, y: top, width: safe.width - margin * 2, height: max(60, bottom - top))
        guard !slots.isEmpty else {
            let wide = min(area.width, max(820, area.width * 0.5)), high = min(area.height, max(520, area.height * 0.56))
            let cell = ColosseumRect(x: area.midX - wide / 2, y: area.maxY - high - (area.height - high) * 0.4, width: wide, height: high)
            return ColosseumLayout(
                screen: screen, header: header, stands: foot,
                isles: [isle(cell, slot: 0, column: 0.5, alone: true, screen: screen, isCamp: true)], isCamp: true)
        }
        let isles = cells(slots, area: area, screen: screen)
        return ColosseumLayout(screen: screen, header: header, stands: foot, isles: isles, isCamp: false)
    }

    /// How many fit side by side in a small window before they are too small to be told apart.
    static func glimpsed(_ screen: ColosseumScreen) -> Int { max(1, min(6, Int((screen.width - screen.insets.left - screen.insets.right) / 46))) }

    /// The layout of a small window: everybody side by side, as large as there is room for, on ground that goes on
    /// under its foot, where the plates are that nobody is to read.
    private static func glimpse(_ screen: ColosseumScreen, slots: [Int]) -> ColosseumLayout {
        let left = screen.insets.left, top = screen.insets.top, wide = max(20, screen.width - left - screen.insets.right)
        let foot = screen.height - screen.insets.bottom, high = max(20, foot - top)
        let each = wide / Double(max(1, slots.count)), under = screen.height + 24
        let isles = (slots.isEmpty ? [0] : slots).enumerated().map { index, slot -> Isle in
            let cell = ColosseumRect(x: left + Double(index) * each, y: top, width: each, height: under + 20 - top)
            let unit = ColosseumMath.clamp(min(each / 300, high / 250), 0.26, 0.6), lawn = min(high * 0.09, 20 * unit)
            let ground = foot - max(5, screen.height * 0.065) - 13 * unit
            return Isle(
                slot: slot, cell: cell, slab: ColosseumRect(x: cell.x - 9 * unit, y: ground, width: each + 18 * unit, height: cell.maxY - ground),
                plate: ColosseumRect(x: cell.x + 6, y: under, width: max(1, each - 12), height: 12), columns: [], unit: unit, lawn: lawn,
                size: min((ground - top) * (screen.isStrip ? 0.80 : 0.70), each * 0.64), home: ColosseumPoint(x: cell.midX, y: ground - lawn * 0.30),
                facing: cell.midX > screen.width / 2 + 1 ? -1 : 1, seed: 1.7 + Double(slot) * 3.13, text: 0)
        }
        return ColosseumLayout(screen: screen, header: .zero, stands: .zero, isles: isles, isCamp: slots.isEmpty)
    }

    public func isle(_ slot: Int) -> Isle? { isles.first { $0.slot == slot } }

    /// Whether every island is where it is in `other` and only the ground of some stands higher or
    /// lower, which it glides to; anything else has islands make way for new ones.
    func heaves(from other: ColosseumLayout) -> Bool {
        screen == other.screen && isCamp == other.isCamp && isles.count == other.isles.count
            && zip(isles, other.isles).allSatisfy { $0.slot == $1.slot && $0.cell == $1.cell }
    }

    /// Where the client's own button number `index` stands: in the corner beside the headline, or one
    /// under another beneath the camera, the last of them on top.
    func tool(_ index: Int) -> ColosseumRect {
        let side = screen.tool
        guard let aside = screen.aside else {
            return ColosseumRect(x: header.maxX + 10 + Double(index) * side, y: header.midY - side / 2, width: side, height: side)
        }
        return ColosseumRect(x: aside.midX - side / 2, y: aside.y + Double(screen.tools.count - 1 - index) * (side + 4), width: side, height: side)
    }

    /// The most of an island its plate may take, so whoever lives there still has room to stand.
    static func mostPlate(_ cell: ColosseumRect) -> Double { cell.height * (cell.height < 190 ? 0.84 : (cell.height < 260 ? 0.80 : 0.74)) }

    /// What one island gives its words: how tall the plate is and the size they are set in.
    struct Room: Equatable {
        var plate: Double
        var text: Double
        var beside: Bool
    }

    /// The same layout with the plates of some islands made as tall as their words need.
    func giving(_ rooms: [Int: Room]) -> ColosseumLayout {
        var layout = self
        for index in isles.indices {
            guard let room = rooms[isles[index].slot] else { continue }
            layout.isles[index].text = room.text
            layout.isles[index].asksBeside = room.beside
            let more = (room.plate - isles[index].plate.height).rounded(.up)
            if more > 0 { layout.isles[index].stand(at: isles[index].ground - more, on: screen) }
        }
        return layout
    }

    private static func cells(_ slots: [Int], area: ColosseumRect, screen: ColosseumScreen) -> [Isle] {
        switch screen.fold {
        case .book(let bend)? where slots.count > 1 && bend.lowerBound > area.x && bend.upperBound < area.maxX:
            let left = ColosseumRect(x: area.x, y: area.y, width: bend.lowerBound - 6 - area.x, height: area.height)
            let right = ColosseumRect(x: bend.upperBound + 6, y: area.y, width: area.maxX - bend.upperBound - 6, height: area.height)
            let first = slots.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
            let second = slots.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
            let narrow = left.width < right.width ? left : right
            let across = columns(for: first.count, in: narrow)
            return (grid(first, in: left, screen: screen, columns: across) + grid(second, in: right, screen: screen, columns: min(across, second.count)))
                .sorted { $0.slot < $1.slot }
        case .laptop(let bend)? where bend.lowerBound > area.y + 80 && bend.upperBound < area.maxY - 80:
            if slots.count <= 3 { return grid(slots, in: area, screen: screen, ground: bend.upperBound, columns: slots.count) }
            let cut = (slots.count + 1) / 2
            let above = ColosseumRect(x: area.x, y: area.y, width: area.width, height: bend.lowerBound - 10 - area.y)
            let below = ColosseumRect(x: area.x, y: bend.upperBound, width: area.width, height: area.maxY - bend.upperBound)
            return grid(Array(slots[..<cut]), in: above, screen: screen) + grid(Array(slots[cut...]), in: below, screen: screen)
        default:
            return grid(slots, in: area, screen: screen)
        }
    }

    private static let bestWidth = 330.0
    private static let bestHeight = 300.0

    /// The columns that make the smallest island largest.
    static func columns(for count: Int, width: Double, height: Double, gap: Double, rise: Double) -> Int {
        var best = (columns: 1, score: -Double.infinity)
        for columns in 1...max(1, count) {
            let rows = (count + columns - 1) / columns
            let wide = (width - gap * Double(columns - 1)) / Double(columns)
            let high = (height - rise * Double(rows - 1)) / Double(rows)
            let missing = Double(columns * rows - count)
            let score = min(wide / bestWidth, high / bestHeight) * (1 - 0.03 * missing)
            if score > best.score + 0.0001 { best = (columns, score) }
        }
        return best.columns
    }

    /// The air between islands, across and down.
    private static func air(_ area: ColosseumRect) -> (gap: Double, rise: Double) {
        (max(10, min(26, area.width * 0.022)), max(14, min(34, area.height * 0.034)))
    }

    private static func columns(for count: Int, in area: ColosseumRect) -> Int {
        let (gap, rise) = air(area)
        return columns(for: count, width: area.width, height: area.height, gap: gap, rise: rise)
    }

    private static func grid(
        _ slots: [Int], in area: ColosseumRect, screen: ColosseumScreen, ground: Double? = nil, columns forced: Int? = nil
    ) -> [Isle] {
        guard !slots.isEmpty else { return [] }
        let (gap, rise) = air(area)
        let columns = forced ?? columns(for: slots.count, in: area)
        let rows = (slots.count + columns - 1) / columns
        let high = (area.height - rise * Double(rows - 1)) / Double(rows)
        return slots.enumerated().map { index, slot in
            let row = index / columns
            let inRow = min(columns, slots.count - row * columns)
            let wide = (area.width - gap * Double(inRow - 1)) / Double(inRow)
            let place = index - row * columns
            let cell = ColosseumRect(
                x: area.x + Double(place) * (wide + gap), y: area.y + Double(row) * (high + rise), width: wide, height: high)
            let side = inRow == 1 && slots.count > 1 && columns == 1
                ? (row % 2 == 0 ? 0.2 : 0.8) : cell.midX / screen.width
            return isle(cell, slot: slot, column: side, alone: slots.count == 1 && screen.fold == nil, screen: screen, ground: ground)
        }
    }

    private static func isle(
        _ cell: ColosseumRect, slot: Int, column: Double, alone: Bool, screen: ColosseumScreen, ground fixed: Double? = nil, isCamp: Bool = false
    ) -> Isle {
        let unit = ColosseumMath.clamp(min(cell.width / 480, cell.height / 430), 0.60, 1.5)
        let share = isCamp ? 0.50 : (cell.width >= 980 ? 0.40 : (cell.width >= 520 ? 0.45 : 0.49))
        let wanted = max(cell.height * share, min(cell.height * 0.62, 106 * screen.textScale + 26 * unit))
        let ground = fixed.map { $0 - 16 * unit } ?? (cell.maxY - min(wanted, 420 * screen.textScale))
        let facing: Double = column > 0.56 ? -1 : 1
        let centred = column >= 0.44 && column <= 0.56
        let across = centred || alone ? 0.5 : 0.60
        let x = facing > 0 ? cell.x + cell.width * across : cell.maxX - cell.width * across
        var isle = Isle(
            slot: slot, cell: cell, slab: .zero, plate: .zero, columns: [], unit: unit, lawn: min(cell.height * 0.075, 34 * unit), size: 0,
            home: ColosseumPoint(x: x, y: 0), facing: facing, seed: 1.7 + Double(slot) * 3.13, text: 0)
        isle.stand(at: ground, on: screen)
        let first = isle.columns[0]
        isle.isStrip = isle.columns.count == 1 && first.width >= 300 && first.width > first.height * 2.7
        isle.text = ColosseumMath.clamp(min(first.width / (isle.isStrip ? 28 : 18), first.height / 7.5), 11, 21) * screen.textScale
        isle.isLow = first.height < isle.text * 6.2
        return isle
    }

    static func columns(of plate: ColosseumRect, unit: Double, screen: ColosseumScreen) -> [ColosseumRect] {
        let inner = plate.inset(max(8, 12 * unit), max(6, 8 * unit))
        if case .book(let bend)? = screen.fold, inner.x < bend.lowerBound - 60, inner.maxX > bend.upperBound + 60 {
            return [
                ColosseumRect(x: inner.x, y: inner.y, width: bend.lowerBound - 12 - inner.x, height: inner.height),
                ColosseumRect(x: bend.upperBound + 12, y: inner.y, width: inner.maxX - bend.upperBound - 12, height: inner.height),
            ]
        }
        let text = screen.textScale
        let count = inner.width >= 960 * text ? 3 : (inner.width >= 500 * text ? 2 : 1)
        guard count > 1 else { return [inner] }
        let gap = max(20, 26 * unit)
        let wide = (inner.width - gap * Double(count - 1)) / Double(count)
        return (0..<count).map {
            ColosseumRect(x: inner.x + Double($0) * (wide + gap), y: inner.y, width: wide, height: inner.height)
        }
    }
}
