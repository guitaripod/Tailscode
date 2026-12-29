import Foundation

/// What went wrong with one request for a piece.
public enum DownloadTrouble: Sendable, Equatable {
    /// The network or the server, for now.
    case passing
    /// The ticket the request carried is not known any more: the server restarted, or it ran out.
    case ticketGone
    /// The bytes are not those the pieces so far belong to.
    case changed
    case missing
    case signedOut
    case noSpace
    case cannotConvert
}

/// What happens to a download, from the person, the network, the server or the device.
public enum DownloadEvent: Sendable, Equatable {
    /// The server said how large the file is and which bytes it holds.
    case sized(total: Int, version: String?)
    /// It could not be asked.
    case notSized(DownloadTrouble)
    /// A piece is written into the file. `cut` is the ``DownloadRecord/cut`` it was asked for under.
    case pieceWritten(Int, cut: Int)
    case pieceFailed(Int, cut: Int, DownloadTrouble)
    case pause
    /// Go on, from the person: a paused download, or one that failed.
    case resume
    /// The app has started, or come back, with these pieces still under way in the system's hands.
    case cameBack(underWay: Set<Int>)
    /// The server may be reachable again.
    case networkReturned
    /// Its requests are to be made anew, since nothing comes of them while the server answers.
    case stalled
    /// What was held of it is not on the disk any more.
    case piecesLost
    case landed(as: String)
    case landingFailed(DownloadFailure)
}

/// What the client has to do about it.
public enum DownloadEffect: Sendable, Equatable {
    /// Ask the server how large the file is, after a wait.
    case ask(after: TimeInterval)
    /// Hand these pieces to the system's transfer daemon, after a wait.
    case fetch([Int], after: TimeInterval)
    /// Take back every request that is under way.
    case stop
    /// Throw away what is held of the file.
    case discard
    /// Put the whole file where it goes.
    case land
}

/// The rules a download follows, with no clock, no network and no disk in them.
///
/// The client hears what happened, hands it here and does what comes back. A record is written down
/// after each step, so whatever ends the app ends it between two of them, and ``DownloadEvent/cameBack(underWay:)``
/// picks the download up from what the record says and what the system still has under way.
public enum DownloadMachine {
    /// How many tries in a row may bring nothing before a download stops and says so. The system
    /// waits for a network by itself; what is counted here is a server that answers nothing.
    public static let patience = 6
    static let restartsAllowed = 3

    public static func apply(
        _ event: DownloadEvent, to record: inout DownloadRecord, now: Date = Date()
    ) -> [DownloadEffect] {
        switch event {
        case .sized(let total, let version): return sized(&record, total: total, version: version)
        case .notSized(let trouble):
            guard record.phase == .asking else { return [] }
            return trouble == .passing || trouble == .ticketGone
                ? missed(&record, again: { .ask(after: $0) }, now: now)
                : refused(&record, trouble, now: now)
        case .pieceWritten(let index, let cut):
            return cut == record.cut ? written(&record, index) : []
        case .pieceFailed(let index, let cut, let trouble):
            return cut == record.cut ? failed(&record, index, trouble, now: now) : []
        case .pause:
            guard record.phase == .asking || record.phase == .running else { return [] }
            record.phase = .paused
            return [.stop]
        case .resume:
            guard record.phase == .paused || record.phase == .failed else { return [] }
            return goOn(&record)
        case .networkReturned:
            guard record.phase == .failed, record.failure?.healsItself == true else { return [] }
            return goOn(&record)
        case .cameBack(let underWay): return cameBack(&record, underWay: underWay)
        case .stalled:
            guard record.phase == .running else { return [] }
            return [.stop] + ask(&record, after: 0)
        case .piecesLost:
            guard record.phase != .done, !record.pieces.isEmpty || record.phase == .finishing else { return [] }
            startOver(&record)
            guard record.phase.isActive else { return [] }
            return [.stop] + ask(&record, after: 0)
        case .landed(let name):
            guard record.phase == .finishing else { return [] }
            end(&record, .done, now: now)
            record.landedAs = name
            return [.discard]
        case .landingFailed(let failure):
            guard record.phase == .finishing else { return [] }
            fail(&record, failure, now: now)
            return []
        }
    }

    /// A download that stopped goes on from the size it had: the pieces it holds are still good, and
    /// the first answer says so if the file has changed since. One that had everything only has to be
    /// put away.
    private static func goOn(_ record: inout DownloadRecord) -> [DownloadEffect] {
        record.failure = nil
        record.endedAt = nil
        record.misses = 0
        record.restarts = 0
        record.isSeen = false
        guard let plan = record.plan, plan.missing(record.pieces).isEmpty else { return ask(&record, after: 0) }
        record.phase = .finishing
        return [.land]
    }

