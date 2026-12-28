import CGtkShim
import Foundation
import TailscodeCore

/// The shell shows an app's icon only when it can match the window to a desktop entry — and on
/// Wayland the match key is the GApplication id, so the entry must be named after it exactly.
/// A `tailscode.desktop` next to a window whose app id is `io.github.guitaripod.Tailscode` matches
/// nothing, and the taskbar draws the blank-page fallback. This installs the icon and the
/// correctly-named entry into the user's XDG data dirs on any launch that finds them missing or
/// stale, and removes the misnamed entry an earlier build left behind.
///
/// It is for a binary the person built themselves and nothing else. A packaged install already has
/// the entry, the metainfo and the whole icon ramp in its prefix — written by the package, owned by
/// the package, and removed when it is — so writing a second copy into `~/.local/share` would leave
/// a duplicate in the launcher that no uninstall ever takes away, pointing at whatever path the
/// binary happened to have. Inside a Flatpak it is worse than useless: the write lands in the
/// sandbox's private data directory, where the host session never looks, with an `Exec` naming a
/// path that does not exist outside.
enum DesktopIntegration {
    static let appID = "io.github.guitaripod.Tailscode"

    /// Whether this process should write its own desktop entry: only when the binary is one the
    /// person built and put in their own home, and only when no package has already claimed the
    /// id in a system data directory.
    static var shouldInstallEntry: Bool {
        let environment = ProcessInfo.processInfo.environment
        guard environment["FLATPAK_ID"] == nil,
            !FileManager.default.fileExists(atPath: "/.flatpak-info")
        else { return false }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let executable = DesktopGuard.executablePath
        guard executable.hasPrefix(home + "/") else { return false }

        let dirs = (environment["XDG_DATA_DIRS"] ?? "/usr/local/share:/usr/share")
            .split(separator: ":").map(String.init)
        return !dirs.contains {
            FileManager.default.fileExists(atPath: "\($0)/applications/\(appID).desktop")
        }
    }

    static func ensureInstalled() {
        guard shouldInstallEntry else { return }
        let data = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share", isDirectory: true)
        let icon = data.appendingPathComponent("icons/hicolor/scalable/apps/\(appID).svg")
        let entry = data.appendingPathComponent("applications/\(appID).desktop")

        write(DesktopIcon.svg, to: icon)
        if let png = Data(base64Encoded: DesktopIcon.pngBase64.split(separator: "\n").joined()) {
            let raster = data.appendingPathComponent("icons/hicolor/256x256/apps/\(appID).png")
            if (try? Data(contentsOf: raster)) != png {
                try? FileManager.default.createDirectory(
                    at: raster.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? png.write(to: raster)
            }
        }
        let changed = write(desktopEntry(), to: entry)
        if changed { registerLinkHandler() }
        let wrote = write(
            runnerPlugin, to: data.appendingPathComponent("krunner/dbusplugins/\(appID).desktop"))
        if isPlasma, wrote || !runnerAnnounced { announceRunner() }

        for legacy in [
            data.appendingPathComponent("applications/tailscode.desktop"),
            data.appendingPathComponent("applications/com.guitaripod.tailscode.desktop"),
            data.appendingPathComponent("icons/hicolor/scalable/apps/tailscode.svg"),
            data.appendingPathComponent("icons/hicolor/scalable/apps/com.guitaripod.tailscode.svg"),
            data.appendingPathComponent("icons/hicolor/256x256/apps/com.guitaripod.tailscode.png"),
        ] where FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.removeItem(at: legacy)
        }
    }

    @discardableResult
    private static func write(_ content: String, to target: URL) -> Bool {
        guard (try? String(contentsOf: target, encoding: .utf8)) != content else { return false }
        try? FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? content.write(to: target, atomically: true, encoding: .utf8)
        return true
    }

    /// What tells Plasma's KRunner to ask this app for the chat behind a commit (`KRunnerCommits`).
    /// Harmless on a desktop that has no KRunner: nothing else reads the folder it lives in.
    static var runnerPlugin: String {
        """
        [Desktop Entry]
        Name=Tailscode
        Comment=Find the chat that made a commit
        X-KDE-ServiceTypes=Plasma/Runner
        Type=Service
        Icon=\(appID)
        X-KDE-PluginInfo-Author=Tailscode
        X-KDE-PluginInfo-Name=\(appID)
        X-KDE-PluginInfo-Version=1.0
        X-KDE-PluginInfo-License=GPL-3.0
        X-KDE-PluginInfo-EnabledByDefault=true
        X-Plasma-API=DBus
        X-Plasma-DBusRunner-Service=\(appID)
        X-Plasma-DBusRunner-Path=\(KRunnerCommits.path)
        X-Plasma-Request-Actions-Once=true
        X-Plasma-Runner-Min-Letter-Count=\(ShippedRunner.fewestLetters)

        """
    }

