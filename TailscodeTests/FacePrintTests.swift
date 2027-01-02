import IOSurface
import TailscodeCore
import TailscodeMetal
import Testing
import UIKit

@testable import Tailscode

/// The GPU's picture of a face beside the one the painters make: a face changes hands between them while somebody
/// looks at it, so the two have to be one picture.
@MainActor
@Suite("A printed face", .enabled(if: FacePrinter() != nil))
struct FacePrintTests {
    private nonisolated static let side: CGFloat = 51, bleed: CGFloat = 13, scale: CGFloat = 3
    private nonisolated static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private nonisolated static let makers: [BrandMark] = [.claude, .deepSeek, .gemini, .onyxKing, .snowDragon, .starRedRook]

    private struct Setup {
        let crest: AgentCrest, pose: FacePose, seed: String
        let layout: (box: CGRect, disc: CGRect?), badge: CGRect?
        let inks: [CGColor]

        @MainActor init(_ index: Int, pose: FacePose) {
            let tiers = PowerTier.allCases
            self.pose = pose
            crest = AgentCrest(agent: .claudeCode, name: "opencode", maker: FacePrintTests.makers[index % 6], tier: tiers[index % tiers.count])
            seed = "print\(index)"
            layout = FacePainter.layout(side: FacePrintTests.side, corner: crest.corner != nil)
            badge = index % 2 == 1 ? FacePainter.badge(.unread, side: FacePrintTests.side)?.disc : nil
            let traits = UITraitCollection(userInterfaceStyle: .dark), crest = crest
            inks = FaceInk.allCases.map { $0.color(crest: crest, traits: traits).cgColor }
        }

        var canvas: CGRect { layout.box.insetBy(dx: -FacePrintTests.bleed, dy: -FacePrintTests.bleed) }

        var motion: FaceMotion {
            let bleed = Double(FacePrintTests.bleed)
            return FaceMotion(seed: seed, room: AuraBounds(side: Double(FacePrintTests.side), heroShare: 0.7, above: bleed, left: bleed, right: bleed))
        }

        var seat: FaceSeat {
            let scale = FacePrintTests.scale, canvas = canvas, whole = Int((canvas.width * scale).rounded(.up))
            func round(_ disc: CGRect) -> FaceSeat.Round {
                FaceSeat.Round(x: (disc.midX - canvas.minX) * scale, y: (disc.midY - canvas.minY) * scale, radius: disc.width / 2 * scale)
            }
            return FaceSeat(
                width: whole, height: whole, x: FacePrintTests.bleed * scale, y: FacePrintTests.bleed * scale, side: layout.box.width * scale, heroShare: 0.7,
                disc: layout.disc.map(round), notches: [badge].compactMap { $0 }.map(round))
        }

        func painted(_ frame: FaceFrame) -> CGImage? {
            let shift = CGAffineTransform(translationX: -canvas.minX, y: -canvas.minY), inks = inks
            let painter = FacePainter(
                box: layout.box.applying(shift), disc: layout.disc?.applying(shift), notches: [badge].compactMap { $0?.applying(shift) }, ink: { inks[$0.rawValue] },
                dark: true)
            return FaceAuraPress.image(size: canvas.size, scale: FacePrintTests.scale) { context in
                for glow in painter.glowCircles(frame.aura) {
                    let colors = FacePainter.glowStops.compactMap { glow.color.copy(alpha: glow.alpha * $0.share) } as CFArray
                    guard let gradient = CGGradient(colorsSpace: FacePrintTests.space, colors: colors, locations: FacePainter.glowStops.map(\.location)) else { continue }
                    context.drawRadialGradient(gradient, startCenter: glow.center, startRadius: 0, endCenter: glow.center, endRadius: glow.radius, options: [])
                }
                painter.paintAura(frame.aura, glows: false, in: context)
                painter.paintFace(frame, in: context)
            }
        }
    }

    /// What the printer said, written once before the test that waits for it reads it.
    private final class Told: @unchecked Sendable { var prints: [FacePrinter.Print] = [] }

    private static func bytes(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    private static func bytes(_ plate: FacePlate) -> [UInt8] {
        let surface = plate.surface
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        return (0..<surface.height).flatMap { row in
            Array(UnsafeRawBufferPointer(start: surface.baseAddress + row * surface.bytesPerRow, count: surface.width * 4))
        }
    }

    @Test("is the painters' picture to the eye, in every pose, form and set", arguments: [FacePose.working, .idle, .thinking, .waiting, .done, .error])
    func same(_ pose: FacePose) throws {
        let printer = try #require(FacePrinter()), setups = (0..<6).map { Setup($0, pose: pose) }
        for setup in setups { for mark in [setup.crest.hero, setup.crest.corner].compactMap({ $0 }) { SculptStudio.shared.prepare(mark, side: 107) } }
        let told = Told(), done = DispatchSemaphore(value: 0)
        printer.print(
            setups.map { setup in
                FacePrinter.Order(
                    ask: FaceAsk(
                        sitter: FaceSitter(), motion: setup.motion, time: 2.4, pose: pose, cast: .agent(setup.crest), dark: true, seat: setup.seat,
                        inks: setup.inks.map(\.dye), showing: 1), plates: FacePlates())
            }
        ) {
            told.prints = $0
            done.signal()
        }
        done.wait()
        for (setup, print) in zip(setups, told.prints) {
            var motion = setup.motion
            let frame = motion.frame(at: 2.4, pose: pose, cast: .agent(setup.crest), dark: true)
            let old = Self.bytes(try #require(setup.painted(frame))), new = Self.bytes(try #require(print.plate))
            try #require(old.count == new.count)
            let apart = zip(old, new).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            #expect(Double(apart) / Double(old.count) < 1.5, "\(setup.crest.hero?.rawValue ?? "") as \(setup.crest.tier)")
        }
    }
}
