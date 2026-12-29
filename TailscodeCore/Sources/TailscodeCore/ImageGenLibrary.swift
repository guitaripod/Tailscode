import Foundation

/// One picture the machine is keeping. ComfyUI writes every render into one output directory and
/// lists that directory newest first, so this is the durable account of what has been made there
/// — by this device, by another, by the machine's own browser tab — and a picture made this
/// session is simply the newest entry in it.
///
/// What is known about a picture arrives in two steps. The listing gives a name and nothing else;
/// the file's own head, read on demand, gives the rest: its size on disk, when it was written,
/// its pixel dimensions, and — for a picture ComfyUI made — the graph that made it, which is
/// where the words, the seed and the model come from.
public struct ImageGenLibraryItem: Sendable, Equatable, Hashable, Codable, Identifiable {
    /// Which of the machine's own folders a file sits in: what it has made, or what it was handed
    /// to work from. A picture a render started from is in the second one, and can be started from
    /// again without its bytes travelling twice.
    public enum Folder: String, Sendable, Equatable, Hashable, Codable {
        case output
        case input
    }

    public let filename: String
    public let subfolder: String
    public let folder: Folder

    public init(filename: String, subfolder: String = "", folder: Folder = .output) {
        self.filename = filename
        self.subfolder = subfolder
        self.folder = folder
    }

    /// A file by its path under the folder, the way the machine's listing and a finished render
    /// both name one.
    public init(path: String, folder: Folder = .output) {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        self.init(
            filename: parts.last ?? path, subfolder: parts.dropLast().joined(separator: "/"),
            folder: folder)
    }

    /// A picture as a graph names it: `name.png [output]`, `name.png [input]`, or a bare name,
    /// which the machine reads out of its input folder. A name out of the temporary folder is a
    /// file that is gone by the time anybody reads the graph, so it answers nothing.
    public init?(graphName name: String) {
        var path = name.trimmingCharacters(in: .whitespaces)
        var folder = Folder.input
        if path.hasSuffix("]"), let bracket = path.range(of: " [", options: .backwards) {
            guard let named = Folder(rawValue: String(path[bracket.upperBound...].dropLast())) else {
                return nil
            }
            folder = named
            path = String(path[..<bracket.lowerBound])
        }
        guard !path.isEmpty else { return nil }
        self.init(path: path, folder: folder)
    }

    private enum CodingKeys: String, CodingKey {
        case filename
        case subfolder
        case folder
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            filename: try values.decode(String.self, forKey: .filename),
            subfolder: try values.decodeIfPresent(String.self, forKey: .subfolder) ?? "",
            folder: try values.decodeIfPresent(Folder.self, forKey: .folder) ?? .output)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(filename, forKey: .filename)
        try values.encode(subfolder, forKey: .subfolder)
        if folder != .output { try values.encode(folder, forKey: .folder) }
    }

    private var path: String { subfolder.isEmpty ? filename : subfolder + "/" + filename }

    public var id: String { folder == .output ? path : path + " [input]" }

    public var kind: ImageGenFileKind? { ImageGenFileKind.of(filename) }

    /// What a reference graph calls a file that is already on the machine: `LoadImage` reads an
    /// annotated name straight out of the output directory and a bare one out of the input one, so
    /// either becomes the next render's reference without a byte travelling.
    public var annotatedName: String { folder == .output ? path + " [output]" : path }
}

/// The picture formats a gallery draws. Everything else in the output directory — the forge's
/// clips, a stray text file — is another surface's business.
public enum ImageGenFileKind: String, Sendable, Equatable, Codable, CaseIterable {
    case png
    case jpeg
    case webp

    public static func of(_ filename: String) -> ImageGenFileKind? {
        switch (filename as NSString).pathExtension.lowercased() {
        case "png": return .png
        case "jpg", "jpeg": return .jpeg
        case "webp": return .webp
        default: return nil
        }
    }

    public var mime: String {
        switch self {
        case .png: return "image/png"
        case .jpeg: return "image/jpeg"
        case .webp: return "image/webp"
        }
    }
}

/// Everything the head of the file says about a kept picture. Cached on the device once read,
/// because a file ComfyUI wrote is never rewritten under the same name.
public struct ImageGenLibraryFacts: Sendable, Equatable, Hashable, Codable {
    public var bytes: Int?
    public var modifiedAt: Date?
    public var width: Int?
    public var height: Int?
    public var recipe: ComfyRecipe?

