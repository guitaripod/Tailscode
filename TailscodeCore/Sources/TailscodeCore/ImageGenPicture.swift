import Foundation

/// A picture handed to the model to work from. Holding one is the whole of asking for an edit,
/// so this value is the mode: attach and the next render starts from it, remove and it does not.
public struct ImageGenReference: Sendable, Equatable, Codable, Identifiable {
    /// Where this device holds the bytes, or empty when only the machine does.
    public let path: String
    /// Set when the machine already has the picture: the graph then names the file in place and
    /// nothing is uploaded, and the chip draws the gallery's own thumbnail of it.
    public let kept: ImageGenLibraryItem?

    public init(path: String, kept: ImageGenLibraryItem? = nil) {
        self.path = path
        self.kept = kept
    }

    /// A picture named by the graph of something already made: it is on the machine, and this
    /// device may never have held it.
    public init?(graphName name: String) {
        guard let item = ImageGenLibraryItem(graphName: name) else { return nil }
        self.init(path: "", kept: item)
    }

    /// One name for one picture. The machine's is preferred, because a picture this device has a
    /// copy of and the machine's own file are the same picture.
    public var id: String { kept?.id ?? path }

    /// What the file is called. One handed in from this device is on the machine under a name made of
    /// its bytes, so what it is called here is the one that says something.
    public var name: String {
        let here = (path as NSString).lastPathComponent
        guard let kept, here.isEmpty || kept.folder == .output else { return here }
        return kept.filename
    }

    /// The name as a person reads it: the one it came with, without the mark a file handed in is kept
    /// under.
    public var called: String { ImageGenFiles.called(name) }

    /// The file's name where a person gave it one, for a sentence. What a machine painted is named for
    /// the program that wrote it, and a photo that was pasted or handed over came with no name.
    var givenName: String? {
        let lowered = name.lowercased()
        let programs = ["tailscode", "comfyui", "draw-", "paste-", "dropped-", "start-", "staged-",
            "reference-", "image-"]
        return name.isEmpty || programs.contains(where: lowered.hasPrefix) ? nil : called
    }

    /// What the graph's `LoadImage` is given: a name the machine can open. A kept picture is
    /// addressed in its own directory; anything else has to be put there first and is named by
    /// whoever did the putting.
    public var machineName: String? { kept?.annotatedName }

    /// What the chip under the prompt says it is holding, short enough to sit beside the words.
    public var chip: String {
        let short = name
        guard short.count > 28 else { return short }
        return String(short.prefix(25)) + "…"
    }

    /// Whether two references are the same picture, whichever of the two places each names it by.
    public func isSame(as other: ImageGenReference) -> Bool {
        if let kept, let theirs = other.kept { return kept.id == theirs.id }
        return !path.isEmpty && path == other.path
    }

    /// The same picture once the machine has it under this name too.
    func placed(as name: String) -> ImageGenReference {
        guard kept == nil, let item = ImageGenLibraryItem(graphName: name) else { return self }
        return ImageGenReference(path: path, kept: item)
    }

    /// The same picture for a machine that has never seen it: only the bytes here can go there, and
    /// a picture whose bytes are elsewhere cannot.
    public var leavingMachine: ImageGenReference? {
        guard kept != nil else { return self }
        guard !path.isEmpty else { return nil }
        return ImageGenReference(path: path)
    }
}

/// Everything a picture is asked for with, short of the number its noise starts from.
///
/// The brief is one, a picture made here carries the one that made it, and a file on the machine
/// gives up its own. So asking again asks for *that* picture, whatever the chips happen to say by
/// now, and several at once are one ask with several numbers.
public struct ImageGenAsk: Sendable, Equatable, Codable {
    public var prompt: String
    public var negative: String
    public var engine: ImageGenEngine
    public var aspect: ImageGenAspect
    public var size: ImageGenSize
    public var detail: ImageGenDetail
    public var cutout: Bool
    public var references: [ImageGenReference]
    /// How large it is made in the cloud, on a picture asked of the cloud. Nil is a machine's.
    public var cloud: CloudSize?
    /// Set where the cloud makes the picture this starts from again, larger and cleaner (``finishing(_:at:)``).
    public var finishes: Bool?
    /// Set on a picture asked of the device itself (``onThisDevice``).
    public var onDevice: Bool?

