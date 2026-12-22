import Foundation

/// A picture handed to the video lane: what the clip opens on, the picture's own shape, and the
/// words that made it.
public struct ForgeOpening: Sendable, Equatable {
    public let frame: ForgeFrame
    public var width: Int?
    public var height: Int?
    public let words: String?

    public init(frame: ForgeFrame, width: Int? = nil, height: Int? = nil, words: String? = nil) {
        self.frame = frame
        self.width = width
        self.height = height
        self.words = words
    }
}

extension ImageGenExhibit {
    /// How a clip made on `forge` opens on this picture. The machine that keeps the picture opens
    /// its own file and nothing travels; any other is sent the bytes held here. Nil means there are
    /// none here yet, and the picture has to be brought before the clip can be asked for.
    public func opening(
        on forge: ForgeEndpoint?, from studio: ImageGenEndpoint, localPath: String?,
        facts: ImageGenLibraryFacts? = nil
    ) -> ForgeOpening? {
        let home: ImageGenEndpoint
        let shape: (width: Int?, height: Int?)
        let words: String?
        switch self {
        case .made(let picture):
            home = picture.machine.map { ImageGenEndpoint(address: $0) } ?? studio
            shape = (picture.width, picture.height)
            words = picture.prompt
        case .kept:
            home = studio
            shape = (facts?.width, facts?.height)
            words = facts?.recipe?.prompt
        }
        let isThere = forge.map { ImageGenEndpoint(sharing: $0).displayHost == home.displayHost } ?? false
        if isThere, let item {
            return ForgeOpening(
                frame: .kept(item.annotatedName), width: shape.width, height: shape.height,
                words: words)
        }
        return localPath.map {
            ForgeOpening(
                frame: .file($0), width: shape.width, height: shape.height, words: words)
        }
    }
}

extension ForgeBoard {
    /// Opens the next clip on a picture. The words that made the picture come along when nothing has
    /// been written yet, because what is in the first frame is half of what a clip has to be told;
    /// words somebody wrote are never replaced.
    public mutating func open(on opening: ForgeOpening) {
        start(from: opening.frame, pictureWidth: opening.width, pictureHeight: opening.height)
        let blank = recipe.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if blank, let words = opening.words, !words.isEmpty { describe(words) }
    }
}