    public init(
        bytes: Int? = nil, modifiedAt: Date? = nil, width: Int? = nil, height: Int? = nil,
        recipe: ComfyRecipe? = nil
    ) {
        self.bytes = bytes
        self.modifiedAt = modifiedAt
        self.width = width
        self.height = height
        self.recipe = recipe
    }

    /// The nearest of the shapes this app offers, so a kept picture can be asked for again at the
    /// size it was — or, when its size is nothing this app draws, at the closest one.
    public var aspect: ImageGenAspect? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        let ratio = Double(width) / Double(height)
        return ImageGenAspect.allCases.min {
            abs(log(Double($0.ratio.width) / Double($0.ratio.height)) - log(ratio))
                < abs(log(Double($1.ratio.width) / Double($1.ratio.height)) - log(ratio))
        }
    }

    public var dimensions: String? {
        guard let width, let height else { return nil }
        return "\(width)×\(height)"
    }
}

/// What the graph in a picture's own metadata says made it. ComfyUI stamps the API-format graph
/// into every PNG it writes, whoever queued it, so the words behind a picture made from the
/// machine's own browser read back here just as well as this app's own.
///
/// It is read by following wires rather than by node id, because ids are whoever-drew-the-graph's:
/// the sampler's positive input is walked back through every conditioning wrapper until a node
/// that holds a string of words, which is the prompt however many nodes stand between them.
///
/// Every field that a reading always settles is required when one is decoded, so a reading cached
/// by an older build that knew less does not decode and the file is simply read again.
public struct ComfyRecipe: Sendable, Equatable, Hashable, Codable {
    /// The words as a person wrote them: the sentences the studio wraps them in to ask for
    /// transparency are taken off again and answered by ``cutout``.
    public var prompt: String?
    public var negative: String?
    public var seed: UInt64?
    public var steps: Int?
    /// The diffusion model's file name, which is the truest thing to say about a picture this app
    /// cannot name an engine for.
    public var model: String?
    public var engine: ImageGenEngine?
    public var mode: ImageGenMode
    /// Every picture the render started from, in the order its words address them.
    public var references: [String]
    /// Whether it was painted on transparency.
    public var cutout: Bool
    public var width: Int?
    public var height: Int?

    /// What the render started from first, which is the one the words call `<image1>`.
    public var reference: String? { references.first }

    public init(
        prompt: String? = nil, negative: String? = nil, seed: UInt64? = nil, steps: Int? = nil,
        model: String? = nil, engine: ImageGenEngine? = nil, mode: ImageGenMode = .generate,
        references: [String] = [], cutout: Bool = false, width: Int? = nil, height: Int? = nil
    ) {
        self.prompt = prompt
        self.negative = negative
        self.seed = seed
        self.steps = steps
        self.model = model
        self.engine = engine
        self.mode = mode
        self.references = references
        self.cutout = cutout
        self.width = width
        self.height = height
    }

    private static let samplers: Set<String> = [
        "KSampler", "KSamplerAdvanced", "SamplerCustomAdvanced", "SamplerCustom",
    ]

    private static let modelLoaders: [(node: String, field: String)] = [
        ("UNETLoader", "unet_name"), ("CheckpointLoaderSimple", "ckpt_name"),
        ("UnetLoaderGGUF", "unet_name"),
    ]

    private static let emptyLatents: Set<String> = [
        "EmptySD3LatentImage", "EmptyLatentImage", "EmptyFlux2LatentImage",
        "EmptyHunyuanLatentVideo",
    ]

    /// The engine a model file answers for. Named by what the file is rather than by what this app
    /// would have chosen, so a picture Klein painted from somebody's own graph still reads Klein.
    public static func engine(forModel file: String) -> ImageGenEngine? {
        let lower = file.lowercased()
        if lower.contains("turbo") && lower.contains("qwen") { return .turbo }
        if lower.contains("qwen_image") || lower.contains("qwen-image") { return .quality }
        if lower.contains("klein") { return .fast }
        return nil
    }

