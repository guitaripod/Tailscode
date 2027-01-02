import Foundation

/// Where finished pictures live on this device: one directory per engine under the platform's own
/// place for them, named by the moment they were made. A picture is written once and read many
/// times — a thumbnail decodes from the same bytes a viewer opens and a save hands over.
public enum ImageGenFiles {
    /// Whether a finished picture here is a copy of the machine's rather than a document somebody
    /// keeps. On a desk it lands in Pictures, where nothing but its owner may remove it; on a phone
    /// it is app data, and the machine still has the original.
    static var areCopies: Bool {
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
            return true
        #else
            return false
        #endif
    }

    nonisolated(unsafe) private static var elsewhere: URL?

    /// Keeps every picture in another folder, said before the first one is written. A build being
    /// tried out must not leave its pretend pictures among somebody's real ones.
    public static func keep(in folder: URL) { elsewhere = folder }

    static var root: URL { elsewhere ?? home }

    private static let home = firstOpen(places)

    /// A picture is a document on a desktop and app data on a phone: iOS has no Pictures folder,
    /// and a render that landed in the caches directory is one the system may delete while its
    /// author is still looking at it. A desktop app whose sandbox keeps it out of Pictures has a
    /// folder of its own instead, because a picture with nowhere to go is a picture lost.
    private static let places: [URL] = {
        func place(_ directory: FileManager.SearchPathDirectory) -> URL {
            (FileManager.default.urls(for: directory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory)
                .appendingPathComponent("Tailscode", isDirectory: true)
        }
        return areCopies
            ? [place(.applicationSupportDirectory)]
            : [place(.picturesDirectory), place(.applicationSupportDirectory)]
    }()

    /// The first of these folders this app may write in, or the last when it may write in none.
    static func firstOpen(_ folders: [URL]) -> URL {
        let files = FileManager.default
        return folders.first { folder in
            (try? files.createDirectory(at: folder, withIntermediateDirectories: true)) != nil
                && files.isWritableFile(atPath: folder.path)
        } ?? folders.last ?? files.temporaryDirectory
    }

    /// A folder to put something in, made when there is something to put in it.
    private static func folder(_ name: String) -> URL {
        let directory = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    public static func directory(for engine: ImageGenEngine) -> URL { folder(engine.rawValue) }

    /// Where pictures the cloud made are kept. The server's copy is deleted once the file is written here,
    /// so nothing clears this folder but whoever made them.
    static var cloud: URL { root.appendingPathComponent("cloud", isDirectory: true) }

    /// Where pictures the device painted itself are kept, which nobody else has a copy of either.
    static var device: URL { root.appendingPathComponent("device", isDirectory: true) }

    private static let handedIn = "references"

    static var references: URL { folder(handedIn) }

    /// Writes a finished picture and answers with where, or nil when there is no room for it. The
    /// mark is the job's own, because two pictures can land in the same second and the second one
    /// must not be written over the first.
    public static func write(
        _ data: Data, engine: ImageGenEngine, mark: String = String(ImageGenJob.mint().prefix(6)),
        at moment: Date = Date()
    ) -> String? {
        let name = "draw-\(Int(moment.timeIntervalSince1970))-\(mark).png"
        let url = directory(for: engine).appendingPathComponent(name)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url.path
    }

    /// A picture handed in from somewhere with no path of its own (a phone's photo library, a
    /// paste) given one, because a reference is addressed by file everywhere else. The name
    /// carries a mark of the bytes, so the same photo picked twice is one file.
    public static func stage(_ data: Data, named name: String) -> String? {
        let given = name as NSString
        let stem = given.deletingPathExtension
        let suffix = given.pathExtension.isEmpty ? "png" : given.pathExtension
        let mark = String(format: "%016llx", data.fingerprint).prefix(10)
        let url = references.appendingPathComponent(
            "\(stem.isEmpty ? "reference" : stem)-\(mark).\(suffix)")
        if FileManager.default.fileExists(atPath: url.path) {
            CacheDiet.touch(url)
            return url.path
        }
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url.path
    }

    /// What a file was called before ``stage(_:named:)`` put the mark of its bytes on the name, for a
    /// person to read.
    public static func called(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        guard let mark = name.range(of: "-[0-9a-f]{10}(?=\\.[^.]+$)", options: .regularExpression),
            mark.lowerBound > name.startIndex
        else { return name }
        return name.replacingCharacters(in: mark, with: "")
    }

    /// Marks a file as just read, where it is one of this app's own. Somebody's own photo keeps the
    /// date it has.
    static func used(_ path: String) {
        guard path.hasPrefix(root.path + "/") else { return }
        CacheDiet.used(URL(fileURLWithPath: path))
    }

    /// A path written down on an earlier day, where the same file is now. A phone moves an app's
    /// whole container on every update, so everything before this app's own folder may be stale.
    public static func current(_ path: String) -> String {
        guard !path.isEmpty, !FileManager.default.fileExists(atPath: path),
            let own = path.range(of: "/Tailscode/", options: .backwards)
        else { return path }
        let moved = root.appendingPathComponent(String(path[own.upperBound...])).path
        return FileManager.default.fileExists(atPath: moved) ? moved : path
    }

    /// Keeps what can be had again inside its bounds: photos handed in to start from, which were
    /// copied out of somewhere that still has them, and on a phone the finished pictures, which the
    /// machine keeps. Anything in `held` is in use and stays whatever its age.
    ///
    /// It looks at what is there and makes no folder: this runs in everybody's app, and somebody who
    /// has never painted must not find an empty folder among their pictures.
    public static func prune(holding held: Set<String> = [], now: Date = Date()) {
        for place in elsewhere.map({ [$0] }) ?? places { prune(in: place, holding: held, now: now) }
    }

    static func prune(in place: URL, holding held: Set<String> = [], now: Date = Date()) {
        let names = Set(held.map { ($0 as NSString).lastPathComponent })
        func keep(_ name: String, cap: Int) {
            CacheDiet.prune(
                place.appendingPathComponent(name, isDirectory: true), keep: 30 * 86_400, cap: cap,
                holding: names, now: now)
        }
        keep(handedIn, cap: 500 << 20)
        guard areCopies else { return }
        for engine in ImageGenEngine.allCases { keep(engine.rawValue, cap: 350 << 20) }
    }
}

/// Keeps every folder the Studio can fill again, and the tellings of long turns, inside their
/// bounds, soon after launch and then every few hours for as long as the app runs: a desktop left
/// open for a month is the ordinary case.
public enum ImageGenUpkeep {
    static let interval: TimeInterval = 6 * 3_600
    private static let queue = DispatchQueue(label: "tailscode.image-upkeep", qos: .utility)
    nonisolated(unsafe) private static var timer: (any DispatchSourceTimer)?

    /// Starts it. Said again, it changes nothing.
    ///
    /// - Parameter also: a folder of the client's own to keep in the same rounds.
    public static func begin(
        after delay: TimeInterval = 45, also: @escaping @Sendable () -> Void = {}
    ) {
        queue.async {
            guard timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(wallDeadline: .now() + delay, repeating: interval, leeway: .seconds(60))
            timer.setEventHandler {
                ImageGenQueue.shared.tidy()
                run()
                also()
            }
            timer.resume()
            self.timer = timer
        }
    }

    /// One round. What a render still out or a brief on file starts from is in use, whatever its age.
    static func run(ledger: ImageGenLedger = .shared, now: Date = Date()) {
        let jobs: [ImageGenJob] = ledger.read(.jobs) ?? []
        let draft: ImageGenDraft? = ledger.read(.draft)
        var held = Set((jobs.flatMap(\.ask.references) + (draft?.references ?? [])).map(\.path))
        if case .file(let path)? = ForgeStore.draft()?.frame { held.insert(path) }
        ImageGenFiles.prune(holding: held, now: now)
        ImageGenLibraryCache.prune(now: now)
        NeuralGistShelf.standard.prune(now: now)
        PictureStoryShelf.standard.prune(now: now)
        JournalShelf.standard.prune(now: now)
        ProjectIconDesk.shared.prune(now: now)
    }
}

/// A copy of the app that is only being looked at: a self-test, a demo, a photograph of a window.
public enum ImageGenTrial {
    /// Keeps the pictures, what is written down about them and the copies of the machine's in
    /// `folder`, said before any of it is read. Such a run must neither pick up what somebody is
    /// waiting for nor leave its pretend pictures among their real ones.
    public static func keep(in folder: URL) {
        ImageGenFiles.keep(in: folder.appendingPathComponent("pictures", isDirectory: true))
        ImageGenLedger.keep(in: folder.appendingPathComponent("studio", isDirectory: true))
        ImageGenLibraryCache.keep(in: folder.appendingPathComponent("library", isDirectory: true))
    }
}
