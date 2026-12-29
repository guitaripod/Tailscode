import Foundation

/// Reads the painting of the steppe and the films of the tiger off the shelf on a thread of its own, and keeps the painting
/// only until whoever asked for it has it.
final class HuntShelf: @unchecked Sendable {
    /// One painting at the size it is wanted.
    struct Wanted: Hashable, Sendable {
        var name: String
        var width: Int
        var height: Int

        /// Whether it is as good as `other` where that is asked for, and takes no more than twice the room.
        func does(for other: Wanted) -> Bool {
            name == other.name && width >= other.width && height >= other.height && width * height <= other.width * other.height * 2
        }
    }

    private enum State {
        case asked, missing
        case read(RaidPictures.Sheet)
    }

    private struct Box {
        var lands: [Wanted: State] = [:]
        var hasAskedFilms = false
        var films: TigerReels?
        var hasNoFilms = false
    }

    private let lock = NSLock()
    private var box = Box()
    private let queue = DispatchQueue(label: "colosseum.hunt", qos: .userInitiated, attributes: .concurrent)
    /// Whether whatever is asked for is read at once by whoever asks, for a picture made with nobody waiting.
    let isPatient: Bool

    init(isPatient: Bool = false) { self.isPatient = isPatient }

    /// The painting if it has been read, which is then the asker's alone, and its being read if it has not.
    func land(_ wanted: Wanted) -> RaidPictures.Sheet? {
        let (known, asks) = lock.withLock { () -> (RaidPictures.Sheet?, Bool) in
            switch box.lands[wanted] {
            case .read(let sheet):
                box.lands[wanted] = nil
                return (sheet, false)
            case .asked, .missing: return (nil, false)
            case nil:
                box.lands[wanted] = .asked
                return (nil, true)
            }
        }
        guard asks else { return known }
        guard isPatient else {
            queue.async { [weak self] in self?.read(wanted) }
            return nil
        }
        read(wanted)
        return land(wanted)
    }

    func isMissing(_ wanted: Wanted) -> Bool { lock.withLock { if case .missing = box.lands[wanted] { true } else { false } } }

    private func read(_ wanted: Wanted) {
        let sheet = RaidPictures.read(wanted.name, width: wanted.width, height: wanted.height, of: CastArt.bytes)
        lock.withLock {
            guard case .asked = box.lands[wanted] else { return }
            box.lands[wanted] = sheet.map { .read($0) } ?? .missing
        }
    }

    /// The films once they are known, and their being looked for before that.
    func films() -> TigerReels? {
        let (known, asks) = lock.withLock { () -> (TigerReels?, Bool) in
            defer { box.hasAskedFilms = true }
            return (box.films, !box.hasAskedFilms)
        }
        guard asks else { return known }
        guard isPatient else {
            queue.async { [weak self] in self?.look() }
            return nil
        }
        look()
        return lock.withLock { box.films }
    }

    /// Whether there are no films to be had at all, and with them no tiger.
    var hasNoFilms: Bool { lock.withLock { box.hasNoFilms } }

    private func look() {
        let films = TigerReels.shared
        lock.withLock {
            box.films = films
            box.hasNoFilms = films == nil
        }
    }

    /// Nobody looks at the hunt any more: lets go of whatever nobody took.
    func clear() { lock.withLock { box.lands = box.lands.filter { if case .missing = $0.value { true } else { false } } } }
}