    public static func read(graph: [String: Any]) -> ComfyRecipe? {
        var nodes: [String: (type: String, inputs: [String: Any])] = [:]
        for (id, value) in graph {
            guard let node = value as? [String: Any], let type = node["class_type"] as? String
            else { continue }
            nodes[id] = (type, node["inputs"] as? [String: Any] ?? [:])
        }
        guard !nodes.isEmpty else { return nil }
        var recipe = ComfyRecipe()
        for (_, node) in nodes {
            for loader in modelLoaders where node.type == loader.node {
                recipe.model = node.inputs[loader.field] as? String
            }
            if emptyLatents.contains(node.type) {
                recipe.width = whole(node.inputs["width"])
                recipe.height = whole(node.inputs["height"])
            }
        }
        recipe.engine = recipe.model.flatMap(engine(forModel:))
        recipe.references = references(in: nodes)
        if !recipe.references.isEmpty { recipe.mode = .edit }
        let sampler = nodes.sorted { $0.key < $1.key }.first { samplers.contains($0.value.type) }
        guard let sampler else { return recipe }
        recipe.seed = seed(of: sampler.value, in: nodes)
        recipe.steps = steps(of: sampler.value, in: nodes)
        let (positive, negative) = conditioning(of: sampler.value, in: nodes)
        if let said = positive.flatMap({ words(from: $0, in: nodes) }) {
            let own = ImageGenRecipe.unwrap(said)
            recipe.prompt = own.words
            recipe.cutout = own.cutout
        }
        recipe.negative = negative.flatMap { words(from: $0, in: nodes) }
        return recipe
    }

    /// The pictures a graph loads, in the order an encoder addresses them. An encoder that takes a
    /// numbered row of pictures says the order itself; a graph with no such encoder is read in the
    /// order its loaders were numbered.
    private static func references(
        in nodes: [String: (type: String, inputs: [String: Any])]
    ) -> [String] {
        func name(of id: String) -> String? {
            guard let node = nodes[id], node.type == "LoadImage" else { return nil }
            return node.inputs["image"] as? String
        }
        for (_, node) in nodes.sorted(by: { $0.key < $1.key }) {
            let row = node.inputs.compactMap { key, value -> (order: Int, id: String)? in
                guard key.hasPrefix("images.image"), let id = link(value),
                    let order = Int(key.dropFirst("images.image".count).drop { $0 == "_" })
                else { return nil }
                return (order, id)
            }
            let names = row.sorted { $0.order < $1.order }.compactMap { name(of: $0.id) }
            if !names.isEmpty { return names }
        }
        return nodes.keys.sorted { (Int($0) ?? .max, $0) < (Int($1) ?? .max, $1) }
            .compactMap(name(of:))
    }

    private static func whole(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }

    private static func link(_ value: Any?) -> String? {
        wire(value)?.id
    }

    /// A wire as the graph draws it: the node it leaves and which of that node's outputs it
    /// leaves by. The slot matters where one node hands back both prompts.
    private static func wire(_ value: Any?) -> (id: String, slot: Int)? {
        guard let pair = value as? [Any], pair.count == 2 else { return nil }
        let slot = (pair[1] as? NSNumber)?.intValue ?? 0
        if let id = pair[0] as? String { return (id, slot) }
        if let number = pair[0] as? NSNumber { return (number.stringValue, slot) }
        return nil
    }

    private static func seed(
        of sampler: (type: String, inputs: [String: Any]),
        in nodes: [String: (type: String, inputs: [String: Any])]
    ) -> UInt64? {
        if let number = sampler.inputs["seed"] as? NSNumber ?? sampler.inputs["noise_seed"] as? NSNumber {
            return number.uint64Value
        }
        guard let noise = link(sampler.inputs["noise"]), let node = nodes[noise],
            let number = node.inputs["noise_seed"] as? NSNumber
        else { return nil }
        return number.uint64Value
    }

    private static func steps(
        of sampler: (type: String, inputs: [String: Any]),
        in nodes: [String: (type: String, inputs: [String: Any])]
    ) -> Int? {
        if let steps = whole(sampler.inputs["steps"]) { return steps }
        guard let sigmas = link(sampler.inputs["sigmas"]), let node = nodes[sigmas] else {
            return nil
        }
        if node.type == "ManualSigmas", let list = node.inputs["sigmas"] as? String {
            return max(0, list.split(separator: ",").count - 1)
        }
        return whole(node.inputs["steps"])
    }

