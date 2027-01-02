#if canImport(CoreAI)
    import Accelerate
    import CoreAI
    import CoreGraphics
    import Foundation

    /// What a picture is asked for with.
    struct PaintAsk: Sendable {
        var prompt: String
        var seed: UInt32
        var steps = 4
        var reference: CGImage?
    }

    /// The size a painter was compiled for.
    struct PaintShape: Hashable, Sendable {
        let width: Int
        let height: Int

        static let square = PaintShape(width: 512, height: 512)

        var columns: Int { width / 16 }
        var rows: Int { height / 16 }
        var tokens: Int { columns * rows }
        var half: PaintShape { PaintShape(width: width / 2, height: height / 2) }
    }

    /// Where a painter stands, for a screen and for a log.
    enum PaintEvent: Sendable {
        case reading
        case painting(step: Int, of: Int)
        case developing
        case took(String, Duration)
    }

    /// FLUX.2 [klein] 4B on the chip it runs on, straight on Core AI.
    ///
    /// Each part is opened once and the work that can overlap does: the transformer is read in while
    /// the words are, and the decoder while the picture is painted. The words are read by two halves of
    /// an encoder, which fit beside an open transformer one after the other and not as one. The words of
    /// a prompt are kept, so another picture of the same words starts at its first step, and the
    /// transformer stays open between pictures until `release` says the memory is wanted elsewhere.
    @available(iOS 27.0, macOS 27.0, *)
    actor KleinPainter {
        typealias Report = @Sendable (PaintEvent) -> Void

        private static let channels = 128
        private static let shape = PaintShape.square
        private static let keptPrompts = 4

        private enum Part: String {
            case firstHalf = "Encoder1"
            case secondHalf = "Encoder2"
            case painter = "Painter"
            case decoder = "Decoder"
            case eye = "Eye"

            static let encoder = [firstHalf, secondHalf]
            /// The small ones, whose shaders are made beside the painting of the first picture ever.
            static let rehearsed = [decoder, eye]
        }

        /// What is painted from, which decides the painter's function and how long a text it can read.
        private enum Source: String {
            case words = "w"
            case picture = "e"

            var lengths: [Int] { self == .words ? [64, 160, 512] : [64, 160] }
        }

        private struct Words {
            let prompt: String
            let length: Int
            let values: NDArray
        }

        private let folder: URL
        private let shortest: Int
        private let overlaps: Bool
        private var parts: [Part: PaintPart] = [:]
        private var opening: [Part: Task<PaintPart, any Error>] = [:]
        private var functions: [Part: (name: String, model: PaintModel)] = [:]
        private var said: [Words] = []
        private var expecting: Task<Void, Never>?
        private var isPainting = false
        private var isLeaving = false

        /// Whether both large parts can be read in at once. They are four gigabytes, and on a device
        /// with eight each pushes the other back out to the disk it just came from: an iPad Pro with an
        /// M1 then took 32 seconds over a picture that takes 21.
        static let hasRoomToOverlap = ProcessInfo.processInfo.physicalMemory > 10_000_000_000

        init(folder: URL, shortest: Int = 64, overlaps: Bool = hasRoomToOverlap) {
            self.folder = folder
            self.shortest = shortest
            self.overlaps = overlaps
        }

        /// Lets go of everything that can be opened again, and keeps the words, which are small. A
        /// picture being painted is finished first.
        func release() {
            guard !isPainting else { return isLeaving = true }
            isLeaving = false
            expecting?.cancel()
            expecting = nil
            opening.values.forEach { $0.cancel() }
            opening = [:]
            functions = [:]
            parts = [:]
        }

        /// Opens what the next picture needs before it is asked for, so that it starts with its words. What
        /// the system has not prepared yet is prepared first, a part at a time: the transformer takes five
        /// gigabytes of address space while it is, and with another beside it that is more than an iPhone
        /// gives an app. It is opened before the encoder for the same reason.
        func expect(report: @escaping Report = { _ in }) {
            guard !isPainting, expecting == nil else { return }
            let wanted = ((overlaps ? [.painter] : []) + Part.encoder).filter { functions[$0] == nil }
            guard !wanted.isEmpty else { return }
            expecting = Task {
                for part in [.painter] + Part.encoder where !Task.isCancelled && !isPrepared(part) {
                    _ = try? await open(part, report)
                }
                if !Task.isCancelled { start(wanted, report) }
                for part in wanted where !Task.isCancelled {
                    _ = try? await load(Source.words.rawValue + "\(shortest)", of: part, report)
                }
                expecting = nil
            }
        }

        /// Has the system prepare every part it has not met yet, the transformer first and each alone, because one
        /// takes more address space while it is prepared than it ever does again.
        func prepare(progress: @Sendable (Double) -> Void, report: @escaping Report = { _ in }) async throws {
            let shares: [(part: Part, share: Double)] = [
                (.painter, 0.5), (.firstHalf, 0.2), (.secondHalf, 0.2), (.decoder, 0.05), (.eye, 0.05),
            ]
            var done = 0.0
            for (part, share) in shares {
                try Task.checkCancellation()
                progress(done)
                if !isPrepared(part) { _ = try await open(part, report) }
                close(part)
                done += share
            }
            progress(1)
        }

        func paint(_ ask: PaintAsk, report: @escaping Report = { _ in }) async throws -> CGImage {
            isPainting = true
            defer {
                isPainting = false
                if isLeaving { release() }
            }
            await expecting?.value
            let source: Source = ask.reference == nil ? .words : .picture
            report(.reading)
            let words = try await words(of: ask.prompt, for: source, report)
            try Task.checkCancellation()
            var reference: [Float]?
            if let image = ask.reference { reference = try await look(at: image, Self.shape.half, report) }
            let brush = try await function(source.rawValue + "\(words.length)", of: .painter, report)
            start(.decoder, report)
            let isFirstLook = source == .words && !isPrepared(.eye)
            if isFirstLook { start(.eye, report) }
            defer { if isFirstLook { close(.eye) } }
            let latents = try await denoise(with: brush, ask, words: words, reference: reference, report)
            report(.developing)
            return try await develop(latents, Self.shape, report)
        }

        private func close(_ part: Part) {
            opening[part]?.cancel()
            opening[part] = nil
            functions[part] = nil
            parts[part] = nil
        }

        private func url(of part: Part) -> URL {
            folder.appendingPathComponent(part.rawValue + ".aimodelc")
        }

        private func isPrepared(_ part: Part) -> Bool {
            parts[part] != nil || PaintPart.isPrepared(at: url(of: part))
        }

        /// Starts opening parts that will be needed in this order. The disk serves one after another, so
        /// that none waits for the weights of a later one.
        private func start(_ parts: [Part], _ report: @escaping Report) {
            var before: Task<PaintPart, any Error>?
            for part in parts { before = start(part, after: before, report) }
        }

        /// Starts opening a part, unless that is already happening.
        @discardableResult
        private func start(
            _ part: Part, after before: Task<PaintPart, any Error>? = nil, _ report: @escaping Report
        ) -> Task<PaintPart, any Error> {
            if let going = opening[part] { return going }
            let url = url(of: part)
            let held = parts[part]
            let task = Task.detached(priority: .userInitiated) {
                if let held { return held }
                await (try? before?.value)?.reading.value
                try Task.checkCancellation()
                let open = try await Self.timed("open \(part.rawValue)", report) { try await PaintPart(at: url) }
                if open.isNew, Part.rehearsed.contains(part) { try? await open.function("main").rehearse() }
                return open
            }
            opening[part] = task
            return task
        }

        private func open(_ part: Part, _ report: @escaping Report) async throws -> PaintPart {
            let task = start(part, report)
            defer { if opening[part] == task { opening[part] = nil } }
            let open = try await task.value
            try Task.checkCancellation()
            parts[part] = open
            return open
        }

        /// A function of a part, for which the parts that are open and not needed now make room if they must.
        private func function(_ name: String, of part: Part, _ report: @escaping Report) async throws -> PaintModel {
            do {
                return try await load(name, of: part, report)
            } catch PaintFailure.noRoom where parts.keys.contains(where: { $0 != part }) {
                for other in parts.keys where other != part { close(other) }
                return try await load(name, of: part, report)
            }
        }

        private func load(_ name: String, of part: Part, _ report: @escaping Report) async throws -> PaintModel {
            if let loaded = functions[part], loaded.name == name { return loaded.model }
            functions[part] = nil
            let open = try await open(part, report)
            let model = try await Self.timed("load \(part.rawValue) \(name)", report) { try open.function(name) }
            functions[part] = (name, model)
            return model
        }

        private static func timed<T>(
            _ name: String, _ report: Report, isolation: isolated (any Actor)? = #isolation,
            _ body: () async throws -> T
        ) async rethrows -> T {
            let start = ContinuousClock.now
            let value = try await body()
            report(.took(name, start.duration(to: .now)))
            return value
        }

        private func words(
            of prompt: String, for source: Source, _ report: @escaping Report
        ) async throws -> Words {
            let limit = source.lengths.last ?? 0
            let table = try PaintWords(contentsOf: folder.appendingPathComponent("words.bin"))
            let ids = KleinWords.ids(of: prompt, with: table, limit: limit)
            let length = source.lengths.first { $0 >= max(ids.count, shortest) } ?? limit
            if let found = said.firstIndex(where: { $0.prompt == prompt && $0.length == length }) {
                let kept = said.remove(at: found)
                said.append(kept)
                Part.encoder.forEach(close)
                return kept
            }
            start(Part.encoder + (overlaps ? [.painter] : []).filter(isPrepared), report)
            let values = try await encoded(ids, length, report)
            let words = Words(prompt: prompt, length: length, values: values)
            said.append(words)
            if said.count > Self.keptPrompts { said.removeFirst() }
            return words
        }

        /// What the painter is told of a prompt, by one half of the encoder and then the other.
        private func encoded(_ ids: [Int32], _ length: Int, _ report: @escaping Report) async throws -> NDArray {
            let spare = length - ids.count
            let numbers = ids + [Int32](repeating: KleinWords.pad, count: spare)
            let sight = [Int32](repeating: 1, count: ids.count) + [Int32](repeating: 0, count: spare)
            let half = try await heard(by: .firstHalf, length, sight, report) { encoder in
                var said = try encoder.array(for: "said")
                said.write(numbers: numbers)
                return said
            }
            return try await heard(by: .secondHalf, length, sight, report) { _ in half }
        }

        /// Runs one half and lets go of it, before the other takes its place.
        private func heard(
            by half: Part, _ length: Int, _ sight: [Int32], _ report: @escaping Report,
            said: (PaintModel) throws -> NDArray
        ) async throws -> NDArray {
            defer { close(half) }
            let encoder = try await function(Source.words.rawValue + "\(length)", of: half, report)
            var mask = try encoder.array(for: "mask")
            mask.write(numbers: sight)
            let asked = ["said": try said(encoder), "mask": mask]
            return try await Self.timed("read the words", report) { try await encoder(asked) }
        }

        /// The flow's noise level at each step, leaning early the way the model was distilled.
        static func levels(steps: Int, tokens: Int) -> [Float] {
            let long = 0.00016927 * Float(tokens) + 0.45666666
            let short = 8.73809524e-05 * Float(tokens) + 1.89833333
            let slope = (long - short) / 190
            let lean = exp(slope * Float(steps) + long - 200 * slope)
            return (0..<steps).map { step in
                let level = 1 - Float(step) / Float(steps)
                return lean / (lean + 1 / level - 1)
            } + [0]
        }

        private func denoise(
            with brush: PaintModel, _ ask: PaintAsk, words: Words, reference: [Float]?,
            _ report: @escaping Report
        ) async throws -> [Float] {
            var noise = PaintNoise(seed: ask.seed)
            let tokens = Self.shape.tokens
            var latents = Self.turned(noise.normals(tokens * Self.channels), tokens: tokens)
            var canvas = try brush.array(for: "canvas")
            if let reference { canvas.write(reference, from: latents.count) }
            var clock = try brush.array(for: "time")
            var flow = [Float](repeating: 0, count: latents.count)
            let levels = Self.levels(steps: ask.steps, tokens: tokens)
            for step in 0..<ask.steps {
                try Task.checkCancellation()
                report(.painting(step: step + 1, of: ask.steps))
                try await Self.timed("step \(step + 1)", report) {
                    canvas.write(latents)
                    clock.write([levels[step]])
                    try await brush(["canvas": canvas, "words": words.values, "time": clock]).read(into: &flow)
                    var stride = levels[step + 1] - levels[step]
                    vDSP_vsma(flow, 1, &stride, latents, 1, &latents, 1, vDSP_Length(latents.count))
                }
            }
            guard vDSP.sum(latents).isFinite else { throw PaintFailure.notFinite }
            return latents
        }

        /// Noise is drawn a channel at a time and painted a token at a time.
        private static func turned(_ planes: [Float], tokens: Int) -> [Float] {
            var turned = [Float](repeating: 0, count: planes.count)
            vDSP_mtrans(planes, 1, &turned, 1, vDSP_Length(tokens), vDSP_Length(channels))
            return turned
        }

        private func develop(
            _ latents: [Float], _ shape: PaintShape, _ report: @escaping Report
        ) async throws -> CGImage {
            try Task.checkCancellation()
            let decoder = try await function("main", of: .decoder, report)
            return try await Self.timed("develop", report) {
                var array = try decoder.array(for: "latents")
                array.write(KleinLatents.unpacked(latents, shape))
                var planes = [Float](repeating: 0, count: shape.width * shape.height * 3)
                try await decoder(["latents": array]).read(into: &planes)
                guard let image = PaintPixels.image(planes, width: shape.width, height: shape.height) else {
                    throw PaintFailure.unexpected("no picture")
                }
                return image
            }
        }

        /// A picture to paint from, as tokens, at half the size of the one being painted.
        private func look(
            at image: CGImage, _ shape: PaintShape, _ report: @escaping Report
        ) async throws -> [Float] {
            let eye = try await function("main", of: .eye, report)
            defer { close(.eye) }
            return try await Self.timed("look", report) {
                guard let planes = PaintPixels.planes(image, width: shape.width, height: shape.height) else {
                    throw PaintFailure.unexpected("no reference")
                }
                var array = try eye.array(for: "planes")
                array.write(planes)
                var seen = [Float](repeating: 0, count: shape.tokens * Self.channels)
                try await eye(["planes": array]).read(into: &seen)
                return KleinLatents.packed(seen, shape)
            }
        }
    }
#endif
