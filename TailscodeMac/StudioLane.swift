import AppKit
import TailscodeCore
import UniformTypeIdentifiers

/// The two things the Studio makes. The lane switch names both, the shelf and the machine pill stay
/// put while it moves, and the lane decides everything below the toolbar's centre — what the stage
/// holds, what the dock asks, which tiles the shelf draws and what the machine can do.
enum StudioLaneID: Int, CaseIterable, Sendable {
    case image
    case video

    var title: String {
        switch self {
        case .image: return Localized.text("Image")
        case .video: return Localized.text("Video")
        }
    }
}

/// The one fact the toolbar's pill wears: which machine, the most useful thing to say about it, the
/// tone that fact has and whether it can paint at all. A lane reads this off whatever it renders on,
/// so the pill never knows which lane it is serving.
struct StudioMachineFact: Equatable, Sendable {
    let name: String
    let line: String
    let tone: ActivityTone?
    let canPaint: Bool
    let isWorking: Bool
    /// Drawn in the place of the dot by what is not a machine and has no status of one.
    var symbol: String?

    var spoken: String { "\(name), \(line)" }
}

/// What a lane tells the shell changed, so a surface redraws only that: a sketch is one layer's
/// contents, a step is one line and one bar, and a shelf that rebuilt itself for either would spend
/// a render on layout.
enum StudioLaneChange: Equatable, Sendable {
    case everything
    case shelf
    case tile(String)
    case sketch
    case progress
}

/// A picture or a clip on its way out in a drag: the file this Mac holds, as the machine wrote it,
/// and a name to give it where it lands.
struct StudioDragFile: Sendable {
    let name: String
    let url: URL
}

/// The stage as a lane draws it: the shell lays it out and tells it how much of its foot the dock
/// has taken, and the lane draws the picture, the sketch or the clip in what is left.
@MainActor
protocol StudioStaging: AnyObject {
    var bottomReserve: CGFloat { get set }
}

/// The dock as a lane draws it. The shell asks how tall it wants to be for a width and is told when
/// it grows: a words box that takes a third line stands higher over the stage, and the stage keeps
/// the picture and its verbs clear of it.
@MainActor
protocol StudioDocking: AnyObject {
    var onHeightChange: (() -> Void)? { get set }
    func preferredHeight(forWidth width: CGFloat) -> CGFloat
    func focusWords()
    var wordsAreFocused: Bool { get }
    func take(brief words: String)
    /// Puts away a card that stands over the stage, and says whether there was one: Esc closes what is
    /// nearest first.
    func putAwayCard() -> Bool
}

/// A lane, as the shell sees it. Nothing in the shell, the shelf or the toolbar names a lane: each
/// hands over a stage, a dock and a shelf and answers the keys.
@MainActor
protocol StudioLane: AnyObject {
    var id: StudioLaneID { get }
    var stage: NSView & StudioStaging { get }
    var dock: NSView & StudioDocking { get }
    /// What stands over the whole lane while there is no machine to paint with.
    var cover: NSView? { get }
    var shelf: [StudioShelfItem] { get }
    var selectedTile: String? { get }
    var shelfTitle: String { get }
    var shelfNote: String? { get }
    var dismissNote: String? { get }
    var machine: StudioMachineFact { get }
    var queueCount: Int { get }
    var onNotice: ((String, StudioOffer?) -> Void)? { get set }
    func prepare()
    func offers(_ key: StudioKey) -> Bool
    func perform(_ key: StudioKey)
    func title(of key: StudioKey) -> String
    func select(tile id: String)
    func open(tile id: String)
    /// Whether pressing a tile does anything: a render that already has the stage to itself has nothing
    /// more to show.
    func answersPress(onTile id: String) -> Bool
    func face(of id: String) -> StudioTileFace
    func tileThumbnail(_ item: StudioShelfItem) async -> NSImage?
    func tileFileName(_ item: StudioShelfItem) -> String
    func tileFile(_ item: StudioShelfItem) async -> StudioDragFile?
    func tileMenu(for item: StudioShelfItem) -> [[StudioMenuRow]]
    func shelfMenu() -> [[StudioMenuRow]]
    func tileTooltip(_ item: StudioShelfItem) -> String
    /// Starts from the pictures a pasteboard carries: one an iPhone nearby has just taken, for the
    /// services that hand a picture to whatever is in front.
    func take(from pasteboard: NSPasteboard) -> Bool
    func watch(_ owner: AnyObject, _ block: @escaping (StudioLaneChange) -> Void)
    func unwatch(_ owner: AnyObject)
    func presentMachine(from anchor: NSView)
}

extension StudioLane {
    /// A picture or a clip as it travels in a drag, from a tile or from the stage: the machine's own
    /// file, promised rather than fetched, with the tile's name beside it.
    func promise(of item: StudioShelfItem) -> StudioTilePromise {
        let name = tileFileName(item)
        let type = UTType(filenameExtension: (name as NSString).pathExtension) ?? .png
        let provider = StudioTilePromise(fileType: type.identifier, delegate: StudioPromiseSource.shared)
        provider.tileID = item.id
        provider.userInfo = StudioPromiseRequest(item: item, name: name, lane: self)
        return provider
    }
}

extension StudioLane {
    var cover: NSView? { nil }
}
