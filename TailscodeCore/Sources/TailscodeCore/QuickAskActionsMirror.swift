import Foundation

/// The phone's actions are the desktop's own: the list is written where a keyboard is, in a
/// desktop quick ask or by hand, and the phone reads that file off a machine through its bridge
/// and keeps the copy. One list has one home, so the phone edits nothing and every change made on
/// the desktop arrives here unasked.
///
/// The machine the list was last found on is remembered and asked first; a machine that has lost
/// its file is passed over for the next one that has one. Nothing is ever written back.
public enum QuickAskActionsMirror {
    /// Where each desktop keeps its list, relative to the home folder the bridge reads from:
    /// Linux, the Mac build a person installs, the Mac App Store build's container.
    public static let paths = [
        "~/.config/tailscode/quick-actions.json",
        "~/Library/Application Support/Tailscode/quick-actions.json",
        "~/Library/Containers/com.guitaripod.tailscode/Data/Library/Application Support/Tailscode/quick-actions.json",
    ]

    /// How long a copy is trusted before a summon asks the machine again.
    public static let freshness: TimeInterval = 120

    public struct Source: Codable, Sendable, Equatable {
        public let profileID: String
        public let machine: String
        public let path: String
        public let at: Date

        public init(profileID: String, machine: String, path: String, at: Date) {
            self.profileID = profileID
            self.machine = machine
            self.path = path
            self.at = at
        }
    }

    public struct Machine: Sendable, Equatable {
        public let profileID: String
        public let name: String

        public init(profileID: String, name: String) {
            self.profileID = profileID
            self.name = name
        }
    }

    nonisolated(unsafe) static var defaults = UserDefaults.standard
    static let key = "tailscode.quickask.actions.mirror"

    public static var source: Source? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Source.self, from: $0) }
    }

    static func record(_ source: Source?) {
        guard let source, let data = try? JSONEncoder().encode(source) else {
            defaults.removeObject(forKey: key)
            return
        }
        defaults.set(data, forKey: key)
    }

    public static func isStale(now: Date = Date()) -> Bool {
        guard let source else { return true }
        return now.timeIntervalSince(source.at) > freshness
    }

    /// The machines to look on: the one the list came from first, then the rest as given.
    public static func order(_ machines: [Machine]) -> [Machine] {
        guard let id = source?.profileID, let first = machines.first(where: { $0.profileID == id })
        else { return machines }
        return [first] + machines.filter { $0.profileID != id }
    }

    /// Asks each machine for its list, the remembered one first, and keeps the first that reads.
    /// `read` answers a file's text, or nil for a machine that has none there or cannot be asked.
    @discardableResult
    public static func pull(
        machines: [Machine], now: Date = Date(),
        read: @Sendable (String, String) async -> String?
    ) async -> Source? {
        for machine in order(machines) {
            for path in paths {
                guard let text = await read(machine.profileID, path),
                    QuickAskActions.adopt(Data(text.utf8))
                else { continue }
                let found = Source(
                    profileID: machine.profileID, machine: machine.name, path: path, at: now)
                record(found)
                return found
            }
        }
        return nil
    }

    /// Where the list in hand came from, said under the list: the machine and how long ago, or
    /// that the app's own list is all there is until a desktop has written one.
    public static func line(now: Date = Date()) -> String {
        guard let source else { return QuickAskMirrorWords.ownOnly }
        let age = now.timeIntervalSince(source.at)
        guard age >= 60 else { return Localized.text("From %@ · just now", source.machine) }
        return Localized.text(
            "From %@ · %@ ago", source.machine, SessionRowModel.age(of: source.at, asOf: now))
    }
}

public enum QuickAskMirrorWords {
    public static var ownOnly: String {
        Localized.text("The app's own actions — write yours in a desktop quick ask")
    }
    public static var refresh: String { Localized.text("Read again from the desktop") }
}
