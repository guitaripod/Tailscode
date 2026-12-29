import Foundation

/// How large a picture made in the cloud comes out. An ask that names one is a cloud picture, and an
/// ask that names none is painted on a computer of one's own.
public enum CloudSize: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case oneK = "1K"
    case twoK = "2K"
    case fourK = "4K"
    /// The best there is, painted by other models than the rest and chosen like one more size: it has none of
    /// its own to choose from.
    case max = "Max"

    public var name: String { rawValue }

    /// What it counts as until a catalog says so.
    public var standardCount: Int {
        switch self {
        case .oneK: return 1
        case .twoK: return 2
        case .fourK: return 4
        case .max: return 5
        }
    }
}

/// What is known of a picture the cloud made, for its details and for keeping its place on the shelf.
public struct CloudMade: Sendable, Equatable, Codable {
    /// The name its tile had while it was painted, so it keeps its place as it lands.
    public let tile: String
    /// Whose model painted it, by the name people know.
    public let maker: String
    public let model: String
    public let size: CloudSize
    /// How many pictures of the balance it counted as: none for the one free picture in Max.
    public let counted: Int

    public init(tile: String, maker: String, model: String, size: CloudSize, counted: Int) {
        self.tile = tile
        self.maker = maker
        self.model = model
        self.size = size
        self.counted = counted
    }
}

extension ImageGenEndpoint {
    /// Where a cloud picture is made, for everything that sorts jobs and pictures by their machine. It is
    /// no address: nothing is ever sent to it.
    public static let cloud = ImageGenEndpoint(address: "cloud://pictures")

    public var isCloud: Bool { self == .cloud }
}

extension ImageGenAspect {
    /// The nearest of the shapes the cloud paints, by its name on the wire, or nil where it names none.
    func cloudShape(among shapes: [String]) -> String? {
        let mine = log(Double(ratio.width) / Double(ratio.height))
        let known = shapes.compactMap { name -> (name: String, off: Double)? in
            let sides = name.split(separator: ":").compactMap { Double($0) }
            guard sides.count == 2, sides[0] > 0, sides[1] > 0 else { return nil }
            return (name, abs(log(sides[0] / sides[1]) - mine))
        }
        return known.min { $0.off < $1.off }?.name
    }
}