    private static var isPlasma: Bool {
        (ProcessInfo.processInfo.environment["XDG_CURRENT_DESKTOP"] ?? "").uppercased().contains("KDE")
    }

    /// Whether KRunner's settings already say anything about this runner: a plugin written by a
    /// copy that could not reach the desktop's settings (a build run in a harness with its own) is
    /// announced by the next copy that can.
    private static var runnerAnnounced: Bool {
        let environment = ProcessInfo.processInfo.environment
        let config = environment["XDG_CONFIG_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config")
        guard
            let text = try? String(
                contentsOf: config.appendingPathComponent("krunnerrc"), encoding: .utf8)
        else { return false }
        return text.contains("\(appID)Enabled=")
    }

    /// KRunner reads its plugins when its own settings change, not when a file appears, so the
    /// first time the plugin is written the setting that enables it is written too, through the
    /// desktop's own tool and with its change notice: KRunner then loads the runner at once
    /// instead of at the next login.
    private static func announceRunner() {
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        tool.arguments = [
            "kwriteconfig6", "--file", "krunnerrc", "--group", "Plugins", "--key", "\(appID)Enabled",
            "--notify", "true",
        ]
        tool.standardOutput = FileHandle.nullDevice
        tool.standardError = FileHandle.nullDevice
        try? tool.run()
    }

    /// Makes this the app a `tailscode://` link opens in, which is the road a pairing link takes
    /// from a terminal, a message or a browser to the window. Done once, when the entry that
    /// declares it is written, and by the desktop's own tool so the choice lands where the desktop
    /// reads it.
    private static func registerLinkHandler() {
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        tool.arguments = ["xdg-mime", "default", "\(appID).desktop", "x-scheme-handler/tailscode"]
        tool.standardOutput = FileHandle.nullDevice
        tool.standardError = FileHandle.nullDevice
        try? tool.run()
    }

    /// Points Exec at the installed binary when there is one, so a dev build refreshing the entry
    /// never redirects the launcher into a `.build` directory that the next `swift build` replaces.
    private static func desktopEntry() -> String {
        let installed = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin/tailscode").path
        let exec = FileManager.default.isExecutableFile(atPath: installed)
            ? installed : (Arguments.all.first.map { URL(fileURLWithPath: $0).path } ?? "tailscode")
        return entryText(exec: exec)
    }

    static func entryText(exec: String) -> String {
        return """
        [Desktop Entry]
        Type=Application
        Name=Tailscode
        Comment=Drive your coding agents over Tailscale
        Exec=\(exec) %u
        MimeType=x-scheme-handler/tailscode;
        Icon=\(appID)
        Terminal=false
        Categories=Development;Network;
        StartupWMClass=\(appID)
        """
    }
}

/// Font scale as a live, keyboard-driven preference: `gtk-xft-dpi` multiplies every font in the
/// app — chrome and canvas alike — the way a terminal's Ctrl+= does, and it survives relaunch.
/// Read from the settings file alone: a zoom undone with Ctrl+0 leaves the file and not the
/// defaults' plist, which used to hand the old zoom back on every launch.
enum UIScale {
    private static let key = "tailscode.uiScale"

    static var factor: Double {
        let stored = SettingsFile.stored(forKey: key)
        let value = (stored as? Double) ?? (stored as? NSNumber)?.doubleValue ?? 0
        return value == 0 ? 1.0 : value
    }

    static func apply() {
        tailscode_set_text_scale(factor)
    }

    static func step(_ delta: Double) {
        let next = min(2.0, max(0.6, ((factor + delta) * 10).rounded() / 10))
        SettingsFile.set(next, forKey: key)
        tailscode_set_text_scale(next)
        BrainPanels.typeMoved()
    }

    /// Back to 1.0 in the file as well as the session: the settings file only ever learns values
    /// and never a removal, so a reset that cleared the defaults alone came back as the old zoom on
    /// the next launch.
    static func reset() {
        SettingsFile.set(nil, forKey: key)
        tailscode_set_text_scale(1.0)
        BrainPanels.typeMoved()
    }
}
