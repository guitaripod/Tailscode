#if canImport(CoreAI)
    import CoreGraphics
    import Foundation
    import Testing

    @testable import TailscodeOnDevice

    /// The parts of the painter that are ours rather than the model's, held to what the libraries it was
    /// published for answer (`scripts/device-image/fixtures.py`).
    @Suite("The painter inside the device")
    struct PainterTests {
        private struct Reference: Decodable {
            struct Turn: Decodable {
                let prompt: String
                let ids: [Int32]
            }

            struct Noise: Decodable {
                let first: [Float]
                let last: [Float]
                let sum: Double
            }

            let prompts: [Turn]
            let noise: [String: Noise]
            let levels: [String: [Float]]
        }

        private static let folder = Bundle.module.resourceURL!.appending(path: "Painter")
        private let reference: Reference
        private let words: PaintWords

        init() throws {
            reference = try JSONDecoder().decode(
                Reference.self, from: Data(contentsOf: Self.folder.appending(path: "reference.json")))
            words = try PaintWords(contentsOf: Self.folder.appending(path: "words.bin"))
        }

        @Test("A prompt is read as the numbers its own tokenizer gives")
        func tokens() {
            for turn in reference.prompts {
                #expect(KleinWords.ids(of: turn.prompt, with: words, limit: 512) == turn.ids, "\(turn.prompt)")
            }
        }

        @Test("A prompt too long loses its end and never the turn that closes it")
        func longPrompt() throws {
            let short = try #require(reference.prompts.first)
            let long = Array(repeating: short.prompt, count: 200).joined(separator: " ")
            let ids = KleinWords.ids(of: long, with: words, limit: 160)
            #expect(ids.count == 160)
            #expect(ids.prefix(3) == short.ids.prefix(3))
            #expect(ids.suffix(8) == short.ids.suffix(8))
        }

        @Test("A file that is not a word table is refused")
        func badTable() throws {
            let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: url) }
            try Data(repeating: 7, count: 400).write(to: url)
            #expect(throws: PaintWords.Failure.self) { try PaintWords(contentsOf: url) }
        }

        @Test("A seed draws the noise it draws everywhere else")
        func noise() throws {
            for (seed, drawn) in reference.noise {
                var noise = PaintNoise(seed: try #require(UInt32(seed)))
                let normals = noise.normals(1024 * 128)
                #expect(Self.isNear(Array(normals.prefix(20)), drawn.first, 1e-5))
                #expect(Self.isNear(Array(normals.suffix(20)), drawn.last, 1e-5))
                #expect(abs(normals.reduce(0) { $0 + Double($1) } - drawn.sum) < 0.05)
            }
        }

        @Test("The steps are the ones the model was distilled for")
        func levels() throws {
            guard #available(macOS 27.0, iOS 27.0, *) else { return }
            for (steps, levels) in reference.levels {
                let ours = KleinPainter.levels(steps: try #require(Int(steps)), tokens: 1024)
                #expect(Self.isNear(ours, levels, 1e-5))
            }
        }

        @Test("Latents come back from the autoencoder's planes as they went")
        func latents() {
            let shape = PaintShape(width: 512, height: 256)
            let tokens = (0..<shape.tokens * 128).map { Float($0 % 977) / 400 - 1.2 }
            #expect(Self.isNear(KleinLatents.packed(KleinLatents.unpacked(tokens, shape), shape), tokens, 1e-4))
        }

        @Test("A picture goes in and out of planes unchanged, and a wide one is cut to its middle")
        func pixels() throws {
            let side = 32
            let ramp = (0..<side * side * 3).map { Float($0 % 256) / 127.5 - 1 }
            let image = try #require(PaintPixels.image(ramp, width: side, height: side))
            let planes = try #require(PaintPixels.planes(image, width: side, height: side))
            #expect(Self.isNear(planes, ramp, 0.5 / 127.5))
            var wide = [Float](repeating: -1, count: side * 3 * side * 3)
            for channel in 0..<3 {
                for row in 0..<side {
                    for column in side..<side * 2 { wide[(channel * side + row) * side * 3 + column] = 1 }
                }
            }
            let strip = try #require(PaintPixels.image(wide, width: side * 3, height: side))
            let middle = try #require(PaintPixels.planes(strip, width: side, height: side))
            #expect(middle.allSatisfy { $0 > 0.98 })
        }

        private static func isNear(_ ours: [Float], _ theirs: [Float], _ error: Float) -> Bool {
            ours.count == theirs.count && zip(ours, theirs).allSatisfy { abs($0 - $1) <= error }
        }
    }
#endif