    public init(
        prompt: String, negative: String = "", engine: ImageGenEngine = .quality,
        aspect: ImageGenAspect = .square, size: ImageGenSize = .standard,
        detail: ImageGenDetail = .standard, cutout: Bool = false,
        references: [ImageGenReference] = [], cloud: CloudSize? = nil
    ) {
        self.prompt = prompt
        self.negative = negative
        self.engine = engine
        self.aspect = aspect
        self.size = size
        self.detail = detail
        self.cutout = cutout
        self.references = references
        self.cloud = cloud
    }

    /// The same picture asked of the cloud. What it reads no list of is said among the words when it leaves.
    public func inCloud(_ size: CloudSize) -> ImageGenAsk {
        var moved = self
        moved.cloud = size
        moved.onDevice = nil
        return moved
    }

    /// The same picture asked of a machine.
    public var onMachine: ImageGenAsk {
        var moved = self
        moved.cloud = nil
        moved.finishes = nil
        moved.onDevice = nil
        return moved
    }

    /// Read rather than chosen: an ask that has a picture to work from is an edit.
    public var mode: ImageGenMode { references.isEmpty ? .generate : .edit }

    public var hasWords: Bool {
        !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The render itself, once a number has been rolled and every picture it works from has a name
    /// the machine can open.
    public func recipe(seed: UInt64, references names: [String]? = nil) -> ImageGenRecipe {
        ImageGenRecipe(
            prompt: prompt, negative: negative, engine: engine, mode: mode, aspect: aspect,
            size: size, detail: detail, seed: seed,
            references: names ?? references.map { $0.machineName ?? $0.name }, cutout: cutout)
    }

    /// The same ask made of a machine that has none of the pictures the old one kept. A reference
    /// whose bytes were never here is left behind, which the caller can see in the count.
    public func leavingMachine() -> ImageGenAsk {
        var moved = self
        moved.references = references.compactMap(\.leavingMachine)
        return moved
    }

    /// The same ask once every picture it works from is on the machine, named there as well as here.
    /// Asking again then needs no copy on this device, where one is only kept for a while.
    func placed(as names: [String]?) -> ImageGenAsk {
        guard let names, names.count == references.count else { return self }
        var placed = self
        placed.references = zip(references, names).map { $0.placed(as: $1) }
        return placed
    }

    /// Whether these are exactly the pictures this was asked for with, in the order the words
    /// address them.
    public func startedFrom(_ others: [ImageGenReference]) -> Bool {
        references.count == others.count && !references.isEmpty
            && zip(references, others).allSatisfy { $0.isSame(as: $1) }
    }
}

/// One finished picture the slot is holding: where the file is, what made it, and what it
/// cost in seconds — a fact, not a decoration.
public struct ImageGenPicture: Sendable, Equatable, Codable {
    public internal(set) var path: String
    public let prompt: String
    public let engine: ImageGenEngine
    public let mode: ImageGenMode
    public let aspect: ImageGenAspect
    /// The pixel budget it was painted at, so the fact line can say the frame rather than the
    /// shape. Older records carry none and read as the size the model paints natively.
    public var size: ImageGenSize
    public let seconds: Double
    public let seed: UInt64
    /// How long the sampler ran, when this app was the one that asked.
    public var steps: Int?
    public let madeAt: Date
    /// What the machine called the file it wrote, so the picture can be found again in the
    /// machine's own gallery — a render made here is the newest thing in it.
    public var remoteName: String?
    /// The frame as the file has it. An edit takes its shape from the picture it started from, so
    /// the shape that was asked for is not the one that came back.
    public var width: Int?
    public var height: Int?
    /// Everything it was asked for with. Nil only on records older than this field.
    public var ask: ImageGenAsk?
    /// The address of the machine that painted it, which is the only one that keeps its file.
    public var machine: String?
    /// What is known of one the cloud made. Its file is on this device and nowhere else.
    public var cloud: CloudMade?
    /// What its tile on the shelf is called, for one no computer has listed: the name it had as a render, so
    /// that the two are one tile. Nil only on records older than this field.
    public var tile: String?