    /// The nodes the sampler's positive and negative wires lead to. A guider stands between a
    /// custom sampler and its conditioning, so one hop through it is taken before the walk.
    private static func conditioning(
        of sampler: (type: String, inputs: [String: Any]),
        in nodes: [String: (type: String, inputs: [String: Any])]
    ) -> ((id: String, slot: Int)?, (id: String, slot: Int)?) {
        if let positive = wire(sampler.inputs["positive"]) {
            return (positive, wire(sampler.inputs["negative"]))
        }
        guard let guider = link(sampler.inputs["guider"]), let node = nodes[guider] else {
            return (nil, nil)
        }
        if let positive = wire(node.inputs["positive"]) {
            return (positive, wire(node.inputs["negative"]))
        }
        return (wire(node.inputs["conditioning"]), nil)
    }

    /// Walks a conditioning wire back to the words on it: through every node that merely wraps
    /// conditioning until one holds a `text` or `prompt` string. A node that hands back both
    /// prompts is read by the slot the wire left, so the negative is not the positive again, and a
    /// zeroed conditioning is the empty words it stands in for.
    /// Bounded, because a graph is a thing somebody drew and a cycle in it must not hang a gallery.
    private static func words(
        from start: (id: String, slot: Int),
        in nodes: [String: (type: String, inputs: [String: Any])]
    ) -> String? {
        var current = start.id
        var slot = start.slot
        for _ in 0..<16 {
            guard let node = nodes[current] else { return nil }
            if slot == 1, let text = node.inputs["negative_prompt"] as? String { return text }
            if let text = node.inputs["text"] as? String { return text }
            if let text = node.inputs["prompt"] as? String { return text }
            if node.type == "ConditioningZeroOut" { return "" }
            let inputs = slot == 1
                ? ["negative", "conditioning", "positive", "clip_l", "t5xxl"]
                : ["conditioning", "positive", "clip_l", "t5xxl"]
            let next = inputs.lazy.compactMap { wire(node.inputs[$0]) }.first
            guard let next else { return nil }
            current = next.id
            slot = next.slot
        }
        return nil
    }
}

/// The frame of a picture read off its first bytes, for the formats a machine and the cloud write.
public enum PictureHead {
    public static func dimensions(_ data: Data) -> (width: Int, height: Int)? {
        PNGHead.dimensions(data) ?? jpeg(data)
    }

    /// What a file of these bytes is called after the dot.
    public static func suffix(_ data: Data) -> String { isJPEG(data) ? "jpg" : "png" }

    private static func isJPEG(_ data: Data) -> Bool {
        data.count > 3 && [UInt8](data.prefix(3)) == [0xFF, 0xD8, 0xFF]
    }

    /// Walks the segments to the one that begins the picture. Everything before it says its own length.
    private static func jpeg(_ data: Data) -> (width: Int, height: Int)? {
        guard isJPEG(data) else { return nil }
        return data.withUnsafeBytes { bytes in
            var at = 2
            while at + 9 < bytes.count {
                guard bytes[at] == 0xFF else { return nil }
                let marker = bytes[at + 1]
                if marker == 0xFF {
                    at += 1
                    continue
                }
                let isFrame = (0xC0...0xCF).contains(marker) && ![0xC4, 0xC8, 0xCC].contains(marker)
                if isFrame {
                    let height = Int(bytes[at + 5]) << 8 | Int(bytes[at + 6])
                    let width = Int(bytes[at + 7]) << 8 | Int(bytes[at + 8])
                    return width > 0 && height > 0 ? (width, height) : nil
                }
                at += 2 + (Int(bytes[at + 2]) << 8 | Int(bytes[at + 3]))
            }
            return nil
        }
    }
}

/// The head of a PNG, read without decoding it: the signature, the dimensions in IHDR, and the
/// text chunks that come before the picture data — which is where ComfyUI puts the graph. A range
/// of the first sixty-four kilobytes is enough for every file the machine writes, so what would be
/// a megabyte per tile to learn a caption is a few packets.
public enum PNGHead {
    public static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    /// How much of the file is asked for. The graph rides between the header and the first picture
    /// chunk, and the largest graph the machine has ever stamped fits many times over.
    public static let probeBytes = 65_536

    public static func isPNG(_ data: Data) -> Bool {
        data.count >= 8 && [UInt8](data.prefix(8)) == signature
    }

