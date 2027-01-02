import Foundation

/// What a draw slot is pointed at: the machine that renders, plus the shape of the ask.
/// Like `VideoTarget`, a slot's whole state survives a restart, so every part is a small
/// persistable value.
public struct ImageGenEndpoint: Sendable, Equatable, Codable {
    /// ComfyUI's own default, and the same port the video renderer answers on: one store holds
    /// the picture models and the video models, so a bare machine name typed here means the same
    /// door as the one the forge already found.
    public static let defaultPort = ForgeEndpoint.defaultPort

    /// Base address of the ComfyUI API, e.g. `http://127.0.0.1:8189`.
    public let address: String

    public init(address: String) {
        self.address = address.hasSuffix("/") ? String(address.dropLast()) : address
    }

    public init(host: String, port: Int = ImageGenEndpoint.defaultPort) {
        self.init(address: "http://\(host):\(port)")
    }

    /// The same door the videos are rendered through, asked for pictures. One box on the tailnet
    /// holds the card and one ComfyUI holds both sets of models, so pointing at it once is the
    /// whole of pointing at it.
    public init(sharing forge: ForgeEndpoint) {
        self.init(host: forge.host, port: forge.port)
    }

    private var components: URLComponents? { URLComponents(string: address) }

    public var host: String { components?.host ?? address }

    public var port: Int { components?.port ?? Self.defaultPort }

    /// Whether the picture is painted by the device itself (``DeviceImageGen``) and no machine.
    public var isDevice: Bool { components?.scheme == DeviceImageGen.scheme }

    public var displayHost: String { isCloud ? "cloud" : isDevice ? "on-device" : "\(host):\(port)" }

    public var forgeEndpoint: ForgeEndpoint { ForgeEndpoint(host: host, port: port) }

    /// A route on the machine, with its query escaped once here rather than by hand at every call.
    public func url(_ path: String, query: [String: String] = [:]) -> URL? {
        var parts = URLComponents(string: address)
        parts?.path = path.hasPrefix("/") ? path : "/" + path
        if !query.isEmpty {
            parts?.queryItems = query.sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return parts?.url
    }

    /// The same socket the forge follows a render on, for this client's own frames.
    public func socketURL(clientID: String) -> URL? {
        var parts = URLComponents(string: address)
        parts?.scheme = "ws"
        parts?.path = "/ws"
        parts?.queryItems = [URLQueryItem(name: "clientId", value: clientID)]
        return parts?.url
    }

    /// The machine, not the address — a MagicDNS name is a hostname plus a tailnet plus a TLD,
    /// and the first label is what the tailnet calls the box.
    public var shortName: String {
        if isCloud { return CloudWords.name }
        if isDevice { return DeviceImageGen.name }
        if host.hasSuffix(".ts.net") || host.hasSuffix(".tailscale.net"),
            let first = host.split(separator: ".").first
        {
            return String(first)
        }
        return host
    }

    /// What a person plausibly types, read through the parser the agent connection and the video
    /// renderer already share, so a bare name, `host:port`, a URL or a line pasted out of
    /// ComfyUI's own terminal all mean the same thing.
    public enum Reading: Sendable, Equatable {
        case empty
        case endpoint(ImageGenEndpoint)
        case bindAll
        case unsupportedScheme(String)
        case invalid
    }

    public static func read(_ raw: String) -> Reading {
        switch HostAddress.read(raw, defaultPort: defaultPort) {
        case .empty: return .empty
        case .bindAll: return .bindAll
        case .invalid: return .invalid
        case .unsupportedScheme(let scheme): return .unsupportedScheme(scheme)
        case .address(let address):
            guard let host = address.url.host, !host.isEmpty else { return .invalid }
            return .endpoint(
                ImageGenEndpoint(host: host, port: address.url.port ?? defaultPort))
        }
    }

    /// The sentence a client shows when a typed address cannot be used. The words are the video
    /// renderer's, because the mistake and the machine are the same ones.
    public static func complaint(_ reading: Reading) -> String? {
        switch reading {
        case .endpoint, .empty: return nil
        case .bindAll: return ForgeEndpoint.complaint(.bindAll)
        case .unsupportedScheme(let scheme):
            return ForgeEndpoint.complaint(.unsupportedScheme(scheme))
        case .invalid: return ForgeEndpoint.complaint(.invalid)
        }
    }
}

/// What a keystroke means in the Studio where the keys are Ctrl's, one table for its two lanes: a
/// chord that makes, saves or stops a picture does the same to a clip. The Apple clients' keys are
/// `StudioKey`, which are these with Command in Ctrl's place wherever Ctrl is free for it.
public enum ImageGenCommand: Sendable, Equatable, CaseIterable {
    case submit
    case submitSeveral
    case stop
    case enhance
    case engine
    case aspect
    case size
    case detail
    case cutout
    case seed
    case reference
    case save
    case copy
    case again
    case several
    case editThis
    case open
    case next
    case previous

