import CodingAgentKit
import Foundation

/// Asking a machine to start its server over, in the words every client uses for it.
///
/// A server that has been up for a week is running the model list, the config and the plugins it
/// resolved a week ago, and the machine it runs on is usually one the person asking cannot open a
/// terminal on. So the restart belongs where the server is explained, next to everything else about
/// it — and it belongs behind a sentence, because a restart is not free: whatever the machine is
/// answering right now stops where it stands.
public enum ServerRestart {
    public static var title: String { Localized.text("Restart server") }

    public static var detail: String {
        Localized.text("Picks up new models, config and plugins")
    }

    public static func confirmTitle(_ serverName: String) -> String {
        Localized.text("Restart %@?", serverName)
    }

    /// What it costs, said before the press rather than after it. The count is what this device
    /// knows is running on that machine, so it is stated only when there is something to state.
    /// The server never takes a turn with it, so the cost is time rather than work: it waits.
    public static func confirmBody(workingTurns: Int) -> String {
        let base = Localized.text(
            "It waits until nothing is running on it, then restarts and comes back with everything it reads at startup — models, config, plugins.")
        guard workingTurns > 0 else { return base }
        let wait =
            workingTurns == 1
            ? Localized.text("A turn is running on it. The restart waits for it to finish.")
            : Localized.text(
                "%lld turns are running on it. The restart waits for them to finish.",
                workingTurns)
        return base + "\n\n" + wait
    }

    /// The same, with the second way the press offers: a machine too busy to ever be idle is
    /// restarted now, and what it was doing is continued rather than lost, so nobody needs a
    /// terminal on it.
    public static func confirmBody(workingTurns: Int, offersNow: Bool) -> String {
        let body = confirmBody(workingTurns: workingTurns)
        guard offersNow else { return body }
        return body + "\n\n" + nowDetail
    }

    public static var nowAction: String { Localized.text("Restart now") }

    public static func nowConfirmTitle(_ serverName: String) -> String {
        Localized.text("Restart %@ now?", serverName)
    }

    public static var nowDetail: String {
        Localized.text(
            "Restart now doesn't wait: whatever is running stops and is picked back up once the server is back.")
    }

    public static var action: String { Localized.text("Restart") }
    public static var underway: String { Localized.text("Restarting…") }

    public static var symbol: String { "arrow.clockwise.circle" }
    public static var glyph: String { "⟳" }

    /// A restart that could not be asked for: the honest refusal, said the same on every desk.
    public static var refusedTitle: String { Localized.text("Cannot restart") }

    public static func refused(_ serverName: String) -> String {
        Localized.text("%@ cannot restart itself.", serverName)
    }

    /// Whether this backend has a route for a restart: a client never offers a press that
    /// cannot land.
    public static func isOffered(_ backend: any CodingAgentBackend) -> Bool {
        backend is any SelfUpdatingBackend
    }

    public static var allTitle: String { Localized.text("Restart all servers") }

    public static func allConfirmTitle(_ count: Int) -> String {
        Localized.text("Restart all %lld servers?", count)
    }

    /// What restarting everything costs: time, never a turn.
    public static var allConfirmBody: String {
        Localized.text(
            "Each server waits until nothing is running on it, then restarts and comes back with everything it reads at startup.")
    }

    public static func allUnderway(done: Int, total: Int) -> String {
        Localized.text("%lld of %lld restarted…", done, total)
    }

    public static func allRefused(_ names: [String]) -> String {
        Localized.text("Couldn't restart %@.", names.joined(separator: ", "))
    }
}