    public static func dimensions(_ data: Data) -> (width: Int, height: Int)? {
        guard isPNG(data), data.count >= 24 else { return nil }
        let bytes = [UInt8](data[data.startIndex + 8..<data.startIndex + 24])
        guard bytes[4] == 0x49, bytes[5] == 0x48, bytes[6] == 0x44, bytes[7] == 0x52 else {
            return nil
        }
        let width = Int(bytes[8]) << 24 | Int(bytes[9]) << 16 | Int(bytes[10]) << 8 | Int(bytes[11])
        let height = Int(bytes[12]) << 24 | Int(bytes[13]) << 16 | Int(bytes[14]) << 8 | Int(bytes[15])
        guard width > 0, height > 0 else { return nil }
        return (width, height)
    }

    /// Every uncompressed text chunk before the picture data, keyed by its keyword. Both the
    /// Latin-1 `tEXt` PIL writes for plain words and the UTF-8 `iTXt` it falls back to when a
    /// prompt carries a character Latin-1 cannot hold. Tolerates a truncated tail, because the
    /// data handed in is a range of the file rather than the file.
    public static func texts(_ data: Data) -> [String: String] {
        guard isPNG(data) else { return [:] }
        var found: [String: String] = [:]
        let bytes = [UInt8](data)
        var position = 8
        while position + 8 <= bytes.count {
            let length = Int(bytes[position]) << 24 | Int(bytes[position + 1]) << 16
                | Int(bytes[position + 2]) << 8 | Int(bytes[position + 3])
            let type = String(decoding: bytes[position + 4..<position + 8], as: UTF8.self)
            if type == "IDAT" || type == "IEND" { break }
            let start = position + 8
            let end = start + length
            guard end <= bytes.count else { break }
            let body = Array(bytes[start..<end])
            switch type {
            case "tEXt":
                if let split = body.firstIndex(of: 0) {
                    let keyword = String(decoding: body[..<split], as: UTF8.self)
                    found[keyword] = String(body[(split + 1)...].map { Character(Unicode.Scalar($0)) })
                }
            case "iTXt":
                if let text = internationalText(body) { found[text.keyword] = text.value }
            default:
                break
            }
            position = end + 4
        }
        return found
    }

    private static func internationalText(_ body: [UInt8]) -> (keyword: String, value: String)? {
        guard let keywordEnd = body.firstIndex(of: 0), keywordEnd + 3 <= body.count else {
            return nil
        }
        let keyword = String(decoding: body[..<keywordEnd], as: UTF8.self)
        let compressed = body[keywordEnd + 1] != 0
        guard !compressed else { return nil }
        var cursor = keywordEnd + 3
        guard let languageEnd = body[cursor...].firstIndex(of: 0) else { return nil }
        cursor = languageEnd + 1
        guard let translatedEnd = body[cursor...].firstIndex(of: 0) else { return nil }
        cursor = translatedEnd + 1
        return (keyword, String(decoding: body[cursor...], as: UTF8.self))
    }

    /// The graph ComfyUI stamped, when there is one.
    public static func graph(_ data: Data) -> [String: Any]? {
        guard let text = texts(data)["prompt"], let json = text.data(using: .utf8) else {
            return nil
        }
        return (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
    }

    /// Everything a gallery wants from the head of a file, in one read.
    public static func facts(_ data: Data) -> ImageGenLibraryFacts {
        var facts = ImageGenLibraryFacts()
        if let size = dimensions(data) {
            facts.width = size.width
            facts.height = size.height
        }
        facts.recipe = graph(data).flatMap(ComfyRecipe.read(graph:))
        return facts
    }
}

/// How the listing and the file head are read off the server's answers, kept apart from the
/// client so the shapes can be pinned in a test against real payloads.
public enum ImageGenLibraryReading {
    /// The listing route answers `["name [output]", …]`, newest first. Anything that is not a
    /// picture is left out here rather than drawn as a broken tile.
    public static func items(fromListing object: Any) -> [ImageGenLibraryItem] {
        guard let lines = object as? [String] else { return [] }
        return lines.compactMap { line in
            var name = line
            if let bracket = name.range(of: " [", options: .backwards), name.hasSuffix("]") {
                name = String(name[..<bracket.lowerBound])
            }
            guard ImageGenFileKind.of(name) != nil else { return nil }
            let parts = name.split(separator: "/", omittingEmptySubsequences: true)
            guard let last = parts.last else { return nil }
            let folder = parts.dropLast().joined(separator: "/")
            return ImageGenLibraryItem(filename: String(last), subfolder: folder)
        }
    }

