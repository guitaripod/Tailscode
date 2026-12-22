import CodingAgentKit
import Foundation

/// What is written on the page as it is seen: words that changed giving way to the new ones, words
/// that moved gliding to their place, bars filling to where they now stand. A page is handed over
/// whole; what became of each thing on it is worked out here.
struct ColosseumPrint: Sendable {
    /// One picture of words where it is now.
    struct Word: Sendable {
        var said: ColosseumInscription
        var since: Double
        /// Where it was before it was moved, and when it was.
        var from: ColosseumPoint
        var moved: Double
    }

    struct Fixed: Sendable {
        var said: ColosseumFixture
        var since: Double
    }

    private(set) var words: [Word] = []
    private(set) var fixed: [Fixed] = []
    /// Words that are on their way out, and since when.
    private(set) var leaving: [(word: Word, since: Double)] = []
    private(set) var leavingFixed: [(fixed: Fixed, since: Double)] = []
    private var wipe = -1

    static let comes = 0.26
    static let goes = 0.18
    static let glides = 0.40

    /// Takes a page. After the sheet was wiped, or when `cuts`, nothing of the old one can be shown
    /// again. `heaved` is how much further down the ground of an island is on it, from which all that
    /// is written there is measured.
    mutating func read(_ page: ColosseumPage, at time: Double, cuts: Bool, heaved: [Int: Double] = [:]) {
        let fresh = cuts || wipe != page.sheetWipe
        wipe = page.sheetWipe
        if !fresh, !heaved.isEmpty { heave(by: heaved) }
        leaving.removeAll { fresh || time - $0.since > Self.goes }
        leavingFixed.removeAll { fresh || time - $0.since > Self.goes }
        var old = Dictionary(words.map { ($0.said.key, $0) }, uniquingKeysWith: { first, _ in first })
        var next: [Word] = []
        next.reserveCapacity(page.inscriptions.count)
        for said in page.inscriptions {
            let place = ColosseumPoint(x: said.x, y: said.y)
            guard !fresh, let was = old.removeValue(forKey: said.key), was.said.slot == said.slot else {
                next.append(Word(said: said, since: fresh ? -9 : time, from: place, moved: -9))
                continue
            }
            var word = Word(said: said, since: was.since, from: was.from, moved: was.moved)
            if said.x != was.said.x || said.y != was.said.y {
                word.from = Self.place(was, at: time)
                word.moved = time
            }
            if said.region != was.said.region, !said.swaps {
                leaving.append((was, time))
                word.since = time
                word.from = place
                word.moved = -9
            }
            next.append(word)
        }
        if !fresh { for (_, word) in old { leaving.append((word, time)) } }
        words = next
        var before = Dictionary(fixed.map { ($0.said.key, $0) }, uniquingKeysWith: { first, _ in first })
        var fixtures: [Fixed] = []
        fixtures.reserveCapacity(page.fixtures.count)
        for said in page.fixtures {
            guard !fresh, let was = before.removeValue(forKey: said.key), was.said.slot == said.slot else {
                fixtures.append(Fixed(said: said, since: fresh ? -9 : time))
                continue
            }
            fixtures.append(Fixed(said: said, since: was.since))
        }
        if !fresh { for (_, one) in before { leavingFixed.append((one, time)) } }
        fixed = fixtures
    }

    /// Has everything written on an island keep its place on it.
    private mutating func heave(by ways: [Int: Double]) {
        func moved(_ word: Word) -> Word {
            guard let way = word.said.slot.flatMap({ ways[$0] }) else { return word }
            var word = word
            word.said.y += way
            word.from.y += way
            return word
        }
        func moved(_ one: Fixed) -> Fixed {
            guard let way = one.said.slot.flatMap({ ways[$0] }) else { return one }
            var one = one
            one.said.rect.y += way
            return one
        }
        words = words.map(moved)
        fixed = fixed.map(moved)
        leaving = leaving.map { (moved($0.word), $0.since) }
        leavingFixed = leavingFixed.map { (moved($0.fixed), $0.since) }
    }

    /// Whether anything on it is still on its way.
    func moves(at time: Double) -> Bool {
        !leaving.isEmpty && leaving.contains { time - $0.since < Self.goes }
            || words.contains { time - $0.since < Self.comes || time - $0.moved < Self.glides }
            || fixed.contains { time - $0.since < Self.comes }
    }

    static func place(_ word: Word, at time: Double) -> ColosseumPoint {
        let to = ColosseumPoint(x: word.said.x, y: word.said.y)
        let k = ColosseumMath.unit((time - word.moved) / glides)
        guard k < 1 else { return to }
        return ColosseumPoint.mix(word.from, to, ColosseumMath.easeOut(k))
    }
}