    public static func command(for chord: KeyChord) -> ImageGenCommand? {
        let letter: Character? = chord.keyval < 0xFF00 ? Keymap.scalar(chord.keyval) : nil
        if chord.control, !chord.alt, let letter {
            return meaning(of: letter, shift: chord.shift)
        }
        guard chord.keyval == Keymap.enter, !chord.alt else { return nil }
        return chord.control && chord.shift ? .submitSeveral : .submit
    }

    private static func meaning(of letter: Character, shift: Bool) -> ImageGenCommand? {
        switch (letter, shift) {
        case ("e", false): return .enhance
        case ("e", true): return .editThis
        case ("m", false): return .engine
        case ("a", false): return .aspect
        case ("u", false): return .size
        case ("d", false): return .detail
        case ("k", false): return .cutout
        case ("j", false): return .seed
        case ("r", false): return .reference
        case ("g", false), ("r", true): return .again
        case ("g", true): return .several
        case ("s", false): return .save
        case ("c", false): return .copy
        case ("o", false): return ImageGenCommand.open
        case (".", _): return .stop
        case ("]", _): return .next
        case ("[", _): return .previous
        default: return nil
        }
    }

    /// Whether the chord still means this while the words have the keyboard, which is where it is
    /// from the moment the Studio opens. Selecting all and copying are the words' own.
    public var worksWhileTyping: Bool { self != .aspect && self != .copy }

    /// The key a control that does this wears. `command(for:)` answers it, and one or two more for
    /// hands that learnt them elsewhere.
    public var key: SurfaceKey? { SurfaceKey(spelling, worksWhileTyping ? .always : .commanding) }

    private var spelling: String {
        switch self {
        case .submit: return "enter"
        case .submitSeveral: return "ctrl+shift+enter"
        case .stop: return "ctrl+."
        case .enhance: return "ctrl+e"
        case .engine: return "ctrl+m"
        case .aspect: return "ctrl+a"
        case .size: return "ctrl+u"
        case .detail: return "ctrl+d"
        case .cutout: return "ctrl+k"
        case .seed: return "ctrl+j"
        case .reference: return "ctrl+r"
        case .save: return "ctrl+s"
        case .copy: return "ctrl+c"
        case .again: return "ctrl+g"
        case .several: return "ctrl+shift+g"
        case .editThis: return "ctrl+shift+e"
        case .open: return "ctrl+o"
        case .next: return "ctrl+]"
        case .previous: return "ctrl+["
        }
    }
}

extension ImageGenAction {
    /// The studio's command that does this to what is on the stage, for the verbs a key asks for.
    public var command: ImageGenCommand? {
        switch self {
        case .save: return .save
        case .copy: return .copy
        case .open: return ImageGenCommand.open
        case .again: return .again
        case .several: return .several
        case .reference: return .editThis
        case .recall, .hide, .unhide, .share, .discard, .stage: return nil
        }
    }
}

public struct ImageGenNotice {
    /// What a render costs the rest of the grid, said plainly, in the widths clients have room
    /// for — offered with the row that opens a slot and the slot's own empty body, the same way
    /// `VideoNotice.splitCostLine` is.
    public static let splitCostLine = Localized.text(
        "Renders this pane's GPU work on the machine ComfyUI runs on")

    public static let emptyBody = Localized.text(
        "Describe a picture. ComfyUI paints it here.")

