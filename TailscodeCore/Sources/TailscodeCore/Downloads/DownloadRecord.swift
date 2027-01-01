import CodingAgentKit
import Foundation

/// Where a download goes once it is whole.
public enum DownloadLanding: String, Codable, Sendable, CaseIterable {
    /// The app's own Downloads folder, which the Files app shows. The person's, and never pruned.
    case files
    /// The photo library.
    case photos
    /// A copy to hand to another app, which is let go of after a while (``DownloadShelf``).
    case share
}

/// Which bytes are asked for.
public enum DownloadForm: String, Codable, Sendable {
    /// The file as the machine has it.
    case original
    /// The copy Apple's players and Photos read, for a file in a format they do not.
    case playable
}

/// Where a download stands. The raw values are kept in the ledger on the device: added to, never
/// renamed.
public enum DownloadPhase: String, Codable, Sendable {
    /// Asked for; the server has not said how large it is yet.
    case asking
    case running
    case paused
    /// Every byte is here and the file is being put where it goes.
    case finishing
    case done
    case failed

    /// Whether it goes on by itself.
    public var isActive: Bool { self == .asking || self == .running || self == .finishing }
    public var isOver: Bool { self == .done || self == .failed }
}

/// Why a download stopped, as far as the person needs to know. Kept in the ledger by raw value.
public enum DownloadFailure: String, Codable, Sendable, CaseIterable {
    case missing
    case signedOut
    case unreachable
    case noSpace
    case keepsChanging
    case cannotConvert
    case photosRefused
    case notWritten

    /// Whether it may go on by itself once the server can be reached again.
    public var healsItself: Bool { self == .unreachable }
}

/// One file on its way from a machine to this device, as it is kept between launches.
///
/// The file is fetched in pieces (``DownloadPieces``), each a request for a range of it, so what a
/// dropped network, a closed app or a server that restarted can cost is the piece that was under way
/// and never the file.
public struct DownloadRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    /// The server it comes from.
    public var profileID: String
    public var file: FileReference
    public var name: String
    public var landing: DownloadLanding
    public var form: DownloadForm
    public var phase: DownloadPhase
    public var failure: DownloadFailure?
    /// The size of the whole file, once the server has said.
    public var total: Int?
    /// Which bytes the pieces so far belong to, from a server that says (`X-File-Version`).
    public var version: String?
    public var pieceSize: Int
    /// The pieces written into the file, in order.
    public var pieces: [Int]
    /// How many tries in a row brought nothing.
    public var misses: Int
    /// How many times the file changed on the machine while it was being fetched.
    public var restarts: Int
    /// Which cut of the file its pieces are of. A piece of an earlier one, still on its way when that
    /// was thrown away, is told apart by it.
    public var cut: Int
    public var askedAt: Date
    public var endedAt: Date?
    /// What it is called where it landed, which differs from `name` when that was taken.
    public var landedAs: String?
    /// Whether somebody has seen how it ended.
    public var isSeen: Bool

    public init(
        id: String = String(UUID().uuidString.prefix(13)), profileID: String, file: FileReference, name: String,
        landing: DownloadLanding, form: DownloadForm = .original, askedAt: Date = Date()
    ) {
        self.id = id
        self.profileID = profileID
        self.file = file
        self.name = Self.safeName(name)
        self.landing = landing
        self.form = form
        self.askedAt = askedAt
        phase = .asking
        pieceSize = DownloadPieces.smallest
        pieces = []
        misses = 0
        restarts = 0
        cut = 0
        isSeen = false
    }

    /// The folder its pieces are in, a new one for each cut, so what is still being written of an
    /// earlier one can never reach the file.
    public var folder: String { "\(id).\(cut)" }

    /// Takes the file as here already, whole and `size` bytes long: one this device made or kept.
    public mutating func holdWhole(_ size: Int) {
        total = size
        pieceSize = DownloadPieces.size(for: size)
        pieces = Array(0..<DownloadPieces(total: size, size: pieceSize).count)
    }

    public var kind: MediaKind? { MediaKind.of(path: name)?.kind }

    /// How the file is cut, once its size is known.
    public var plan: DownloadPieces? { total.map { DownloadPieces(total: $0, size: pieceSize) } }

    /// The bytes that are written down for good.
    public var held: Int {
        guard let plan else { return 0 }
        return pieces.reduce(0) { $0 + plan.length(of: $1) }
    }

    /// Whether this is a wish for the same bytes in the same place as `other`.
    public func isSameWish(as other: DownloadRecord) -> Bool {
        profileID == other.profileID && file.url == other.file.url && file.path == other.file.path
            && landing == other.landing
    }
}

/// A file cut into ranges of one length, the last of them shorter.
///
/// The system's transfer daemon does best with a few large requests and carries on with everything
/// it was given while the app sleeps, so all of a file is handed over at once, in some sixty pieces
/// and never in thousands.
public struct DownloadPieces: Sendable, Equatable {
    public static let smallest = 4 << 20
    public static let largest = 256 << 20
    static let aimed = 64

    public let total: Int
    public let size: Int

    public init(total: Int, size: Int) {
        self.total = max(0, total)
        self.size = max(1, size)
    }

    /// The length a file of this size is cut to: a sixty-fourth of it in whole megabytes, within bounds.
    public static func size(for total: Int) -> Int {
        let share = ((total / aimed + (1 << 20) - 1) >> 20) << 20
        return min(largest, max(smallest, share))
    }

    public var count: Int { total == 0 ? 0 : (total + size - 1) / size }

    public func range(of index: Int) -> ClosedRange<Int> {
        let lower = index * size
        return lower...(min(total, lower + size) - 1)
    }

    public func length(of index: Int) -> Int {
        guard index >= 0, index < count else { return 0 }
        return range(of: index).count
    }

    /// The pieces not among `held`, in order.
    public func missing(_ held: some Sequence<Int>) -> [Int] {
        let held = Set(held)
        return (0..<count).filter { !held.contains($0) }
    }
}

extension DownloadRecord {
    /// A name a server gave, as one a folder here can hold: no path, no leading dot, not too long.
    public static func safeName(_ name: String) -> String {
        let last = name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        let plain = String(last.map { $0 == ":" || $0.isNewline || $0 == "\0" ? "_" : $0 })
            .trimmingCharacters(in: .whitespaces)
        let shown = plain.hasPrefix(".") ? "_" + plain.dropFirst() : plain
        guard !shown.isEmpty else { return "file" }
        guard shown.utf8.count > 200 else { return shown }
        let ext = String((shown as NSString).pathExtension.prefix(16))
        var stem = (shown as NSString).deletingPathExtension
        while stem.utf8.count > 180 { stem.removeLast() }
        return ext.isEmpty ? stem : stem + "." + ext
    }
}
