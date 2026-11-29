import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// Plasma's launcher finds the chat behind a change: KRunner asks the running app over D-Bus for
/// the commits whose words were typed (`ShippedRunner`), and running one opens the chat that made
/// it, raised with the launcher's own activation token so the desktop lets it come forward. The
/// plugin that tells KRunner where to ask is installed beside the app's desktop entry
/// (`DesktopIntegration.runnerPlugin`).
enum KRunnerCommits {
    static let path = "/io/github/guitaripod/Tailscode/Runner"
    nonisolated(unsafe) private static var lastRefresh: Date?

    private static let match: TailscodeRunnerMatch = { query, reply, _ in
        guard let query, let reply else { return }
        KRunnerCommits.answer(String(cString: query), into: reply)
    }

    private static let runner: TailscodeRunnerRun = { identifier, token, _ in
        guard let identifier else { return }
        KRunnerCommits.run(String(cString: identifier), token: token.map { String(cString: $0) })
    }

    /// Serves the runner on the app's own bus name. Main thread, once the application holds it.
    static func serve(on app: UnsafeMutablePointer<AdwApplication>) {
        guard let connection = g_application_get_dbus_connection(ptr(app)) else { return }
        let served = tailscode_runner_serve(connection, path, match, runner, nil)
        FileHandle.standardError.write(
            Data((served == 1 ? "krunner runner served at \(path)\n" : "krunner runner refused\n").utf8))
    }

    /// Sets the answers without a bus, for a check of what `Match` would say.
    static func installHandlers() {
        tailscode_runner_handlers(match, runner, nil)
    }

    static func answer(_ query: String, into reply: OpaquePointer) {
        refreshIfStale()
        for match in ShippedRunner.matches(query, in: ShippedDesk.shared.held) {
            tailscode_runner_add(
                reply, match.identifier, match.text, match.subtext, DesktopIntegration.appID,
                match.relevance, match.exact ? 1 : 0)
        }
    }

    /// A launcher asks at every keystroke: the servers are asked at most once a minute, in the
    /// background, and the answer that is already held is the one given now.
    private static func refreshIfStale() {
        let now = Date()
        if let lastRefresh, now.timeIntervalSince(lastRefresh) < ShippedRunner.refreshEvery { return }
        lastRefresh = now
        Task {
            let sources = await MainWindow.shippedSources()
            guard !sources.isEmpty else { return }
            _ = await ShippedDesk.shared.index(sources: sources)
        }
    }

    static func run(_ identifier: String, token: String?) {
        guard let chat = ShippedSpotlight.session(in: identifier) else { return }
        Gtk.onMain {
            guard let window = mainWindow else { return }
            if let token, let widget = window.window { gtk_window_set_startup_id(ptr(widget), token) }
            window.raise()
            window.openSearchResult(profileID: chat.profileID ?? "", sessionID: chat.sessionID)
        }
    }
}
