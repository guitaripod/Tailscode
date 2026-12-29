import Foundation

/// One tile on the shelf: a picture on its way, one this device made, or one the machine keeps,
/// and where this device holds the bytes when it does.
///
/// A render and the picture it becomes are one tile. The job knows what its file will be called
/// before the machine starts on it, so the tile keeps its name and its place from the press,
/// through the landing, to the machine listing the file itself.
public struct StudioShelfEntry: Sendable, Equatable, Identifiable {
    public enum Source: Sendable, Equatable {
        case job(ImageGenJob)
        case session(ImageGenPicture)
        case machine(ImageGenLibraryItem, madeHere: ImageGenPicture?)
    }

    public let id: String
    public let source: Source
    /// It landed while something else was on the stage and nobody has looked at it.
    public let isUnseen: Bool

    public init(id: String, source: Source, isUnseen: Bool = false) {
        self.id = id
        self.source = source
        self.isUnseen = isUnseen
    }

    /// The render this tile is waiting for, or could not get.
    public var job: ImageGenJob? {
        if case .job(let job) = source { return job }
        return nil
    }

    /// Whether the machine still owes this picture.
    public var isInFlight: Bool { job?.isOut ?? false }

    /// The picture as a stage shows it, once there is one.
    public var exhibit: ImageGenExhibit? {
        switch source {
        case .job: return nil
        case .session(let picture): return .made(picture)
        case .machine(let item, let made): return made.map(ImageGenExhibit.made) ?? .kept(item)
        }
    }

    /// The machine's own file, when it keeps one.
    public var item: ImageGenLibraryItem? {
        switch source {
        case .machine(let item, _): return item
        case .session(let picture): return picture.kept
        case .job: return nil
        }
    }

    /// The local file this device already holds: the original bytes a drag out or a save reads.
    public var localPath: String? {
        switch source {
        case .session(let picture): return picture.path
        case .machine(_, let made): return made?.path
        case .job: return nil
        }
    }
}

public enum StudioShelf {
    /// The tile of the one clip a forge has out, which is never more than one.
    public static let inFlightID = "job"

    /// What is on its way, what this session has made and what the machine keeps, as one list with
    /// the newest first.
    ///
    /// Renders lead, the last asked for first, so the one being painted stands beside the pictures
    /// it is about to join and nothing moves when it does. A session picture the machine has
    /// already listed is the machine's tile wearing the session's own copy; one it has not listed
    /// yet is newer than anything it knows.
    ///
    /// What the cloud made stands among the machine's by when each was asked for, which is in the name of
    /// both, and before those at the end whose names do not say.
    ///
    /// - Parameter cloud: what this device keeps of the cloud's, whenever it was made.
    public static func merge(
        desk: ImageGenDesk, machine: [ImageGenLibraryItem], cloud: [ImageGenPicture] = []
    ) -> [StudioShelfEntry] {
        let hidden = desk.hidden.ids(on: desk.slot.endpoint)
        let showsHidden = desk.showsHidden && !hidden.isEmpty
        var entries: [StudioShelfEntry] = []
        var seen = Set<String>()

        func add(_ id: String, _ source: StudioShelfEntry.Source) {
            guard hidden.contains(id) == showsHidden, seen.insert(id).inserted else { return }
            entries.append(
                StudioShelfEntry(id: id, source: source, isUnseen: desk.unseen.contains(id)))
        }

        if !showsHidden {
            for job in desk.jobs.reversed() { add(job.expectedItem.id, .job(job)) }
        }
        var madeHere: [String: ImageGenPicture] = [:]
        for picture in desk.slot.pictures {
            guard let id = picture.kept?.id, madeHere[id] == nil else { continue }
            madeHere[id] = picture
        }
        let listed = Set(machine.map(\.id))
        for picture in desk.slot.pictures where picture.cloud == nil {
            let id = ImageGenExhibit.made(picture).id
            if !listed.contains(id) { add(id, .session(picture)) }
        }
        var clouds = Self.newestFirst(desk.slot.pictures.filter { $0.cloud != nil } + cloud)[...]
        let moments = machine.map { askedAt($0.filename) }
        let undated = (moments.lastIndex { $0 != nil } ?? -1) + 1
        for (index, item) in machine.enumerated() {
            if index == undated {
                for rest in clouds { add(rest.id, .session(rest.picture)) }
                clouds = []
            }
            if let moment = moments[index] {
                while let next = clouds.first, next.at >= moment {
                    add(next.id, .session(next.picture))
                    clouds.removeFirst()
                }
            }
            add(item.id, .machine(item, madeHere: madeHere[item.id]))
        }
        for rest in clouds { add(rest.id, .session(rest.picture)) }
        return entries
    }

    private struct Placed {
        let id: String
        /// The day and second it was asked for, as names are written with it.
        let at: String
        let picture: ImageGenPicture
    }

    private static func newestFirst(_ pictures: [ImageGenPicture]) -> [Placed] {
        pictures.map { picture in
            let id = ImageGenExhibit.made(picture).id
            return Placed(id: id, at: askedAt(id) ?? "", picture: picture)
        }.sorted { ($0.at, $0.id) > ($1.at, $1.id) }
    }

    /// The moment in a name this app gave a picture. Two of them compare as their moments do.
    private static func askedAt(_ name: String) -> String? {
        let parts = name.split(separator: "/").last?.split(whereSeparator: { "_-".contains($0) }) ?? []
        guard parts.count > 2, parts[0] == "tailscode", parts[1].count == 8, parts[2].count == 6,
            (parts[1] + parts[2]).allSatisfy(\.isNumber)
        else { return nil }
        return String(parts[1] + parts[2])
    }