    /// Where the work happens, said for a surface that is not a pane in the grid — the modal owes
    /// the same fact without borrowing the split's own sentence about what it costs the tiling.
    public static let costLine = Localized.text(
        "Rendered on the machine ComfyUI runs on")

    public static let offlineBody = Localized.text(
        "ComfyUI is not answering at")
}

/// Where the store's model files live, checked before a request is queued — a server that is up
/// but half-configured gets to say so rather than fail with a queue error nobody can read.
public struct ImageGenHealth: Sendable, Equatable {
    public let reachable: Bool
    public let missingModels: [String]
    public let version: String?
    public let running: Int?

    public init(reachable: Bool, missingModels: [String], version: String?, running: Int? = nil) {
        self.reachable = reachable
        self.missingModels = missingModels
        self.version = version
        self.running = running
    }

    public static func unknown() -> ImageGenHealth {
        ImageGenHealth(reachable: false, missingModels: [], version: nil)
    }

    public var ready: Bool { reachable && missingModels.isEmpty }
}

/// The brief, toolkit-free: the machine it points at, the words, the choices, what the next render
/// starts from, and the pictures made since the app was opened. What is on its way is
/// ``ImageGenDesk``'s business.
public struct ImageGenSlot: Sendable, Equatable {
    public var endpoint: ImageGenEndpoint
    public var engine: ImageGenEngine
    public var aspect: ImageGenAspect
    /// How many pixels the shape is filled with, held apart from the shape itself.
    public var size: ImageGenSize
    /// How long the sampler runs, where the engine reads it at all.
    public var detail: ImageGenDetail
    /// What the render must keep out of the picture. Empty is the ordinary case, and an empty
    /// list is why guidance stays at 1.0 and a render stays fast.
    public var negative: String
    /// Whether the next render rolls a number or reuses the one being held.
    public var seed: ImageGenSeed
    /// Whether the picture comes back on transparency rather than on a background.
    public var cutout: Bool
    /// How large the next picture is made in the cloud, or nil for one made on the machine. It holds only
    /// while the cloud has something to paint with (``paintsInCloud``).
    public var cloud: CloudSize?
    /// What the cloud paints with, as its catalog last said.
    public var cloudModel: CloudCatalog.Model?
    /// Whether the next picture is painted by the device itself. The machine the slot points at stays what it
    /// is, so choosing the device never forgets the computer.
    public var onDevice = false
    /// The pictures the next render works from, in the order the words address them. Empty is a
    /// painting from words; one or more is an edit, and nobody is ever asked which.
    public var references: [ImageGenReference]
    /// The picture on the stage. Nil means the newest, which is what a fresh render becomes —
    /// so a person comparing an older one against new words keeps looking at the one they chose
    /// until they choose another.
    public var selected: String?
    public var promptDraft: String
    /// The session's finished pictures, newest first. A slot keeps its own history: a picture is
    /// a thing you compare against the words that made it, not a thing you overwrite.
    public var pictures: [ImageGenPicture]
    public init(
        endpoint: ImageGenEndpoint, engine: ImageGenEngine = .quality,
        aspect: ImageGenAspect = .square, size: ImageGenSize = .standard,
        detail: ImageGenDetail = .standard
    ) {
        self.endpoint = endpoint
        self.engine = engine
        self.aspect = aspect
        self.size = size
        self.detail = detail
        self.negative = ""
        self.seed = ImageGenSeed()
        self.cutout = false
        self.references = []
        self.promptDraft = ""
        self.pictures = []
    }

    /// The single picture the older surfaces know about: the first of the references, which is
    /// the one the words call `<image1>`.
    public var reference: ImageGenReference? {
        get { references.first }
        set { references = newValue.map { [$0] } ?? [] }
    }

    /// How many pictures one render may work from. The encoder grows a slot per reference and
    /// the model was trained up to sixteen; beyond that the graph would be lying.
    public static let referenceLimit = 16

    /// The same for wherever the next one is painted.
    public var referenceLimit: Int {
        if paintsOnDevice { return DeviceImageGen.referenceLimit }
        guard paintsInCloud, let cloudModel else { return Self.referenceLimit }
        return min(Self.referenceLimit, cloudModel.references)
    }

