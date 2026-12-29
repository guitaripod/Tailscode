import Foundation

/// What the cloud can paint, as the server says it: which sizes and what each counts for, which shapes, how
/// many pictures it may start from. A catalog with no model in it takes Cloud away from every copy of the app
/// at once, so nothing about the cloud is said or shown without one.
public struct CloudCatalog: Sendable, Equatable, Codable {
    public struct Size: Sendable, Equatable, Codable {
        public let size: CloudSize
        /// How many pictures of the balance one of this size counts as.
        public let counts: Int
        /// The middle of what they have been taking, for the first one a device waits for.
        public let seconds: TimeInterval?
        /// Whether it can be painted on transparency at this size.
        public let takesCutout: Bool

        public init(size: CloudSize, counts: Int, seconds: TimeInterval? = nil, takesCutout: Bool = false) {
            self.size = size
            self.counts = counts
            self.seconds = seconds
            self.takesCutout = takesCutout
        }
    }

    public struct Model: Sendable, Equatable, Codable {
        public let id: String
        public let sizes: [Size]
        /// The shapes by their names on the wire, `auto` among them.
        public let shapes: [String]
        /// How many pictures one can start from.
        public let references: Int

        public init(id: String, sizes: [Size], shapes: [String], references: Int) {
            self.id = id
            self.sizes = sizes
            self.shapes = shapes
            self.references = references
        }

        public func size(_ size: CloudSize) -> Size? { sizes.first { $0.size == size } }

        /// What one of this size counts as. A size the catalog has stopped naming is told by what it always was.
        public func counts(_ size: CloudSize) -> Int {
            self.size(size)?.counts ?? size.standardCount
        }

        /// The same with Max beside its sizes. The server has it as a model of its own, which takes the same shapes
        /// and as many pictures to start from.
        fileprivate func with(max other: Model) -> Model {
            let best = other.sizes.map {
                Size(size: .max, counts: $0.counts, seconds: $0.seconds, takesCutout: $0.takesCutout)
            }
            return Model(id: id, sizes: sizes + best.prefix(1), shapes: shapes, references: references)
        }

        /// The app's shapes this model paints as they are.
        public var aspects: [ImageGenAspect] {
            ImageGenAspect.allCases.filter { shapes.contains($0.ratioLabel) }
        }
    }

    public let models: [Model]

    public init(models: [Model]) { self.models = models }

    public static let none = CloudCatalog(models: [])

    /// The one pictures are painted with, which is the first the server names.
    public var model: Model? { models.first }

    public var isOffered: Bool { model != nil }
}

extension CloudCatalog {
    /// Reads `GET /v1/images/models?sizes=1`. A control or an option this version has never heard of is passed
    /// over, and so is a model that paints no size it knows.
    static func read(_ data: Data) throws -> CloudCatalog {
        let read = try JSONDecoder().decode(Wire.self, from: data).models.compactMap(\.model)
        let models = read.filter { $0.id != maxID }
        guard let first = models.first, let best = read.first(where: { $0.id == maxID }) else {
            return CloudCatalog(models: models)
        }
        return CloudCatalog(models: [first.with(max: best)] + models.dropFirst())
    }

    /// The model the server paints Max with, by its name on the wire.
    static let maxID = "max"

    private struct Wire: Decodable { let models: [WireModel] }

    private struct WireModel: Decodable {
        let id: String
        let makes: String?
        let price: Int?
        let references: Int?
        let seconds: Double?
        let controls: [Control]?

        var model: Model? {
            guard makes == nil || makes == "picture" else { return nil }
            func options(_ control: String) -> [Option] {
                controls?.first { $0.id == control }?.options ?? []
            }
            let cutsOut = options("background").contains { $0.value.word == "transparent" }
            let each = max(1, price ?? 1)
            var sizes = options("resolution").compactMap { option -> Size? in
                guard let size = CloudSize(rawValue: option.value.word) else { return nil }
                let backgrounds = option.narrows?["background"]?.map(\.word)
                return Size(
                    size: size, counts: each * max(1, option.price ?? 1), seconds: option.seconds ?? seconds,
                    takesCutout: cutsOut && backgrounds?.contains("transparent") != false)
            }
            if sizes.isEmpty { sizes = [Size(size: .oneK, counts: each, seconds: seconds, takesCutout: cutsOut)] }
            return Model(
                id: id, sizes: sizes, shapes: options("shape").map(\.value.word), references: max(0, references ?? 0))
        }
    }

    private struct Control: Decodable {
        let id: String
        let options: [Option]?
    }

    private struct Option: Decodable {
        let value: Value
        let price: Int?
        let seconds: Double?
        let narrows: [String: [Value]]?
    }

    /// What an option stands for: a word, or a number for how many.
    private struct Value: Decodable {
        let word: String

        init(from decoder: Decoder) throws {
            let single = try decoder.singleValueContainer()
            if let word = try? single.decode(String.self) {
                self.word = word
            } else {
                word = "\(try single.decode(Double.self))"
            }
        }
    }
}
