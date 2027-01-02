import Foundation
import Testing

@testable import TailscodeCore

@Suite("Every living face on one sheet")
struct FaceSheetTests {
    init() { CastArtForTests.register() }

    private static let side = 153.0, bleed = 39.0
    private static let makers: [BrandMark] = [.claude, .deepSeek, .gemini, .openAI, .grok, .gemma]
    private static let inks = FaceInk.allCases.map { _ in SIMD4<Float>(1, 1, 1, 1) }

    private static func seat(_ side: Double = side) -> FaceSeat {
        let whole = Int((side + bleed * 2).rounded(.up))
        return FaceSeat(
            width: whole, height: whole, x: bleed, y: bleed, side: side, heroShare: 0.7,
            disc: .init(x: bleed + side * 0.8, y: bleed + side * 0.2, radius: side * 0.22))
    }

    private static func ask(
        _ index: Int, pose: FacePose = .working, at time: Double = 2.4, motion: FaceMotion? = nil, sitter: FaceSitter = FaceSitter(), tier: PowerTier = .rest,
        seat: FaceSeat = seat(), showing: Int = 1
    ) -> FaceAsk {
        let crest = AgentCrest(agent: .claudeCode, name: "opencode", maker: makers[index % makers.count], tier: tier)
        return FaceAsk(
            sitter: sitter, motion: motion ?? FaceMotion(seed: "sheet\(index)", room: AuraBounds(side: side / 3, heroShare: 0.7, above: 13, left: 13, right: 13), area: .lists),
            time: time, pose: pose, cast: .agent(crest), dark: true, seat: seat, inks: inks, showing: showing)
    }

    @Test("nobody stands on anybody else, and everybody stands on the sheet", arguments: [1, 2, 7, 12, 40])
    func apart(_ count: Int) throws {
        let asks = (0..<count).map { Self.ask($0, seat: Self.seat($0 % 3 == 0 ? 90 : Self.side)) }
        let sheet = try #require(FaceDrafter().draft(asks).sheet)
        #expect(sheet.cells.map(\.face) == Array(0..<count))
        for (index, cell) in sheet.cells.enumerated() {
            #expect(cell.width == asks[index].seat.width && cell.height == asks[index].seat.height)
            #expect(cell.x >= 0 && cell.y >= 0 && cell.x + cell.width <= sheet.width && cell.y + cell.height <= sheet.height)
            for other in sheet.cells[(index + 1)...] {
                let isApart =
                    cell.x + cell.width <= other.x || other.x + other.width <= cell.x || cell.y + cell.height <= other.y || other.y + other.height <= cell.y
                #expect(isApart)
            }
        }
    }

    @Test("two dozen faces take hardly more steps than the busiest of them alone")
    func together() throws {
        let asks = { (0..<24).map { Self.ask($0, tier: .top) } }
        let most = try asks().map { try #require(FaceDrafter().draft([$0]).sheet).steps.count }.max() ?? 0
        let all = try #require(FaceDrafter().draft(asks()).sheet)
        #expect(all.steps.count <= most * 2, "\(all.steps.count) steps for all, \(most) for one")
        #expect(all.pages.count <= Self.makers.count + 1)
    }

    @Test("every step stays inside what the sheet holds, and every corner inside the face it belongs to or its glow")
    func whole() throws {
        for pose in FacePose.allCases {
            let sheet = try #require(FaceDrafter().draft((0..<6).map { Self.ask($0, pose: pose, tier: .top) }).sheet)
            for step in sheet.steps {
                let isCounted = [.wind, .flip, .add, .cut].contains(step.kind)
                #expect(step.count > 0 && step.count % 3 == 0)
                #expect(step.start >= 0 && step.start + step.count <= (isCounted ? sheet.points.count : sheet.indices.count))
                #expect(step.page < sheet.pages.count)
            }
            #expect(sheet.indices.allSatisfy { Int($0) < sheet.corners.count })
            #expect(sheet.points.allSatisfy { $0.x.isFinite && $0.y.isFinite } && sheet.corners.allSatisfy { $0.at.x.isFinite && $0.at.y.isFinite })
        }
    }

    @Test("a face that looks the same is not drawn again, and one that was told something new is")
    func still() throws {
        let drafter = FaceDrafter(), sitter = FaceSitter()
        let first = drafter.draft([Self.ask(0, sitter: sitter)])
        #expect(first.sheet != nil && first.answers[0].isDrawn)
        let motion = first.answers[0].motion
        let again = drafter.draft([Self.ask(0, motion: motion, sitter: sitter)])
        #expect(again.sheet == nil && !again.answers[0].isDrawn)
        #expect(drafter.draft([Self.ask(0, motion: motion, sitter: sitter, showing: 2)]).answers[0].isDrawn)
        #expect(drafter.draft([Self.ask(0, motion: motion, sitter: sitter, seat: Self.seat(120), showing: 2)]).answers[0].isDrawn)
    }

    @Test("a working face keeps moving, so it is drawn again soon")
    func moving() {
        let drafter = FaceDrafter(), sitter = FaceSitter()
        var motion: FaceMotion?, drawn = 0
        for beat in 0..<30 {
            let answer = drafter.draft([Self.ask(0, at: 2 + Double(beat) / 30, motion: motion, sitter: sitter)]).answers[0]
            motion = answer.motion
            if answer.isDrawn { drawn += 1 }
        }
        #expect(drawn > 10)
    }

    @Test("where it stands is what the painters would have drawn")
    func same() {
        for pose in FacePose.allCases {
            let ask = Self.ask(2, pose: pose)
            var motion = ask.motion
            let frame = motion.frame(at: ask.time, pose: pose, cast: ask.cast, dark: true)
            let answer = FaceDrafter().draft([ask]).answers[0]
            #expect(answer.opacity == frame.opacity && answer.evolves == frame.evolving)
        }
    }

    @Test("one that begins to transform is left to whoever paints one face at a time")
    func transforms() {
        let drafter = FaceDrafter(), sitter = FaceSitter()
        let calm = drafter.draft([Self.ask(0, at: 2, sitter: sitter, tier: .rest)]).answers[0]
        let risen = drafter.draft([Self.ask(0, at: 2.1, motion: calm.motion, sitter: sitter, tier: .top)])
        #expect(risen.answers[0].evolves == !risen.answers[0].isDrawn)
        #expect((risen.sheet == nil) == risen.answers[0].evolves)
    }

    @Test("a stroke and a fill count the same shape wherever on the sheet they stand")
    func moved() throws {
        let alone = try #require(FaceDrafter().draft([Self.ask(3, tier: .top)]).sheet)
        let second = try #require(FaceDrafter().draft([Self.ask(1, tier: .top), Self.ask(3, tier: .top)]).sheet)
        let shift = SIMD2(Float(second.cells[1].x), Float(second.cells[1].y))
        let low = second.cells[1].x, moved = second.points.filter { $0.x >= Float(low) }.map { $0 - shift }
        #expect(moved.count == alone.points.count)
        #expect(zip(moved, alone.points).allSatisfy { abs($0.x - $1.x) < 0.01 && abs($0.y - $1.y) < 0.01 })
    }
}
