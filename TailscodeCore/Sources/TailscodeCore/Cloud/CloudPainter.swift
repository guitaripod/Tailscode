import Foundation

/// One picture as it is asked for in the cloud, under the name this device chose for it.
///
/// Asking again under the same name answers the same picture and is counted once, so nothing here has to be
/// remembered but the name.
public struct CloudOrder: Sendable, Equatable {
    public let name: String
    public let words: String
    /// Nil where the picture keeps the shape of what it starts from.
    public let aspect: ImageGenAspect?
    public let size: CloudSize
    public let cutout: Bool
    /// The pictures it starts from, as files on this device, in the order the words address them.
    public let references: [String]

    public init(
        name: String, words: String, aspect: ImageGenAspect?, size: CloudSize, cutout: Bool = false,
        references: [String] = []
    ) {
        self.name = name
        self.words = words
        self.aspect = aspect
        self.size = size
        self.cutout = cutout
        self.references = references
    }
}

/// A finished picture before it is on this device.
public struct CloudPainted: Sendable, Equatable {
    public let url: URL
    public let maker: String
    public let model: String
    public let size: CloudSize
    public let counted: Int

    public init(url: URL, maker: String, model: String, size: CloudSize, counted: Int) {
        self.url = url
        self.maker = maker
        self.model = model
        self.size = size
        self.counted = counted
    }
}

/// What came of asking, or of asking after.
public enum CloudAnswer: Sendable, Equatable {
    case painted(CloudPainted)
    case stillPainting
    /// Another picture of this person's is being painted, on this device or another of theirs.
    case busy
    /// The server knows of no such picture: it never heard of it, or it gave it up and counted nothing.
    case unknown
    case refused(CloudRefusal)
    /// Nothing that can be read as an answer. The request may have arrived all the same.
    case silent
    /// It never left this device.
    case unreached
}

/// Whoever paints in the cloud, as the queue knows them.
public protocol CloudPainter: Sendable {
    func paint(_ order: CloudOrder) async -> CloudAnswer
    /// Asks after a picture that may have been asked for.
    func collect(_ name: String) async -> CloudAnswer
    /// Lets the server delete its copy. Answers whether it has heard.
    func forget(_ name: String) async -> Bool
    /// The file itself. Throws a ``CloudRefusal`` where there is none any more.
    func fetch(_ painted: CloudPainted) async throws -> Data
}

/// A picture on its way out: scaled to what the models read, and without what the camera wrote about it.
public struct CloudAttachment: Sendable, Equatable {
    public let mime: String
    public let data: Data

    public init(mime: String, data: Data) {
        self.mime = mime
        self.data = data
    }
}

/// What the client gives ``CloudClient`` to reach the server with: who is asking, which device, and the
/// pictures, which only a client can open and scale.
public protocol CloudDoor: Sendable {
    /// Everything the server's own paths are put behind.
    var base: URL { get }
    /// Who is asking.
    ///
    /// - Parameter renewed: whether the last ones were turned away.
    func headers(renewed: Bool) async throws -> [String: String]
    /// The token Apple gives for this device, or nil where it gives none.
    func device() async -> String?
    /// The file at a path, made ready to leave.
    func attachment(at path: String) async -> CloudAttachment?
    /// The finished file with a note in it that a model made it.
    func marked(_ data: Data) async -> Data
}