    public static func date(fromHTTP text: String?) -> Date? {
        guard let text else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: text)
    }

    /// The whole file's length off a ranged answer: `bytes 0-65535/1158316` names the file, not
    /// the range.
    public static func total(fromContentRange text: String?, contentLength: String?) -> Int? {
        if let text, let slash = text.lastIndex(of: "/"),
            let total = Int(text[text.index(after: slash)...].trimmingCharacters(in: .whitespaces))
        {
            return total
        }
        return contentLength.flatMap { Int($0) }
    }
}

/// Where a gallery keeps what it has learned, so the second opening costs nothing and a machine
/// that is asleep still has a gallery to show. Under the platform's cache directory, because every
/// byte here is a copy of something the server holds.
public struct ImageGenLibraryCache: Sendable {
    public let root: URL

    public init(endpoint: ImageGenEndpoint) {
        self.init(endpoint: endpoint, in: Self.shelves)
    }

    init(endpoint: ImageGenEndpoint, in shelves: URL) {
        let key = endpoint.displayHost.map { $0.isLetter || $0.isNumber ? $0 : "_" }
        root = shelves.appendingPathComponent(String(key), isDirectory: true)
    }

    nonisolated(unsafe) private static var elsewhere: URL?

    /// Keeps every machine's copies in another folder, said before any is read.
    static func keep(in folder: URL) { elsewhere = folder }

    /// Where every machine's folder is.
    static var shelves: URL {
        if let elsewhere { return elsewhere }
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Tailscode", isDirectory: true)
            .appendingPathComponent("library", isDirectory: true)
    }

    private func directory(_ name: String) -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func flat(_ id: String) -> String {
        id.replacingOccurrences(of: "/", with: "__")
    }

    public func thumbnailURL(_ item: ImageGenLibraryItem, format: ImageGenFileKind) -> URL {
        directory("thumbs").appendingPathComponent(Self.flat(item.id) + "." + format.rawValue)
    }

    public func originalURL(_ item: ImageGenLibraryItem) -> URL {
        directory("originals").appendingPathComponent(Self.flat(item.id))
    }

    private func factsURL(_ item: ImageGenLibraryItem) -> URL {
        directory("facts").appendingPathComponent(Self.flat(item.id) + ".json")
    }

    private var listingURL: URL { directory("").appendingPathComponent("listing.json") }

    /// What a file kept here holds, or nil when it is not here. Reading it counts as using it, so
    /// what is looked at is the last to go when room is needed.
    public func read(_ file: URL) -> Data? {
        guard let data = FileManager.default.contents(atPath: file.path), !data.isEmpty else {
            return nil
        }
        CacheDiet.used(file)
        return data
    }

    /// The path of a file kept here, for somebody who will open it themselves.
    public func path(_ file: URL) -> String? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        CacheDiet.used(file)
        return file.path
    }

    public func facts(_ item: ImageGenLibraryItem) -> ImageGenLibraryFacts? {
        read(factsURL(item)).flatMap { try? JSONDecoder().decode(ImageGenLibraryFacts.self, from: $0) }
    }

    public func store(_ facts: ImageGenLibraryFacts, for item: ImageGenLibraryItem) {
        guard let data = try? JSONEncoder().encode(facts) else { return }
        try? data.write(to: factsURL(item), options: .atomic)
    }

    /// The last listing the machine gave, so a gallery opened while it sleeps shows what was there
    /// rather than nothing — marked as such by whoever draws it.
    public func listing() -> (items: [ImageGenLibraryItem], at: Date)? {
        guard let data = FileManager.default.contents(atPath: listingURL.path),
            let stored = try? JSONDecoder().decode(StoredListing.self, from: data)
        else { return nil }
        return (stored.items, stored.at)
    }

    public func store(listing items: [ImageGenLibraryItem], at: Date = Date()) {
        guard let data = try? JSONEncoder().encode(StoredListing(items: items, at: at)) else {
            return
        }
        try? data.write(to: listingURL, options: .atomic)
    }

    private struct StoredListing: Codable {
        let items: [ImageGenLibraryItem]
        let at: Date
    }

    /// How long a copy nobody looked at is kept, in days.
    private static let days = 60.0

    /// Keeps every machine's copies inside their bounds. Originals are full renders and a phone is
    /// not a disk; the small copies and what the files say are worth keeping far longer for their
    /// size. A machine nobody has opened in all that time leaves nothing behind.
    static func prune(in shelves: URL = shelves, now: Date = Date()) {
        let machines =
            (try? FileManager.default.contentsOfDirectory(
                at: shelves, includingPropertiesForKeys: nil)) ?? []
        let bounds = [
            "originals": ImageGenFiles.areCopies ? 192 << 20 : 512 << 20,
            "thumbs": 64 << 20,
            "facts": 8 << 20,
        ]
        for machine in machines {
            for (name, bytes) in bounds {
                CacheDiet.prune(
                    machine.appendingPathComponent(name, isDirectory: true), keep: days * 86_400,
                    cap: bytes, now: now)
            }
            let listing = machine.appendingPathComponent("listing.json")
            let opened = CacheDiet.touched(listing) ?? now
            if now.timeIntervalSince(opened) > days * 86_400 {
                try? FileManager.default.removeItem(at: machine)
            }
        }
    }
}

