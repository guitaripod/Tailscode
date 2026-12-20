import CoreGraphics
import Foundation
import Metal
import Testing
import TailscodeCore

@testable import TailscodeMetal

@Suite struct MeterRendererTests {
    private let scale = 3.0
    private let pad = 10.0

    private func look(fill: Double, canvas: String = "#1c1c1e") -> MeterLook {
        let spectrum = UsageSpectrum(canvas: canvas)
        return MeterLook(
            spectrum: spectrum, style: UsageBarStyle(fill: fill, tone: .quiet),
            track: PresenceRGB(red: 0.33, green: 0.33, blue: 0.35), trackAlpha: 0.6,
            ground: PresenceRGB(hex: canvas)!, tickInk: PresenceRGB(red: 1, green: 1, blue: 1))
    }

    private func bar(fill: Double, marks: MeterMarks = MeterMarks(), frame: MeterFrame? = nil)
        -> (MeterDraw, width: Int, height: Int)
    {
        let width = Int((300 + pad * 2) * scale)
        let height = Int((6 + pad * 2) * scale)
        let draw = MeterDraw(
            shape: .bar, scale: scale,
            body: CGRect(x: pad * scale, y: pad * scale, width: 300 * scale, height: 6 * scale),
            frame: frame ?? MeterFrame(fill: fill), marks: marks, look: look(fill: fill))
        return (draw, width, height)
    }

    private func pixel(_ bytes: [UInt8], width: Int, x: Int, y: Int) -> (
        red: Double, green: Double, blue: Double, alpha: Double
    ) {
        let index = (y * width + x) * 4
        return (
            Double(bytes[index + 2]) / 255, Double(bytes[index + 1]) / 255,
            Double(bytes[index]) / 255, Double(bytes[index + 3]) / 255
        )
    }

    @Test func uniformsMatchTheShadersLayout() {
        #expect(MemoryLayout<MeterUniforms>.stride == (15 + MeterShaders.maxSparks) * 16)
    }

    @Test func theHeadsColourIsReadOffTheWalkAsItsTextureIsFiltered() {
        let walk = MeterWalk(spectrum: UsageSpectrum(canvas: "#1c1c1e"))
        let count = walk.samples.count
        #expect(walk.color(at: 0) == walk.samples[0])
        #expect(walk.color(at: 1) == walk.samples[count - 1])
        #expect(walk.color(at: .nan) == walk.samples[0])
        for index in [3, 100, 200] {
            #expect(walk.color(at: (Double(index) + 0.5) / Double(count)) == walk.samples[index])
            let between = walk.color(at: (Double(index) + 1) / Double(count))
            let low = walk.samples[index]
            let high = walk.samples[index + 1]
            #expect(abs(between.red - (low.red + high.red) / 2) < 1e-9)
            #expect(abs(between.blue - (low.blue + high.blue) / 2) < 1e-9)
        }
        let ink = PresenceRGB(red: 0.2, green: 0.4, blue: 0.6)
        #expect(MeterWalk(ink: ink).color(at: 0.37) == ink)
    }

    @Test func aBarWalksTheSpectrumUpToItsHeadAndShowsTheTrackBeyond() throws {
        let renderer = try #require(MeterRenderer.shared)
        let (draw, width, height) = bar(fill: 0.5)
        let bytes = try #require(renderer.pixels(of: draw, width: width, height: height))
        let centre = height / 2
        let quarter = Int((pad + 300 * 0.27) * scale)
        let filled = pixel(bytes, width: width, x: quarter, y: centre)
        #expect(filled.alpha > 0.99)
        let expected = UsageSpectrum(canvas: "#1c1c1e").color(at: 0.27)
        #expect(abs(filled.blue - expected.blue) < 0.3)
        #expect(filled.blue > filled.red)
        let empty = pixel(bytes, width: width, x: Int((pad + 300 * 0.85) * scale), y: centre)
        #expect(empty.alpha > 0.3 && empty.alpha < 0.8)
        let corner = pixel(bytes, width: width, x: 1, y: 1)
        #expect(corner.alpha < 0.01)
        let farBelow = pixel(bytes, width: width, x: Int((pad + 300 * 0.8) * scale), y: height - 2)
        #expect(farBelow.alpha < 0.01)
    }