    /// The tile the stage is showing: the render being watched, or the picture on it.
    public static func selection(in entries: [StudioShelfEntry], desk: ImageGenDesk) -> String? {
        let id = desk.watched?.expectedItem.id ?? desk.exhibit?.id
        return entries.first { $0.id == id }?.id
    }

    /// What a stage turns to when the picture on it is put away: the one after it on the shelf, or
    /// the one before when it was the last.
    public static func neighbour(
        of id: String, in entries: [StudioShelfEntry]
    ) -> ImageGenExhibit? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        return entries[(index + 1)...].lazy.compactMap(\.exhibit).first
            ?? entries[..<index].reversed().lazy.compactMap(\.exhibit).first
    }

    /// The entry one step along. The arrows stop where the shelf does, and start at the newest
    /// picture rather than at one that is not here yet.
    public static func step(
        from current: String?, by delta: Int, in entries: [StudioShelfEntry]
    ) -> String? {
        guard !entries.isEmpty else { return nil }
        guard let current, let index = entries.firstIndex(where: { $0.id == current }) else {
            return delta >= 0 ? (entries.first { $0.job == nil } ?? entries.first)?.id : entries.last?.id
        }
        return entries[min(max(index + delta, 0), entries.count - 1)].id
    }
}

/// Which tiles of a long shelf are worth holding a decoded thumbnail for: the ones in view and a
/// few either side, so a shelf of three hundred pictures keeps a few dozen in memory.
public enum StudioShelfWindow {
    public static func visible(
        offset: Double, viewport: Double, pitch: Double, count: Int, overscan: Int = 6
    ) -> Range<Int> {
        guard count > 0, pitch > 0 else { return 0..<0 }
        let first = Int((max(0, offset) / pitch).rounded(.down)) - overscan
        let last = Int(((max(0, offset) + max(0, viewport)) / pitch).rounded(.up)) + overscan
        let lower = min(max(first, 0), count)
        let upper = min(max(last, lower), count)
        return lower..<upper
    }
}

/// The shelf's own rules, checked headlessly from both desktops' `--selftest`.
public enum StudioShelfCheck {
    public static func run() -> [String] {
        var failures: [String] = []
        func expect(_ condition: Bool, _ label: String) {
            if !condition { failures.append(label) }
        }
        func made(_ path: String, _ remote: String?) -> ImageGenPicture {
            ImageGenPicture(
                path: path, prompt: "a", engine: .quality, mode: .generate, aspect: .square,
                seconds: 41, seed: 1, remoteName: remote)
        }

        let arch = ImageGenEndpoint(host: "arch")
        let listed = ["ComfyUI_00002_.png", "ComfyUI_00001_.png", "ComfyUI_00001_.png"]
            .map { ImageGenLibraryItem(filename: $0) }
        var desk = ImageGenDesk(slot: ImageGenSlot(endpoint: arch))
        desk.slot.pictures = [made("/tmp/b.png", nil), made("/tmp/a.png", "ComfyUI_00001_.png")]
        let job = ImageGenJob(endpoint: arch, ask: ImageGenAsk(prompt: "a cat"), seed: 1)
        desk.sent([job])
        let entries = StudioShelf.merge(desk: desk, machine: listed)
        expect(
            entries.map(\.id) == [
                job.expectedItem.id, "/tmp/b.png", "ComfyUI_00002_.png", "ComfyUI_00001_.png",
            ],
            "a render leads, then what this session made, then the machine's own, and no tile twice")
        expect(
            entries.last?.localPath == "/tmp/a.png",
            "a session picture the machine lists is the machine's tile, keeping the local copy")
        expect(
            StudioShelf.selection(in: entries, desk: desk) == job.expectedItem.id,
            "the render the stage follows wears the ring")
        expect(
            StudioShelf.step(from: "ComfyUI_00001_.png", by: 1, in: entries) == "ComfyUI_00001_.png",
            "the arrows stop at the end of the shelf")
        expect(
            StudioShelf.step(from: nil, by: 1, in: entries) == "/tmp/b.png",
            "and start at the newest picture, never at a render")
        desk.show(.made(desk.slot.pictures[1]))
        expect(
            StudioShelf.selection(in: entries, desk: desk) == "ComfyUI_00001_.png",
            "the stage's picture selects the tile that is the same picture")
        desk.hide(.kept(listed[0]))
        let shown = StudioShelf.merge(desk: desk, machine: listed).map(\.id)
        expect(!shown.contains("ComfyUI_00002_.png"), "a hidden picture leaves the shelf")
        desk.showHidden(true)
        expect(
            StudioShelf.merge(desk: desk, machine: listed).map(\.id) == ["ComfyUI_00002_.png"],
            "and is what the shelf shows when it is asked for what is hidden")

        expect(
            StudioShelfWindow.visible(offset: 0, viewport: 300, pitch: 96, count: 300, overscan: 6)
                == 0..<10,
            "the top of a long shelf holds ten tiles' thumbnails")
        expect(
            StudioShelfWindow.visible(offset: 9_600, viewport: 300, pitch: 96, count: 300, overscan: 6)
                == 94..<110,
            "scrolled down it holds the tiles in view and a few either side")
        expect(
            StudioShelfWindow.visible(offset: 90_000, viewport: 300, pitch: 96, count: 12).isEmpty,
            "and a shelf scrolled past its end holds none")
        return failures
    }
}
