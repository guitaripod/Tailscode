import AppKit
import ImageIO
import TailscodeCore
import UniformTypeIdentifiers

/// What a drag carried that the Studio can start a picture from. A tile dragged from the shelf names
/// itself, so the reference is the machine's own file and nothing travels; a file is read where it
/// lies; pixels with no file behind them (a picture copied out of a browser, one from the photo
/// library, one an iPhone has just taken) are written to one, because the machine is handed a file
/// wherever the picture came from.
enum StudioDrop {
    case tile(String)
    case file(URL)
    case pixels(Data, named: String)
    case promised(NSFilePromiseReceiver)

    /// The private type a shelf tile adds beside its file promise, so a drag that never leaves the
    /// window is read as the tile it is rather than as a file that has to be written out first.
    static let tileType = NSPasteboard.PasteboardType("com.guitaripod.tailscode.studio.tile")

    static var registered: [NSPasteboard.PasteboardType] {
        [tileType, .fileURL] + pixelTypes + NSFilePromiseReceiver.readableDraggedTypes.map {
            NSPasteboard.PasteboardType($0)
        }
    }

    /// Every picture a pasteboard holds, in the order a hand means them: the tile it is, else the
    /// files, else the files it promises, else the pixels themselves.
    static func readAll(_ pasteboard: NSPasteboard) -> [StudioDrop] {
        if let id = pasteboard.string(forType: tileType) { return [.tile(id)] }
        let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]]
        ) as? [URL]
        if let urls, !urls.isEmpty { return urls.map(StudioDrop.file) }
        let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil)
            as? [NSFilePromiseReceiver]
        if let promises, !promises.isEmpty { return promises.map(StudioDrop.promised) }
        for type in pixelTypes {
            guard let data = pasteboard.data(forType: type) else { continue }
            if type != .tiff { return [.pixels(data, named: "picture")] }
            if let png = png(fromTIFF: data) { return [.pixels(png, named: "picture")] }
        }
        return []
    }

    /// What a service or a nearby iPhone handed over. A scanned page comes as a PDF, which is drawn;
    /// everything else is read as a drop is.
    static func taken(from pasteboard: NSPasteboard) -> [StudioDrop] {
        let read = readAll(pasteboard)
        guard read.isEmpty, let tiff = NSImage(pasteboard: pasteboard)?.tiffRepresentation,
            let png = png(fromTIFF: tiff)
        else { return read }
        return [.pixels(png, named: "picture")]
    }

    /// The pixels a pasteboard may hold, the most faithful first: a browser and a screenshot give a
    /// PNG, an iPhone's camera its own JPEG or HEIC, and nearly everything else a TIFF as well.
    private static let pixelTypes: [NSPasteboard.PasteboardType] = [
        .png, .init(UTType.jpeg.identifier), .init(UTType.heic.identifier), .tiff,
    ]

    /// The first of them, for a lane that starts from one picture.
    static func read(_ pasteboard: NSPasteboard) -> StudioDrop? { readAll(pasteboard).first }

    /// Whether there is something here to start from, told by what the pasteboard says it holds: a
    /// menu and a drag ask while the pointer moves, which is no time to decode a picture.
    static func accepts(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: [tileType] + pixelTypes) != nil
            || pasteboard.canReadObject(
                forClasses: [NSURL.self],
                options: [
                    .urlReadingFileURLsOnly: true,
                    .urlReadingContentsConformToTypes: [UTType.image.identifier],
                ])
            || pasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self])
    }

    /// Whether what was copied is words. A page and a document put a picture of the selection, or the
    /// pictures inside it, beside the text, and a paste into a box of words means the text. A picture
    /// copied by itself out of a browser comes as styled text too, with nothing written in it.
    static func isWords(_ pasteboard: NSPasteboard) -> Bool {
        let nothing = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FFFC}"))
        let written =
            pasteboard.data(forType: .rtfd).flatMap { NSAttributedString(rtfd: $0, documentAttributes: nil) }
            ?? pasteboard.data(forType: .rtf).flatMap { NSAttributedString(rtf: $0, documentAttributes: nil) }
        return written?.string.trimmingCharacters(in: nothing).isEmpty == false
    }

    static func png(fromTIFF data: Data) -> Data? {
        guard let rep = NSBitmapImageRep(data: data) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    /// The largest picture a reference may be, so a drop of a raw photograph cannot stall the
    /// machine's upload — the same ceiling an attachment to a chat has.
    static let ceiling = 24 * 1024 * 1024

    /// What a drop turned out to hold once it was read: a tile of the shelf it came from, or a picture
    /// file this app can go on reading.
    enum Picture {
        case tile(String)
        case path(String)
    }

    /// Reads a drop down to the one picture it carries, or nothing when it carries none a render
    /// could start from. Both lanes start from what this says; what each does with it is its own.
    @MainActor
    static func resolve(_ drop: StudioDrop, then done: @escaping @MainActor (Picture?) -> Void) {
        switch drop {
        case .tile(let id):
            done(.tile(id))
        case .file(let url):
            guard isUsable(url) else { return done(nil) }
            Task { done(await lasting(url).map(Picture.path)) }
        case .pixels(let data, let name):
            guard data.count <= ceiling else { return done(nil) }
            Task { done(await kept(data, named: name).map(Picture.path)) }
        case .promised(let receiver):
            receive(receiver, then: done)
        }
    }

    /// Takes delivery of a promised file. It is written to a folder of its own first and moved among
    /// the references, which are kept inside bounds, so nothing is left behind in the folder.
    @MainActor
    private static func receive(
        _ receiver: NSFilePromiseReceiver, then done: @escaping @MainActor (Picture?) -> Void
    ) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tailscode-drops-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) {
            url, error in
            MainThread.call {
                _ = Task {
                    let path = error == nil && isUsable(url) ? await copy(url) : nil
                    try? FileManager.default.removeItem(at: folder)
                    done(path.map(Picture.path))
                }
            }
        }
    }

    /// A file a person handed over, where the app can still read it tomorrow. A sandboxed app may
    /// read one only until it quits, while the brief that holds it and the queue that sends it both
    /// go on after that, so there it keeps a copy.
    static func lasting(_ url: URL) async -> String? {
        #if TAILSCODE_MAS
            return await copy(url)
        #else
            return url.path
        #endif
    }

    private static func copy(_ url: URL) async -> String? {
        await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
            return ImageGenFiles.stage(data, named: url.lastPathComponent)
        }.value
    }

    /// Gives pixels a file, under a name that ends in what they are.
    private static func kept(_ data: Data, named name: String) async -> String? {
        await Task.detached(priority: .userInitiated) {
            let stem = (name as NSString).deletingPathExtension
            return ImageGenFiles.stage(data, named: stem + "." + ImageBytes.kind(of: data).ext)
        }.value
    }

    /// Puts everything that was dropped where the next render will start from, beside what is held
    /// already and in the order it came, because the words address the pictures by their place. A drop
    /// with nothing in it that could be read says so.
    @MainActor
    static func hold(
        _ drops: [StudioDrop], in studio: ImageStudio, then done: @escaping @MainActor (Bool) -> Void
    ) {
        guard !drops.isEmpty else { return done(false) }
        var read: [Int: Picture] = [:]
        var waiting = drops.count
        for (index, drop) in drops.enumerated() {
            resolve(drop) { picture in
                read[index] = picture
                waiting -= 1
                guard waiting == 0 else { return }
                let held = read.sorted { $0.key < $1.key }.filter { hold($0.value, in: studio) }
                if held.isEmpty { studio.say(ImageGenWords.unreadable) }
                done(!held.isEmpty)
            }
        }
    }

    /// One of the Studio's own pictures is started from where the machine keeps it, and nothing
    /// travels; any other is one more file to send.
    @MainActor
    private static func hold(_ picture: Picture, in studio: ImageStudio) -> Bool {
        switch picture {
        case .tile(let id):
            guard let exhibit = studio.exhibit(named: id) else { return false }
            studio.start(from: exhibit)
        case .path(let path):
            if let exhibit = studio.exhibit(atPath: path) {
                studio.start(from: exhibit)
            } else {
                studio.attach(ImageGenReference(path: path))
            }
        }
        return true
    }

    private static func isUsable(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image)
        else { return false }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return size > 0 && size <= ceiling
    }
}