    /// Whether the next picture is made in the cloud.
    public var paintsInCloud: Bool { cloud != nil && cloudModel != nil }

    /// The shapes on offer.
    public var aspects: [ImageGenAspect] {
        if paintsOnDevice { return [.square] }
        guard paintsInCloud, let aspects = cloudModel?.aspects, !aspects.isEmpty else {
            return ImageGenAspect.allCases
        }
        return aspects
    }

    /// Read rather than chosen: a render that has a picture to work from is an edit, and one
    /// that does not is a generate. Nobody is ever asked which.
    public var mode: ImageGenMode { references.isEmpty ? .generate : .edit }

    /// Whether the aspect chip means anything right now. An edit takes its size from the picture
    /// it starts from — both editors scale the reference and paint at that size — so while one is
    /// held the chip is a setting with no effect, and a chip with no effect is not shown as one. The device
    /// paints one shape.
    public var aspectApplies: Bool { references.isEmpty && !paintsOnDevice }

    /// Whether a decision means anything given what else is chosen, so a surface can offer only
    /// the chips that would change the next picture and never a dead one.
    public func applies(_ field: ImageGenField) -> Bool {
        switch field {
        case .engine: return true
        case .aspect: return aspectApplies
        case .size: return aspectApplies || paintsInCloud
        case .detail: return engine == .quality && source == .machine
        }
    }

    /// Whether painting on transparency is on the table: the Qwen engines share a VAE that keeps
    /// an alpha channel, and the fast engine's does not.
    public var cutoutApplies: Bool {
        if paintsOnDevice { return false }
        guard paintsInCloud, let cloud else { return engine != .fast }
        return cloudModel?.size(cloud)?.takesCutout == true
    }

    /// Whether an avoid list would be read. Guidance rises to make it count, which the fast and
    /// turbo engines' distilled steps cannot afford.
    public var negativeApplies: Bool { engine == .quality && source == .machine }

    /// Whether a number can be held, so that a changed word changes only that. The cloud takes none.
    public var seedApplies: Bool { !paintsInCloud }

    /// What the prompt helper is told beside the brief. `aspectChosen` says whether the shape
    /// was picked by hand this session — a chosen shape is kept, an inherited one is the helper's
    /// to improve on; an edit takes its shape from the picture either way.
    public func rewriteContext(
        aspectChosen: Bool, instruction: String? = nil, previous: String? = nil
    ) -> ImageGenRewriteContext {
        ImageGenRewriteContext(
            engine: paintsOnDevice ? .fast : engine,
            aspect: paintsOnDevice ? .square : aspectChosen && aspectApplies ? aspect : nil,
            referenceCount: references.count, negative: negativeApplies ? negative : "",
            instruction: instruction, previous: previous)
    }

    /// The picture the stage is showing: the one chosen, else the newest there is.
    public var onStage: ImageGenPicture? {
        if let selected, let match = pictures.first(where: { $0.path == selected }) { return match }
        return pictures.first
    }

    public var hint: String {
        switch mode {
        case .generate: return Localized.text("Words to paint from")
        case .edit: return Localized.text("What to change, and what to keep")
        }
    }

    /// Whether the machine, as last seen, can run the engine chosen. Nil when nobody has looked:
    /// a machine nobody has asked is not refused, it is tried.
    public func engineAvailable(given sighting: ImageGenSighting?) -> Bool? {
        guard source == .machine, let sighting, sighting.reachable else { return nil }
        return sighting.available(engine)
    }

    /// What a chip wears for one decision, so a strip of them is filled from the slot rather than
    /// from three separate readings a client keeps in step by hand.
    public func value(of field: ImageGenField) -> String {
        switch field {
        case .engine:
            switch source {
            case .machine: return engine.short
            case .device: return DeviceImageGen.title
            case .cloud: return CloudWords.name
            }
        case .aspect: return aspect.short
        case .size: return paintsInCloud ? cloud?.name ?? size.short : size.short
        case .detail: return detail.short
        }
    }