    private static func ask(_ record: inout DownloadRecord, after wait: TimeInterval) -> [DownloadEffect] {
        record.phase = .asking
        return [.ask(after: wait)]
    }

    private static func sized(_ record: inout DownloadRecord, total: Int, version: String?) -> [DownloadEffect] {
        guard record.phase == .asking else { return [] }
        record.misses = 0
        var effects: [DownloadEffect] = []
        let isSameFile = record.total == total && (record.version == nil || version == nil || record.version == version)
        if !isSameFile {
            if !record.pieces.isEmpty { effects.append(.discard) }
            startOver(&record)
            record.pieceSize = DownloadPieces.size(for: total)
        }
        record.total = total
        record.version = version ?? record.version
        let missing = DownloadPieces(total: total, size: record.pieceSize).missing(record.pieces)
        guard !missing.isEmpty else {
            record.phase = .finishing
            return effects + [.land]
        }
        record.phase = .running
        return effects + [.fetch(missing, after: 0)]
    }

    private static func startOver(_ record: inout DownloadRecord) {
        record.pieces = []
        record.cut += 1
    }

    /// A piece that lands while the download is paused, or while the server is asked again, is as good
    /// as any other; only what follows from it waits.
    private static func written(_ record: inout DownloadRecord, _ index: Int) -> [DownloadEffect] {
        guard !record.phase.isOver, record.phase != .finishing, let plan = record.plan, index < plan.count,
            !record.pieces.contains(index)
        else { return [] }
        record.pieces = (record.pieces + [index]).sorted()
        record.misses = 0
        guard record.phase == .running, plan.missing(record.pieces).isEmpty else { return [] }
        record.phase = .finishing
        return [.land]
    }

    private static func failed(
        _ record: inout DownloadRecord, _ index: Int, _ trouble: DownloadTrouble, now: Date
    ) -> [DownloadEffect] {
        guard record.phase == .running else { return [] }
        switch trouble {
        case .passing:
            return missed(&record, again: { .fetch([index], after: $0) }, now: now)
        case .ticketGone:
            guard record.misses < patience else { return refused(&record, .passing, now: now) }
            record.misses += 1
            return [.stop] + ask(&record, after: 0)
        case .changed:
            guard record.restarts < restartsAllowed else { return refused(&record, trouble, now: now) }
            record.restarts += 1
            startOver(&record)
            record.total = nil
            record.version = nil
            return [.stop, .discard] + ask(&record, after: 1)
        case .missing, .signedOut, .noSpace, .cannotConvert:
            return refused(&record, trouble, now: now)
        }
    }

    private static func missed(
        _ record: inout DownloadRecord, again: (TimeInterval) -> DownloadEffect, now: Date
    ) -> [DownloadEffect] {
        guard record.misses < patience else { return refused(&record, .passing, now: now) }
        record.misses += 1
        return [again(wait(before: record.misses))]
    }

    /// Two seconds, doubling, and never more than half a minute.
    public static func wait(before attempt: Int) -> TimeInterval {
        min(30, pow(2, Double(max(1, attempt))))
    }

    private static func refused(
        _ record: inout DownloadRecord, _ trouble: DownloadTrouble, now: Date
    ) -> [DownloadEffect] {
        let failure: DownloadFailure
        switch trouble {
        case .passing, .ticketGone: failure = .unreachable
        case .changed: failure = .keepsChanging
        case .missing: failure = .missing
        case .signedOut: failure = .signedOut
        case .noSpace: failure = .noSpace
        case .cannotConvert: failure = .cannotConvert
        }
        fail(&record, failure, now: now)
        return [.stop]
    }

    private static func fail(_ record: inout DownloadRecord, _ failure: DownloadFailure, now: Date) {
        end(&record, .failed, now: now)
        record.failure = failure
    }

    private static func end(_ record: inout DownloadRecord, _ phase: DownloadPhase, now: Date) {
        record.phase = phase
        record.failure = nil
        record.endedAt = now
    }

    private static func cameBack(_ record: inout DownloadRecord, underWay: Set<Int>) -> [DownloadEffect] {
        switch record.phase {
        case .asking: return [.stop, .ask(after: 0)]
        case .running:
            guard let plan = record.plan else { return ask(&record, after: 0) }
            let missing = plan.missing(record.pieces).filter { !underWay.contains($0) }
            guard !missing.isEmpty else { return [] }
            guard record.form == .original else { return [.stop] + ask(&record, after: 0) }
            return [.fetch(missing, after: 0)]
        case .finishing: return [.land]
        case .paused, .done, .failed: return underWay.isEmpty ? [] : [.stop]
        }
    }
}
