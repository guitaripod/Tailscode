import ActivityKit
import AppIntents
import Foundation
#if !CORE_BY_PATH
    import TailscodeCore
#endif

/// The Studio's Live Activity: the picture or the clip in hand, from the press that asked for it until
/// nothing is out. The app alone writes it; no server knows of it.
struct StudioActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var card: StudioCard
        /// The file name of a small picture beside it: the machine's sketch so far, or what it starts from.
        var art: String?
    }
}

/// Where a press on the card leads: to the pictures or the clips, and to the very one it settled on.
enum StudioCardLink {
    private static let field = "waiting"

    static func url(_ card: StudioCard) -> URL? {
        var link = URLComponents(string: card.isClip ? "tailscode://video" : "tailscode://images")
        if let ending = card.ending { link?.queryItems = [URLQueryItem(name: field, value: ending.id)] }
        return link?.url
    }

    static func waiting(in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == field }?.value
    }
}

/// Stops everything the Studio has out, from the card that shows it. It runs in the app, which the system
/// starts for it when it has to, and never opens it.
struct StopStudioIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop"
    static let isDiscoverable = false

    /// What stopping is, handed over by the app at launch: the card's own process has nothing to stop.
    @MainActor static var stop: (@Sendable () async -> Void)?

    func perform() async throws -> some IntentResult {
        await Self.stop?()
        return .result()
    }
}

/// Where the small pictures on the card are kept: the folder the app and the card both see. It holds no
/// more than the last few and is emptied when the card goes.
enum StudioActivityArt {
    /// The side of the square a picture is drawn in on the card, in pixels. A larger one can keep iOS
    /// from showing the card at all.
    static let side = 168
    private static let kept = 3

    private static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: UsageWidgetStore.suiteName)?
            .appendingPathComponent("Library/Caches/studio-card", isDirectory: true)
    }

    static func url(_ name: String) -> URL? { folder?.appendingPathComponent(name) }

    static func write(_ data: Data) -> String? {
        guard let folder else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = name(at: Date())
        guard (try? data.write(to: folder.appendingPathComponent(name), options: .atomic)) != nil else {
            return nil
        }
        for old in names(in: folder).dropLast(kept) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(old))
        }
        return name
    }

    /// Leaves what was made since for the next card, which may be asked for while this one goes.
    static func clear(madeBefore moment: Date) {
        guard let folder else { return }
        let first = name(at: moment)
        for name in names(in: folder) where name < first {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static func name(at moment: Date) -> String {
        "\(Int(moment.timeIntervalSince1970 * 1000)).jpg"
    }

    private static func names(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }
}