    public init(
        path: String, prompt: String, engine: ImageGenEngine, mode: ImageGenMode,
        aspect: ImageGenAspect, size: ImageGenSize = .standard, seconds: Double, seed: UInt64,
        steps: Int? = nil, madeAt: Date = Date(), remoteName: String? = nil, width: Int? = nil,
        height: Int? = nil, ask: ImageGenAsk? = nil, machine: String? = nil, cloud: CloudMade? = nil,
        tile: String? = nil
    ) {
        self.path = path
        self.prompt = prompt
        self.engine = engine
        self.mode = mode
        self.aspect = aspect
        self.size = size
        self.seconds = seconds
        self.seed = seed
        self.steps = steps
        self.madeAt = madeAt
        self.remoteName = remoteName
        self.width = width
        self.height = height
        self.ask = ask
        self.machine = machine
        self.cloud = cloud
        self.tile = tile
    }

    public var name: String { (path as NSString).lastPathComponent }

    public var kept: ImageGenLibraryItem? { remoteName.map { ImageGenLibraryItem(path: $0) } }

    /// The picture as any surface can put it on its stage: by the machine's name for it, which the
    /// one that made it knows it by as well.
    public var exhibit: ImageGenExhibit { kept.map(ImageGenExhibit.kept) ?? .made(self) }

    /// The frame in pixels: the file's own where it was read, else what was asked for.
    public var dimensions: String {
        guard let width, let height else { return aspect.label(size) }
        return "\(width)×\(height)"
    }

    /// The ask that made it, for a machine at this address. A picture painted elsewhere is asked
    /// for with the bytes held here, because the names it was made with mean nothing on this one.
    public func ask(on address: String) -> ImageGenAsk {
        let made =
            ask
            ?? ImageGenAsk(prompt: prompt, engine: engine, aspect: aspect, size: size)
        guard let machine, machine != address else { return made }
        return made.leavingMachine()
    }
}

extension ImageGenLibraryFacts {
    /// The ask behind a picture the machine keeps, as nearly as its file tells it. The frame is the
    /// file's own, read as the shape and size this app would call it; steps this app never asks for
    /// are left at the ordinary rung. Nil when the file recorded no words, because there is then
    /// nothing to ask again.
    public func ask(engine fallback: ImageGenEngine = .quality) -> ImageGenAsk? {
        guard let recipe, let words = recipe.prompt else { return nil }
        var size = ImageGenSize.standard
        if let width, let height, width > 0, height > 0 {
            size = ImageGenSize(width: width, height: height)
        }
        let ask = ImageGenAsk(
            prompt: words, negative: recipe.negative ?? "", engine: recipe.engine ?? fallback,
            aspect: aspect ?? .square, size: size,
            detail: recipe.steps.flatMap(ImageGenDetail.init(steps:)) ?? .standard,
            cutout: recipe.cutout,
            references: Array(
                recipe.references.compactMap(ImageGenReference.init(graphName:))
                    .prefix(ImageGenSlot.referenceLimit)))
        return ask.hasWords ? ask : nil
    }
}

/// What a stage is showing: a picture made this session, whose bytes and facts this device already
/// holds, or one the machine keeps, whose bytes are fetched and whose facts are read from the file.
/// The two wear the same caption, the same facts line and the same verbs.
public enum ImageGenExhibit: Sendable, Equatable, Identifiable {
    case made(ImageGenPicture)
    case kept(ImageGenLibraryItem)

    /// The name the machine's own folder knows this picture by where there is one, so a picture
    /// made here and its tile on the shelf are one identity from the moment the render lands.
    public var id: String {
        switch self {
        case .made(let picture): return picture.kept?.id ?? picture.tile ?? picture.cloud?.tile ?? picture.path
        case .kept(let item): return item.id
        }
    }

    /// The machine's own file, when it keeps one.
    public var item: ImageGenLibraryItem? {
        switch self {
        case .made(let picture): return picture.kept
        case .kept(let item): return item
        }
    }

    public var libraryID: String? { item?.id }

    /// What is known of it where the cloud made it.
    public var cloud: CloudMade? {
        if case .made(let picture) = self { return picture.cloud }
        return nil
    }

    public var isKept: Bool {
        if case .kept = self { return true }
        return false
    }

    /// This picture as the thing the next render starts from. The machine opens its own file, and
    /// the path beside it is this device's copy, for the chip and for another machine.
    public func reference(localPath: String? = nil) -> ImageGenReference {
        switch self {
        case .made(let picture):
            return ImageGenReference(path: picture.path, kept: picture.kept)
        case .kept(let item):
            return ImageGenReference(path: localPath ?? "", kept: item)
        }
    }
}
