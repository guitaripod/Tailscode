import CCastArt
import Foundation
import IOSurface
import Metal
import TailscodeCore
import Testing

@testable import TailscodeMetal

/// Living faces printed where nobody sees them, and their pixels read: each must come out whole and alone in its own
/// picture, whoever else is on the sheet.
@Suite(.enabled(if: FacePrinter() != nil)) struct FacePrinterTests {
    private static let side = 153.0, bleed = 39.0, whole = 231
    private static let makers: [BrandMark] = [.claude, .deepSeek, .gemini, .openAI, .grok, .gemma]

    init() {
        CastArt.register { name in
            var length = 0
            return tailscode_cast_art(name, &length).map { UnsafeRawBufferPointer(start: $0, count: length) }
        }
    }

    private static let notch = FaceSeat.Round(x: bleed + side * 0.82, y: bleed + side * 0.82, radius: 24)

    private func order(
        _ index: Int, pose: FacePose = .working, tier: PowerTier = .top, at time: Double = 2.4, motion: FaceMotion? = nil, sitter: FaceSitter = FaceSitter(),
        plates: FacePlates = FacePlates()
    ) -> FacePrinter.Order {
        let crest = AgentCrest(agent: .claudeCode, name: "opencode", maker: Self.makers[index % Self.makers.count], tier: tier)
        let seat = FaceSeat(
            width: Self.whole, height: Self.whole, x: Self.bleed, y: Self.bleed, side: Self.side, heroShare: 0.7,
            disc: .init(x: Self.bleed + Self.side * 0.8, y: Self.bleed + Self.side * 0.2, radius: 34), notches: [Self.notch])
        return .init(
            ask: FaceAsk(
                sitter: sitter, motion: motion ?? FaceMotion(seed: "print\(index)", room: AuraBounds(side: 51, heroShare: 0.7, above: 13, left: 13, right: 13)), time: time,
                pose: pose, cast: .agent(crest), dark: true, seat: seat, inks: FaceInk.allCases.map { _ in SIMD4(1, 1, 1, 1) }, showing: 1),
            plates: plates)
    }

    /// What the printer said, written once before the test that waits for it reads it.
    private final class Told: @unchecked Sendable { var prints: [FacePrinter.Print] = [] }

    private func print(_ orders: [FacePrinter.Order], on printer: FacePrinter) -> [FacePrinter.Print] {
        let told = Told(), done = DispatchSemaphore(value: 0)
        printer.print(orders) {
            told.prints = $0
            done.signal()
        }
        done.wait()
        return told.prints
    }

    private func pixels(_ plate: FacePlate) -> [UInt8] {
        let surface = plate.surface
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        return (0..<surface.height).flatMap { row in
            Array(UnsafeRawBufferPointer(start: surface.baseAddress + row * surface.bytesPerRow, count: surface.width * 4))
        }
    }

    private func cover(_ pixels: [UInt8], x: Double, y: Double) -> UInt8 { pixels[(Int(y) * Self.whole + Int(x)) * 4 + 3] }

    @Test func aFaceLooksTheSameWhoeverElseIsOnTheSheet() throws {
        let printer = try #require(FacePrinter())
        let crowd = print((0..<12).map { order($0) }, on: printer)
        for index in [0, 5, 11] {
            let alone = pixels(try #require(print([order(index)], on: printer)[0].plate)), among = pixels(try #require(crowd[index].plate))
            let apart = zip(alone, among).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
            #expect(apart <= 2)
        }
    }

    @Test(arguments: FacePose.allCases) func itsPictureIsWholeAndItsRoundsAreCut(_ pose: FacePose) throws {
        let printer = try #require(FacePrinter())
        let face = pixels(try #require(print([order(0, pose: pose, tier: .rest)], on: printer)[0].plate))
        #expect(cover(face, x: Self.bleed + Self.side / 2, y: Self.bleed + Self.side * 0.55) > 200)
        #expect(cover(face, x: Self.notch.x, y: Self.notch.y) < 60, "no more of it is left there than its glow, which no round cuts")
        for corner in [0.0, Double(Self.whole - 1)] { #expect(cover(face, x: corner, y: corner) == 0) }
        for at in stride(from: 0, to: face.count, by: 4) where face[at] > face[at + 3] || face[at + 1] > face[at + 3] || face[at + 2] > face[at + 3] {
            Issue.record("a pixel brighter than it covers")
            break
        }
    }

    @Test func aFaceTakesTurnsWithFewPictures() throws {
        let printer = try #require(FacePrinter()), plates = FacePlates(), sitter = FaceSitter()
        var motion: FaceMotion?, seen: Set<ObjectIdentifier> = [], last: ObjectIdentifier?
        for beat in 0..<20 {
            let print = print([order(1, at: 2 + Double(beat) / 30, motion: motion, sitter: sitter, plates: plates)], on: printer)[0]
            motion = print.answer.motion
            #expect(!print.failed)
            guard let plate = print.plate else { continue }
            #expect(ObjectIdentifier(plate) != last, "the picture on the screen was drawn over")
            plates.hang(plate)
            last = ObjectIdentifier(plate)
            seen.insert(ObjectIdentifier(plate))
            Thread.sleep(forTimeInterval: 0.033)
        }
        #expect((2...4).contains(seen.count), "\(seen.count) pictures")
    }

    @Test func aFaceWhoseEveryPictureIsInUseIsRefusedAndAskedAgain() throws {
        let printer = try #require(FacePrinter()), plates = FacePlates()
        let taken = (0..<5).map { print([order(2, at: 2 + Double($0), plates: plates)], on: printer)[0] }
        #expect(taken.prefix(4).allSatisfy { $0.plate != nil && !$0.failed })
        #expect(taken[4].plate == nil && taken[4].failed)
        try plates.drop(#require(taken[0].plate))
        Thread.sleep(forTimeInterval: 0.04)
        #expect(print([order(2, at: 9, plates: plates)], on: printer)[0].plate != nil)
    }

    @Test func itPrintsAgainAfterLettingGoOfEverything() throws {
        let printer = try #require(FacePrinter())
        let before = pixels(try #require(print([order(3)], on: printer)[0].plate))
        printer.release()
        #expect(pixels(try #require(print([order(3)], on: printer)[0].plate)) == before)
    }
}
