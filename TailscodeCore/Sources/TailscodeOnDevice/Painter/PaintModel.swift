#if canImport(CoreAI)
    import Accelerate
    import CoreAI
    import Foundation
    import Synchronization

    enum PaintFailure: Error, Equatable {
        case missing(String)
        case unexpected(String)
        case noRoom(String, left: Int)
        case notFinite
    }

    /// One compiled part of a painter, open for as long as it is held. It has a function for every
    /// shape it works in, all of them reading the same weights.
    @available(iOS 27.0, macOS 27.0, *)
    final class PaintPart: Sendable {
        private static let options = SpecializationOptions(preferredComputeUnitKind: .gpu)

        private let model: AIModel
        private let name: String
        private let weight: Int
        private let isMapped = Mutex(false)
        /// Whether the system met this part now and had to prepare it.
        let isNew: Bool
        /// The weights on their way from the disk, ahead of whoever asks for a function.
        let reading: Task<Void, Never>

        /// Whether the system has prepared this part before, and only maps it from now on.
        static func isPrepared(at url: URL) -> Bool {
            (try? AIModelCache.default.model(for: url, options: options)) != nil
        }

        /// Opens a part, which the system prepares once for its own version and then only maps.
        init(at url: URL) async throws {
            name = url.lastPathComponent
            guard FileManager.default.fileExists(atPath: url.path) else { throw PaintFailure.missing(name) }
            let weights = PaintReadAhead.weights(in: url)
            weight = weights.reduce(0) { $0 + PaintReadAhead.size(of: $1) }
            isNew = !Self.isPrepared(at: url)
            if isNew {
                guard PaintRoom.opens(weight) else { throw PaintFailure.noRoom(name, left: PaintRoom.left) }
                PaintReadAhead.read(weights)
            }
            model = try await AIModel(contentsOf: url, options: Self.options)
            reading = Task.detached(priority: .userInitiated) {
                PaintReadAhead.read(PaintReadAhead.opened(from: url))
            }
        }

        /// The first function asked for brings the weights in, and the others read the same ones.
        func function(_ name: String) throws -> PaintModel {
            guard isMapped.withLock({ $0 }) || PaintRoom.opens(weight) else {
                throw PaintFailure.noRoom(self.name, left: PaintRoom.left)
            }
            guard let function = try model.loadFunction(named: name),
                let output = function.descriptor.outputNames.first
            else { throw PaintFailure.unexpected(self.name + " " + name) }
            isMapped.withLock { $0 = true }
            return PaintModel(function: function, output: output)
        }
    }

    /// One function of a part, run as often as it is asked.
    @available(iOS 27.0, macOS 27.0, *)
    struct PaintModel: Sendable {
        fileprivate let function: InferenceFunction
        fileprivate let output: String

        var inputs: [String] { function.descriptor.inputNames }

        /// Runs it once on nothing, which has the system make its shaders. That takes seconds the first time
        /// and no time from then on.
        func rehearse() async throws {
            _ = try await self(Dictionary(uniqueKeysWithValues: inputs.map { ($0, try array(for: $0)) }))
        }

        /// An empty array laid out the way the chip wants this input.
        func array(for input: String) throws -> NDArray {
            guard case .ndArray(let descriptor) = function.descriptor.inputDescriptor(of: input) else {
                throw PaintFailure.unexpected(input)
            }
            return NDArray(descriptor: descriptor)
        }

        func callAsFunction(_ values: [String: NDArray]) async throws -> NDArray {
            var results = try await function.run(inputs: values)
            guard let array = results.remove(output)?.ndArray else { throw PaintFailure.unexpected(output) }
            return array
        }
    }

    @available(iOS 27.0, macOS 27.0, *)
    extension NDArray {
        /// Writes values in reading order, whatever stride the chip asked for.
        mutating func write(_ values: [Float]) {
            write(values, from: 0)
        }

        /// Writes a run of values that starts `start` elements into the array.
        mutating func write(_ values: [Float], from start: Int) {
            switch scalarType {
            case .float16:
                mutableView(as: Float16.self).withUnsafeMutablePointer { to, shape, strides in
                    let layout = Rows(shape, strides)
                    values.withUnsafeBufferPointer { from in
                        layout.each(from: start, count: from.count) { row, at, count in
                            Self.narrow(from.baseAddress! + at, to + row, count)
                        }
                    }
                }
            case .float32:
                mutableView(as: Float.self).withUnsafeMutablePointer { to, shape, strides in
                    let layout = Rows(shape, strides)
                    values.withUnsafeBufferPointer { from in
                        layout.each(from: start, count: from.count) { row, at, count in
                            (to + row).update(from: from.baseAddress! + at, count: count)
                        }
                    }
                }
            default:
                preconditionFailure("a painter takes half or single precision")
            }
        }

        /// Writes token numbers in reading order.
        mutating func write(numbers values: [Int32]) {
            mutableView(as: Int32.self).withUnsafeMutablePointer { to, shape, strides in
                let layout = Rows(shape, strides)
                values.withUnsafeBufferPointer { from in
                    layout.each(from: 0, count: from.count) { row, at, count in
                        (to + row).update(from: from.baseAddress! + at, count: count)
                    }
                }
            }
        }

        /// Reads the first values in reading order into a buffer that is used again.
        func read(into values: inout [Float]) {
            switch scalarType {
            case .float16:
                view(as: Float16.self).withUnsafePointer { from, shape, strides in
                    let layout = Rows(shape, strides)
                    values.withUnsafeMutableBufferPointer { to in
                        layout.each(from: 0, count: to.count) { row, at, count in
                            Self.widen(from + row, to.baseAddress! + at, count)
                        }
                    }
                }
            case .float32:
                view(as: Float.self).withUnsafePointer { from, shape, strides in
                    let layout = Rows(shape, strides)
                    values.withUnsafeMutableBufferPointer { to in
                        layout.each(from: 0, count: to.count) { row, at, count in
                            (to.baseAddress! + at).update(from: from + row, count: count)
                        }
                    }
                }
            default:
                preconditionFailure("a painter answers in half or single precision")
            }
        }

        private static func narrow(
            _ from: UnsafePointer<Float>, _ to: UnsafeMutablePointer<Float16>, _ count: Int
        ) {
            var source = vImage_Buffer(
                data: UnsafeMutableRawPointer(mutating: from), height: 1, width: vImagePixelCount(count),
                rowBytes: count * 4)
            var target = vImage_Buffer(
                data: to, height: 1, width: vImagePixelCount(count), rowBytes: count * 2)
            vImageConvert_PlanarFtoPlanar16F(&source, &target, vImage_Flags(kvImageDoNotTile))
        }

        private static func widen(
            _ from: UnsafePointer<Float16>, _ to: UnsafeMutablePointer<Float>, _ count: Int
        ) {
            var source = vImage_Buffer(
                data: UnsafeMutableRawPointer(mutating: from), height: 1, width: vImagePixelCount(count),
                rowBytes: count * 2)
            var target = vImage_Buffer(
                data: to, height: 1, width: vImagePixelCount(count), rowBytes: count * 4)
            vImageConvert_Planar16FtoPlanarF(&source, &target, vImage_Flags(kvImageDoNotTile))
        }
    }

    /// The unbroken runs of a strided array, in reading order.
    @available(iOS 27.0, macOS 27.0, *)
    private struct Rows {
        private let shape: [Int]
        private let strides: [Int]
        private let run: Int
        private let outer: Int

        init(_ shape: borrowing Span<Int>, _ strides: borrowing Span<Int>) {
            let sides = (0..<shape.count).map { shape[$0] }
            let steps = (0..<strides.count).map { strides[$0] }
            var run = 1
            var outer = sides.count
            while outer > 0, sides[outer - 1] == 1 || steps[outer - 1] == run {
                run *= sides[outer - 1]
                outer -= 1
            }
            self.shape = sides
            self.strides = steps
            self.run = run
            self.outer = outer
        }

        func each(from start: Int, count: Int, _ body: (_ offset: Int, _ at: Int, _ count: Int) -> Void) {
            var at = 0
            while at < count {
                let place = start + at
                let length = min(run - place % run, count - at)
                var index = place / run
                var offset = place % run
                for axis in stride(from: outer - 1, through: 0, by: -1) {
                    offset += index % shape[axis] * strides[axis]
                    index /= shape[axis]
                }
                body(offset, at, length)
                at += length
            }
        }
    }
#endif