/// Why a listing could not be had, each a sentence rather than a status code. A server too old
/// for the route is its own case, because "nothing here" and "cannot say" must never read alike.
public enum ImageGenLibraryFailure: Error, Sendable, Equatable {
    case unreachable
    case unsupported
    case refused(String)

    public func reason(machine: String) -> String {
        switch self {
        case .unreachable:
            return Localized.text("%@ was not answering", machine)
        case .unsupported:
            return Localized.text("%@'s ComfyUI is too old to list what it has made", machine)
        case .refused(let detail):
            return detail
        }
    }
}

/// Every word the gallery says that is not a picture. Held in Core so the phone, the Mac and the
/// GTK studio draw the same shelf.
public enum ImageGenLibraryWords {
    public static var title: String { Localized.text("Library") }

    /// The heading over the grid, naming the machine because that is where the pictures are.
    public static func heading(machine: String) -> String {
        Localized.text("On %@", machine)
    }

    public static func count(_ count: Int) -> String {
        switch count {
        case 0: return Localized.text("No pictures")
        case 1: return Localized.text("1 picture")
        default: return Localized.text("%@ pictures", "\(count)")
        }
    }

    /// The line under the heading: how many, and — when the listing is a remembered one rather
    /// than the machine's answer just now — when it was last true.
    public static func line(count: Int, staleSince: Date?, now: Date = Date()) -> String {
        guard let staleSince else { return Self.count(count) }
        return Localized.text("%@ · as of %@", Self.count(count), ago(staleSince, now: now))
    }

    public static var loading: String { Localized.text("Asking the machine what it has made…") }

    public static var emptyTitle: String { Localized.text("Nothing made here yet") }

    public static var emptyBody: String {
        Localized.text("Every picture rendered on this machine will be kept here.")
    }

    public static var refresh: String { Localized.text("Refresh") }

    /// The way to what was put out of sight on this device, and the way back.
    public static func showHidden(_ count: Int) -> String {
        count == 1
            ? Localized.text("Show 1 hidden picture")
            : Localized.text("Show %@ hidden pictures", "\(count)")
    }

    public static var showShelf: String { Localized.text("Back to the shelf") }

    public static func hiddenHeading(_ count: Int) -> String {
        Localized.text("Hidden · %@", "\(count)")
    }

    /// What hiding one says, where it can be taken back at once.
    public static var hiddenNotice: String { Localized.text("Hidden on this device") }

    /// A picture whose head carried no graph — dropped into the folder by hand, or made by a
    /// program that stamps nothing. It is still a picture; it just has no words.
    public static var noWords: String { Localized.text("No words recorded for this picture") }

    public static var fromLibraryHint: String {
        Localized.text("Kept on the machine — the words, seed and model are read from the file")
    }

    public static func ago(_ date: Date, now: Date = Date()) -> String {
        now.timeIntervalSince(date) < 60 ? Localized.text("just now") : Elapsed.ago(date, asOf: now)
    }

    /// The day a picture was made, said the way a person says it.
    public static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return Localized.text("Today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return Localized.text("Yesterday")
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return FormatterShelf.shared.string(
            from: date, template: sameYear ? "EEE d MMM" : "d MMM yyyy", calendar: calendar, locale: .current)
    }
}
