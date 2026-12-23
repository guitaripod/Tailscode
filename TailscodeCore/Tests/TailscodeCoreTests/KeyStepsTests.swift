import Testing

@testable import TailscodeCore

@Suite struct KeyStepsTests {
    /// Two lines of three, and a lone button under them.
    private let grid = [
        SplitRect(x: 0, y: 0, width: 80, height: 24), SplitRect(x: 100, y: 2, width: 80, height: 24),
        SplitRect(x: 200, y: 0, width: 80, height: 24), SplitRect(x: 0, y: 40, width: 80, height: 24),
        SplitRect(x: 100, y: 40, width: 80, height: 24), SplitRect(x: 200, y: 40, width: 80, height: 24),
        SplitRect(x: 180, y: 90, width: 100, height: 28),
    ]

    @Test func tabGoesRoundEverything() {
        var at: Int?
        var seen: [Int] = []
        for _ in 0..<grid.count {
            at = KeySteps.step(.next, from: at, among: grid)
            seen.append(at ?? -1)
        }
        #expect(seen == Array(grid.indices))
        #expect(KeySteps.step(.next, from: at, among: grid) == 0)
        #expect(KeySteps.step(.previous, from: 0, among: grid) == grid.count - 1)
        #expect(KeySteps.step(.previous, from: nil, among: grid) == grid.count - 1)
    }

    /// A question, two times to pick, the time in words, and two buttons: Tab goes from the question to
    /// the time in words, and the times to pick come after the buttons.
    @Test func wordsLeadToTheNextWordsAndNothingIsLeftOut() {
        #expect(KeySteps.round(6) { $0 == 0 ? 3 : nil } == [0, 3, 4, 5, 1, 2])
        #expect(KeySteps.round(4) { _ in nil } == [0, 1, 2, 3])
        #expect(KeySteps.round(0) { _ in nil } == [])
        for seed in 0..<400 {
            var dice = Dice(seed: UInt64(seed))
            let count = Int.random(in: 1...12, using: &dice)
            let jumps = (0..<count).map { _ in Bool.random(using: &dice) ? Int.random(in: 0...count, using: &dice) : nil }
            let order = KeySteps.round(count) { jumps[$0] }
            #expect(order.sorted() == Array(0..<count) && order.first == 0)
        }
    }

    private struct Dice: RandomNumberGenerator {
        var seed: UInt64
        mutating func next() -> UInt64 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return seed ^ (seed >> 29)
        }
    }

    @Test func arrowsGoWhereTheyPoint() {
        #expect(KeySteps.step(.right, from: 0, among: grid) == 1)
        #expect(KeySteps.step(.right, from: 1, among: grid) == 2)
        #expect(KeySteps.step(.right, from: 2, among: grid) == nil)
        #expect(KeySteps.step(.left, from: 5, among: grid) == 4)
        #expect(KeySteps.step(.down, from: 1, among: grid) == 4)
        #expect(KeySteps.step(.down, from: 4, among: grid) == 6)
        #expect(KeySteps.step(.up, from: 6, among: grid) == 5)
    }

    @Test func aStepPastTheEndIsNobodysUnlessItWraps() {
        #expect(KeySteps.step(.down, from: 6, among: grid, wraps: false) == nil)
        #expect(KeySteps.step(.down, from: 6, among: grid) == 0)
        #expect(KeySteps.step(.up, from: 1, among: grid, wraps: false) == nil)
        #expect(KeySteps.step(.next, from: 6, among: grid, wraps: false) == nil)
    }

    @Test func partsAreReadLineByLine() {
        #expect(KeySteps.reading(grid) == [0, 1, 2, 3, 4, 5, 6])
        #expect(KeySteps.reading(grid.reversed()) == [6, 5, 4, 3, 2, 1, 0])
        let sidebar = SplitRect(x: 0, y: 0, width: 200, height: 600)
        let page = SplitRect(x: 201, y: 0, width: 700, height: 560)
        let foot = SplitRect(x: 201, y: 560, width: 700, height: 40)
        #expect(KeySteps.reading([foot, page, sidebar]) == [2, 1, 0])
        #expect(KeySteps.reading([]) == [])
        #expect(KeySteps.reading([SplitRect(x: 4, y: 4, width: 0, height: 0)]) == [0])
    }

    @Test func nothingToStandOnIsNowhere() {
        #expect(KeySteps.step(.next, from: nil, among: []) == nil)
        #expect(KeySteps.step(.down, from: 3, among: []) == nil)
    }

    @Test(arguments: [KeySteps.Way.next, .previous, .first, .last, .up, .down, .left, .right])
    func aStepNeverLeavesTheWindow(_ way: KeySteps.Way) {
        for here in [nil] + grid.indices.map(Optional.some) {
            for wraps in [true, false] {
                guard let there = KeySteps.step(way, from: here, among: grid, wraps: wraps) else { continue }
                #expect(grid.indices.contains(there))
            }
        }
    }
}