    /// Walks one decision to its next value. Three short lists, so a press is the whole gesture.
    ///
    /// Walking the engines goes back to the computer and never away from it: a picture only leaves the
    /// network from a row that says so.
    public mutating func advance(_ field: ImageGenField) {
        switch field {
        case .engine:
            setEngine(source == .machine ? Self.next(engine) : engine)
        case .aspect: aspect = Self.next(aspect, among: aspects)
        case .size:
            if paintsInCloud, let cloud, let sizes = cloudModel?.sizes.map(\.size) {
                self.cloud = Self.next(cloud, among: sizes)
            } else {
                size = Self.next(size)
            }
        case .detail: detail = Self.next(detail)
        }
    }

    private static func next<Value: CaseIterable & Equatable>(_ value: Value) -> Value {
        next(value, among: Array(Value.allCases))
    }

    private static func next<Value: Equatable>(_ value: Value, among all: [Value]) -> Value {
        guard let index = all.firstIndex(of: value) else { return all.first ?? value }
        return all[(index + 1) % all.count]
    }

    /// Chooses one of the machine's engines, which is also how the cloud and the device are left.
    public mutating func setEngine(_ engine: ImageGenEngine) {
        self.engine = engine
        cloud = nil
        onDevice = false
    }

    /// Chooses the cloud. A shape or a size it does not have gives way to one it does.
    public mutating func setCloud(_ size: CloudSize, model: CloudCatalog.Model) {
        cloudModel = model
        onDevice = false
        cloud = model.size(size) == nil ? model.sizes.first?.size ?? size : size
        if let nearest = nearestAspect { aspect = nearest }
        if !cutoutApplies { cutout = false }
    }

    private var nearestAspect: ImageGenAspect? {
        guard !aspects.contains(aspect), let shape = aspect.cloudShape(among: aspects.map(\.ratioLabel)) else {
            return nil
        }
        return aspects.first { $0.ratioLabel == shape }
    }
    public mutating func setAspect(_ aspect: ImageGenAspect) { self.aspect = aspect }
    public mutating func setSize(_ size: ImageGenSize) { self.size = size }
    public mutating func setDetail(_ detail: ImageGenDetail) { self.detail = detail }
    public mutating func setNegative(_ words: String) { self.negative = words }
    public mutating func setCutout(_ on: Bool) { self.cutout = on }

    /// Adds one more picture for the render to work from, up to what the encoder can hold, and says
    /// whether it did. The same picture twice is one picture: a slot that already has it moves nothing.
    @discardableResult
    public mutating func attach(_ reference: ImageGenReference) -> Bool {
        guard references.count < referenceLimit, !holds(reference) else { return false }
        references.append(reference)
        return true
    }

    public func holds(_ reference: ImageGenReference) -> Bool {
        references.contains { $0.isSame(as: reference) }
    }

    /// Lets go of one, named by ``ImageGenReference/id`` or by the path it is held at.
    public mutating func release(_ name: String) {
        references.removeAll { $0.id == name || (!$0.path.isEmpty && $0.path == name) }
    }

    public mutating func releaseAllReferences() { references = [] }

    /// Attaches or lets go of the picture the next render works from, which is also how the mode
    /// is set — there is no third thing to keep in step.
    public mutating func hold(_ reference: ImageGenReference?) { self.reference = reference }

    /// Holds the seed the last render used, so the next one changes only what the words changed.
    public mutating func holdSeed() { seed.hold() }

    public mutating func releaseSeed() { seed.release() }

    /// Puts one of the pictures already made on the stage. A path this slot never made is
    /// ignored rather than blanking the stage.
    public mutating func show(_ path: String?) {
        guard let path else {
            selected = nil
            return
        }
        guard pictures.contains(where: { $0.path == path }) else { return }
        selected = path
    }

    /// Lets go of one picture. The stage falls back to the newest rather than going blank.
    public mutating func discard(_ path: String) {
        pictures.removeAll { $0.path == path }
        if selected == path { selected = pictures.first?.path }
    }

    /// Back to blank: nothing chosen, no reference and no words.
    public mutating func clearStage() {
        selected = nil
        references = []
        promptDraft = ""
    }
}