    @Test func theTickStandsOverTheBarInItsInk() throws {
        let renderer = try #require(MeterRenderer.shared)
        let (draw, width, height) = bar(fill: 0.3, marks: MeterMarks(tick: 0.6))
        let bytes = try #require(renderer.pixels(of: draw, width: width, height: height))
        let x = Int(((pad + 300 * 0.6) * scale).rounded())
        let above = pixel(bytes, width: width, x: x, y: Int((pad - 2.5) * scale))
        #expect(above.alpha > 0.95)
        #expect(above.red > 0.9 && above.green > 0.9 && above.blue > 0.9)
        let beside = pixel(bytes, width: width, x: x + Int(4 * scale), y: Int((pad - 2.5) * scale))
        #expect(beside.alpha < 0.05)
    }

    @Test func theTailIsStripedBetweenTheHeadAndWhereItLands() throws {
        let renderer = try #require(MeterRenderer.shared)
        let (draw, width, height) = bar(fill: 0.4, marks: MeterMarks(tailEnd: 0.8))
        let bytes = try #require(renderer.pixels(of: draw, width: width, height: height))
        let centre = height / 2
        let tail = (Int((pad + 300 * 0.5) * scale)..<Int((pad + 300 * 0.7) * scale)).map {
            pixel(bytes, width: width, x: $0, y: centre).alpha
        }
        #expect(tail.max()! - tail.min()! > 0.2)
        let beyond = (Int((pad + 300 * 0.82) * scale)..<Int((pad + 300 * 0.88) * scale)).map {
            pixel(bytes, width: width, x: $0, y: centre).alpha
        }
        #expect(beyond.max()! - beyond.min()! < 0.12)
    }

    @Test func aRingFillsClockwiseFromTwelve() throws {
        let renderer = try #require(MeterRenderer.shared)
        let size = Int((104 + pad * 2) * scale)
        let draw = MeterDraw(
            shape: .ring, scale: scale,
            body: CGRect(x: pad * scale, y: pad * scale, width: 104 * scale, height: 104 * scale),
            ringThickness: 10 * scale, frame: MeterFrame(fill: 0.5), marks: MeterMarks(),
            look: look(fill: 0.5))
        let bytes = try #require(renderer.pixels(of: draw, width: size, height: size))
        let radius = (104 - 10) / 2 * scale
        let centre = Double(size) / 2
        func at(_ turn: Double) -> (red: Double, green: Double, blue: Double, alpha: Double) {
            let angle = 2 * Double.pi * turn
            return pixel(
                bytes, width: size, x: Int(centre + radius * sin(angle)),
                y: Int(centre - radius * cos(angle)))
        }
        #expect(at(0.28).alpha > 0.99)
        #expect(at(0.72).alpha < 0.8)
        let middle = pixel(bytes, width: size, x: Int(centre), y: Int(centre))
        #expect(middle.alpha < 0.05)
    }

    @Test func theGlowFadesOutBeforeTheDrawablesEdge() throws {
        let renderer = try #require(MeterRenderer.shared)
        let (draw, width, height) = bar(
            fill: 1, frame: MeterFrame(fill: 1, heat: 1, breath: 1, overload: 1))
        var wall = draw
        wall.look.glow = 1
        let bytes = try #require(renderer.pixels(of: wall, width: width, height: height))
        for x in stride(from: 0, to: width, by: 7) {
            #expect(pixel(bytes, width: width, x: x, y: 0).alpha < 0.02)
            #expect(pixel(bytes, width: width, x: x, y: height - 1).alpha < 0.02)
        }
        for y in 0..<height {
            #expect(pixel(bytes, width: width, x: width - 1, y: y).alpha < 0.02)
        }
    }

    @Test func theSameFrameDrawsTheSamePixels() throws {
        let renderer = try #require(MeterRenderer.shared)
        var motion = MeterMotion(
            id: "same", reading: MeterReading(fill: 0.95, state: .critical, hasTail: true))
        let frame = motion.frame(at: 77.3, liveliness: .live)
        let (draw, width, height) = bar(
            fill: 0.95, marks: MeterMarks(tick: 0.5, tailEnd: 1), frame: frame)
        let first = renderer.pixels(of: draw, width: width, height: height)
        let second = renderer.pixels(of: draw, width: width, height: height)
        #expect(first == second)
    }

    @Test func walksAreKeptAsTexturesAndBounded() throws {
        let renderer = try #require(MeterRenderer(device: MTLCreateSystemDefaultDevice()))
        for index in 0..<(MeterRenderer.walkCapacity + 8) {
            _ = renderer.walkTexture(
                MeterWalk(ink: PresenceRGB(red: Double(index) / 100, green: 0.2, blue: 0.3)))
        }
        #expect(renderer.walkCount == MeterRenderer.walkCapacity)
        let walk = MeterWalk(spectrum: UsageSpectrum(canvas: "#ffffff"))
        let first = renderer.walkTexture(walk)
        let second = renderer.walkTexture(walk)
        #expect(first === second)
    }
}
