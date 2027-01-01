import CodingAgentKit
import Foundation

/// Where a download stands right now: what is kept of it, and what only the running transfer knows.
public struct DownloadReading: Sendable, Equatable, Identifiable {
    public var record: DownloadRecord
    /// The bytes here, those of pieces still under way with them.
    public var received: Int
    /// Bytes a second, once that can be told.
    public var rate: Double?
    /// Nothing has come for a while, though it is meant to run.
    public var isQuiet: Bool

    public init(_ record: DownloadRecord, received: Int? = nil, rate: Double? = nil, isQuiet: Bool = false) {
        self.record = record
        let known = max(record.held, received ?? 0)
        self.received = min(record.total ?? known, record.phase == .running ? known : record.held)
        self.rate = record.phase == .running && !isQuiet ? rate : nil
        self.isQuiet = isQuiet && record.phase == .running
    }

    public var id: String { record.id }

    /// From 0 to 1, or nil while the size is not known.
    public var fraction: Double? {
        if record.phase == .done || record.phase == .finishing { return 1 }
        guard let total = record.total, total > 0 else { return nil }
        return min(1, max(0, Double(received) / Double(total)))
    }

    public var left: TimeInterval? {
        guard let rate, rate > 0, let total = record.total else { return nil }
        return Double(max(0, total - received)) / rate
    }
}

/// How a download is spoken of, on every surface that shows one.
public enum DownloadWords {
    public static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    public static func speed(_ rate: Double) -> String { Localized.text("%@/s", size(Int(rate))) }

    /// Cut and never rounded up, so nothing says a hundred before it is there.
    public static func percent(_ fraction: Double) -> String {
        Localized.text("%d%%", Int((min(1, max(0, fraction)) * 100).rounded(.down)))
    }

    public static func left(_ interval: TimeInterval) -> String {
        interval < 60 ? Localized.text("less than a minute left") : Localized.text("about %@ left", Elapsed.left(interval))
    }

    public static func amount(received: Int, total: Int?) -> String {
        guard let total else { return size(received) }
        return Localized.text("%1$@ of %2$@", size(received), size(total))
    }

    /// The one line under a download's name.
    public static func line(_ reading: DownloadReading) -> String {
        let record = reading.record
        switch record.phase {
        case .asking where record.misses > 0:
            return joined([Localized.text("Waiting for the network"), record.total.map(size)])
        case .asking: return joined([Localized.text("Getting ready"), record.total.map(size)])
        case .running where reading.isQuiet:
            return joined([Localized.text("Waiting for the network"), amount(received: reading.received, total: record.total)])
        case .running:
            return joined([
                amount(received: reading.received, total: record.total), reading.rate.map(speed), reading.left.map(left),
            ])
        case .paused:
            return joined([Localized.text("Paused"), amount(received: reading.received, total: record.total)])
        case .finishing: return finishing(record.landing)
        case .done: return joined([landed(record.landing), record.total.map(size)])
        case .failed: return failure(record.failure ?? .unreachable)
        }
    }

    /// The same over two lines where a list has the width of a phone: how far, then how fast. The second
    /// line is there before the speed is known, so a row does not grow as it begins to run.
    public static func lines(_ reading: DownloadReading) -> String {
        guard reading.record.phase == .running else { return line(reading) }
        guard !reading.isQuiet else {
            return Localized.text("Waiting for the network") + "\n"
                + amount(received: reading.received, total: reading.record.total)
        }
        let far = joined([
            amount(received: reading.received, total: reading.record.total), reading.fraction.map(percent),
        ])
        let fast = joined([reading.rate.map(speed), reading.left.map(left)])
        return far + "\n" + (fast.isEmpty ? " " : fast)
    }

    /// The same for a screen reader, which hears how far it is before how fast.
    public static func spoken(_ reading: DownloadReading) -> String {
        guard reading.record.phase == .running, let fraction = reading.fraction else { return line(reading) }
        return percent(fraction) + ", " + line(reading)
    }

    public static func finishing(_ landing: DownloadLanding) -> String {
        landing == .photos ? Localized.text("Saving to Photos…") : Localized.text("Finishing up")
    }

    public static func landed(_ landing: DownloadLanding) -> String {
        switch landing {
        case .files: return Localized.text("Saved to Files")
        case .photos: return Localized.text("Saved to Photos")
        case .share: return Localized.text("Ready to share")
        }
    }

    public static func failure(_ failure: DownloadFailure) -> String {
        switch failure {
        case .missing: return Localized.text("The file is not on the machine any more.")
        case .signedOut: return Localized.text("The server did not accept the password.")
        case .unreachable: return Localized.text("The server stopped answering. What is here is kept.")
        case .noSpace: return Localized.text("There is not enough room on this device.")
        case .keepsChanging: return Localized.text("The file keeps changing on the machine.")
        case .cannotConvert: return Localized.text("The machine could not convert it for this device.")
        case .photosRefused: return Localized.text("Photos did not take it. You can keep it in Files.")
        case .notWritten: return Localized.text("It could not be written on this device.")
        }
    }

    public static func short(by bytes: Int, free: Int) -> String {
        Localized.text("There is %1$@ free. Make room for %2$@ more, then try again.", size(max(0, free)), size(bytes))
    }

    /// What the notice that ends a download says: how it ended, and which file.
    public static func notice(_ record: DownloadRecord) -> (title: String, body: String)? {
        switch record.phase {
        case .done: return (landed(record.landing), joined([record.name, record.total.map(size)]))
        case .failed:
            return (Localized.text("Download stopped"), record.name + "\n" + failure(record.failure ?? .unreachable))
        default: return nil
        }
    }

    public static func verb(_ landing: DownloadLanding) -> String {
        switch landing {
        case .files: return Localized.text("Save to Files")
        case .photos: return Localized.text("Save to Photos")
        case .share: return Localized.text("Share")
        }
    }

    public static func symbol(_ landing: DownloadLanding) -> String {
        switch landing {
        case .files: return "folder"
        case .photos: return "photo.on.rectangle.angled"
        case .share: return "square.and.arrow.up"
        }
    }

    public static func symbol(_ kind: MediaKind?) -> String {
        switch kind {
        case .picture: return "photo"
        case .video: return "film"
        case .model: return "cube"
        case .document: return "doc.text"
        case .audio: return "waveform"
        case nil: return "doc"
        }
    }

    static func joined(_ parts: [String?]) -> String { parts.compactMap { $0 }.joined(separator: " · ") }
}
