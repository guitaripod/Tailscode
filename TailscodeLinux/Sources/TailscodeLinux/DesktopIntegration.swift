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

        write(iconSVG, to: icon)
        if let png = Data(base64Encoded: iconPNGBase64.split(separator: "\n").joined()) {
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


    /// A 256px PNG of the same icon: KDE's launcher and taskbar resolve fixed-size PNGs reliably
    /// where an SVG depends on which gdk-pixbuf/Qt loaders the machine happens to have.
    private static let iconPNGBase64 = """
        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
        """

    private static let iconSVG = """
        <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
        <defs>
        <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1024" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="#18206E"/>
        <stop offset="1" stop-color="#070B26"/>
        </linearGradient>
        <linearGradient id="glass" x1="0" y1="300" x2="0" y2="780" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="#FFFFFF"/>
        <stop offset="1" stop-color="#D6E4EE"/>
        </linearGradient>
        <linearGradient id="amber" x1="0" y1="668" x2="0" y2="772" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="#FFC45E"/>
        <stop offset="1" stop-color="#E8962A"/>
        </linearGradient>
        <linearGradient id="ray" x1="0" y1="1" x2="0" y2="0">
        <stop offset="0" stop-color="#5CFFB8" stop-opacity="0.95"/>
        <stop offset="0.3" stop-color="#22D3EE" stop-opacity="0.6"/>
        <stop offset="0.65" stop-color="#8B5CF6" stop-opacity="0.28"/>
        <stop offset="1" stop-color="#F472B6" stop-opacity="0"/>
        </linearGradient>
        <filter id="soft" x="-10%" y="-30%" width="120%" height="160%">
        <feGaussianBlur stdDeviation="16"/>
        </filter>
        <filter id="rays" x="-5%" y="-10%" width="110%" height="120%">
        <feGaussianBlur stdDeviation="5"/>
        </filter>
        <filter id="lift" x="-20%" y="-20%" width="140%" height="140%">
        <feDropShadow dx="0" dy="14" stdDeviation="18" flood-color="#000000" flood-opacity="0.35"/>
        </filter>
        <clipPath id="tile">
        <rect width="1024" height="1024" rx="232"/>
        </clipPath>
        </defs>
        <g transform="translate(61.44 61.44) scale(0.88)">
        <g filter="url(#lift)">
        <rect width="1024" height="1024" rx="232" fill="url(#sky)"/>
        </g>
        <g clip-path="url(#tile)">
        <path d="M -40 872.5 L -8 869.3 L 24 865.4 L 56 860.6 L 88 854.6 L 120 847.1 L 152 837.9 L 184 827.0 L 216 814.3 L 248 799.7 L 280 783.3 L 312 765.1 L 344 745.3 L 376 724.2 L 408 701.8 L 440 678.6 L 472 654.9 L 504 630.9 L 536 606.9 L 568 583.4 L 600 560.6 L 632 538.8 L 664 518.2 L 696 499.2 L 728 481.8 L 760 466.2 L 792 452.5 L 824 440.7 L 856 430.6 L 888 422.3 L 920 415.5 L 952 410.0 L 984 405.7 L 1016 402.2 L 1048 399.1" fill="none" stroke="#5CFFB8" stroke-width="90" stroke-opacity="0.360" filter="url(#soft)"/>
        <path d="M -40 812.5 L -8 809.3 L 24 805.4 L 56 800.6 L 88 794.6 L 120 787.1 L 152 777.9 L 184 767.0 L 216 754.3 L 248 739.7 L 280 723.3 L 312 705.1 L 344 685.3 L 376 664.2 L 408 641.8 L 440 618.6 L 472 594.9 L 504 570.9 L 536 546.9 L 568 523.4 L 600 500.6 L 632 478.8 L 664 458.2 L 696 439.2 L 728 421.8 L 760 406.2 L 792 392.5 L 824 380.7 L 856 370.6 L 888 362.3 L 920 355.5 L 952 350.0 L 984 345.7 L 1016 342.2 L 1048 339.1" fill="none" stroke="#30DEE0" stroke-width="90" stroke-opacity="0.267" filter="url(#soft)"/>
        <path d="M -40 752.5 L -8 749.3 L 24 745.4 L 56 740.6 L 88 734.6 L 120 727.1 L 152 717.9 L 184 707.0 L 216 694.3 L 248 679.7 L 280 663.3 L 312 645.1 L 344 625.3 L 376 604.2 L 408 581.8 L 440 558.6 L 472 534.9 L 504 510.9 L 536 486.9 L 568 463.4 L 600 440.6 L 632 418.8 L 664 398.2 L 696 379.2 L 728 361.8 L 760 346.2 L 792 332.5 L 824 320.7 L 856 310.6 L 888 302.3 L 920 295.5 L 952 290.0 L 984 285.7 L 1016 282.2 L 1048 279.1" fill="none" stroke="#5698F2" stroke-width="90" stroke-opacity="0.179" filter="url(#soft)"/>
        <path d="M -40 692.5 L -8 689.3 L 24 685.4 L 56 680.6 L 88 674.6 L 120 667.1 L 152 657.9 L 184 647.0 L 216 634.3 L 248 619.7 L 280 603.3 L 312 585.1 L 344 565.3 L 376 544.2 L 408 521.8 L 440 498.6 L 472 474.9 L 504 450.9 L 536 426.9 L 568 403.4 L 600 380.6 L 632 358.8 L 664 338.2 L 696 319.2 L 728 301.8 L 760 286.2 L 792 272.5 L 824 260.7 L 856 250.6 L 888 242.3 L 920 235.5 L 952 230.0 L 984 225.7 L 1016 222.2 L 1048 219.1" fill="none" stroke="#A562E6" stroke-width="90" stroke-opacity="0.101" filter="url(#soft)"/>
        <path d="M -40 632.5 L -8 629.3 L 24 625.4 L 56 620.6 L 88 614.6 L 120 607.1 L 152 597.9 L 184 587.0 L 216 574.3 L 248 559.7 L 280 543.3 L 312 525.1 L 344 505.3 L 376 484.2 L 408 461.8 L 440 438.6 L 472 414.9 L 504 390.9 L 536 366.9 L 568 343.4 L 600 320.6 L 632 298.8 L 664 278.2 L 696 259.2 L 728 241.8 L 760 226.2 L 792 212.5 L 824 200.7 L 856 190.6 L 888 182.3 L 920 175.5 L 952 170.0 L 984 165.7 L 1016 162.2 L 1048 159.1" fill="none" stroke="#F472B6" stroke-width="90" stroke-opacity="0.040" filter="url(#soft)"/>
        <g filter="url(#rays)">
        <rect x="-12" y="476" width="13" height="448" fill="url(#ray)" fill-opacity="0.60"/>
        <rect x="0" y="474" width="13" height="448" fill="url(#ray)" fill-opacity="0.60"/>
        <rect x="12" y="483" width="13" height="438" fill="url(#ray)" fill-opacity="0.58"/>
        <rect x="24" y="535" width="13" height="384" fill="url(#ray)" fill-opacity="0.46"/>
        <rect x="36" y="510" width="13" height="407" fill="url(#ray)" fill-opacity="0.51"/>
        <rect x="48" y="456" width="13" height="460" fill="url(#ray)" fill-opacity="0.63"/>
        <rect x="60" y="419" width="13" height="495" fill="url(#ray)" fill-opacity="0.71"/>
        <rect x="72" y="396" width="13" height="516" fill="url(#ray)" fill-opacity="0.75"/>
        <rect x="84" y="472" width="13" height="437" fill="url(#ray)" fill-opacity="0.58"/>
        <rect x="96" y="502" width="13" height="405" fill="url(#ray)" fill-opacity="0.50"/>
        <rect x="108" y="468" width="13" height="436" fill="url(#ray)" fill-opacity="0.57"/>
        <rect x="120" y="428" width="13" height="473" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="132" y="408" width="13" height="490" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="144" y="372" width="13" height="523" fill="url(#ray)" fill-opacity="0.77"/>
        <rect x="156" y="400" width="13" height="491" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="168" y="383" width="13" height="504" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="180" y="409" width="13" height="473" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="192" y="412" width="13" height="466" fill="url(#ray)" fill-opacity="0.64"/>
        <rect x="204" y="441" width="13" height="433" fill="url(#ray)" fill-opacity="0.57"/>
        <rect x="216" y="457" width="13" height="412" fill="url(#ray)" fill-opacity="0.52"/>
        <rect x="228" y="418" width="13" height="445" fill="url(#ray)" fill-opacity="0.59"/>
        <rect x="240" y="384" width="13" height="474" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="252" y="384" width="13" height="468" fill="url(#ray)" fill-opacity="0.65"/>
        <rect x="264" y="406" width="13" height="440" fill="url(#ray)" fill-opacity="0.58"/>
        <rect x="276" y="433" width="13" height="406" fill="url(#ray)" fill-opacity="0.51"/>
        <rect x="288" y="449" width="13" height="384" fill="url(#ray)" fill-opacity="0.45"/>
        <rect x="300" y="415" width="13" height="411" fill="url(#ray)" fill-opacity="0.52"/>
        <rect x="312" y="365" width="13" height="454" fill="url(#ray)" fill-opacity="0.61"/>
        <rect x="324" y="313" width="13" height="499" fill="url(#ray)" fill-opacity="0.72"/>
        <rect x="336" y="316" width="13" height="488" fill="url(#ray)" fill-opacity="0.69"/>
        <rect x="348" y="303" width="13" height="494" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="360" y="299" width="13" height="490" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="372" y="264" width="13" height="517" fill="url(#ray)" fill-opacity="0.76"/>
        <rect x="384" y="275" width="13" height="497" fill="url(#ray)" fill-opacity="0.71"/>
        <rect x="396" y="273" width="13" height="491" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="408" y="246" width="13" height="510" fill="url(#ray)" fill-opacity="0.74"/>
        <rect x="420" y="256" width="13" height="491" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="432" y="276" width="13" height="463" fill="url(#ray)" fill-opacity="0.63"/>
        <rect x="444" y="242" width="13" height="487" fill="url(#ray)" fill-opacity="0.69"/>
        <rect x="456" y="210" width="13" height="511" fill="url(#ray)" fill-opacity="0.74"/>
        <rect x="468" y="237" width="13" height="475" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="480" y="229" width="13" height="473" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="492" y="235" width="13" height="459" fill="url(#ray)" fill-opacity="0.62"/>
        <rect x="504" y="182" width="13" height="503" fill="url(#ray)" fill-opacity="0.72"/>
        <rect x="516" y="171" width="13" height="505" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="528" y="129" width="13" height="537" fill="url(#ray)" fill-opacity="0.80"/>
        <rect x="540" y="135" width="13" height="523" fill="url(#ray)" fill-opacity="0.77"/>
        <rect x="552" y="135" width="13" height="514" fill="url(#ray)" fill-opacity="0.75"/>
        <rect x="564" y="172" width="13" height="468" fill="url(#ray)" fill-opacity="0.65"/>
        <rect x="576" y="178" width="13" height="454" fill="url(#ray)" fill-opacity="0.61"/>
        <rect x="588" y="202" width="13" height="421" fill="url(#ray)" fill-opacity="0.54"/>
        <rect x="600" y="216" width="13" height="399" fill="url(#ray)" fill-opacity="0.49"/>
        <rect x="612" y="136" width="13" height="470" fill="url(#ray)" fill-opacity="0.65"/>
        <rect x="624" y="162" width="13" height="437" fill="url(#ray)" fill-opacity="0.57"/>
        <rect x="636" y="181" width="13" height="409" fill="url(#ray)" fill-opacity="0.51"/>
        <rect x="648" y="153" width="13" height="430" fill="url(#ray)" fill-opacity="0.56"/>
        <rect x="660" y="146" width="13" height="429" fill="url(#ray)" fill-opacity="0.56"/>
        <rect x="672" y="135" width="13" height="432" fill="url(#ray)" fill-opacity="0.56"/>
        <rect x="684" y="145" width="13" height="415" fill="url(#ray)" fill-opacity="0.52"/>
        <rect x="696" y="154" width="13" height="399" fill="url(#ray)" fill-opacity="0.49"/>
        <rect x="708" y="152" width="13" height="394" fill="url(#ray)" fill-opacity="0.48"/>
        <rect x="720" y="131" width="13" height="409" fill="url(#ray)" fill-opacity="0.51"/>
        <rect x="732" y="65" width="13" height="468" fill="url(#ray)" fill-opacity="0.65"/>
        <rect x="744" y="66" width="13" height="462" fill="url(#ray)" fill-opacity="0.63"/>
        <rect x="756" y="-17" width="13" height="539" fill="url(#ray)" fill-opacity="0.81"/>
        <rect x="768" y="12" width="13" height="505" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="780" y="51" width="13" height="460" fill="url(#ray)" fill-opacity="0.63"/>
        <rect x="792" y="18" width="13" height="489" fill="url(#ray)" fill-opacity="0.69"/>
        <rect x="804" y="-5" width="13" height="507" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="816" y="-37" width="13" height="535" fill="url(#ray)" fill-opacity="0.80"/>
        <rect x="828" y="-26" width="13" height="519" fill="url(#ray)" fill-opacity="0.76"/>
        <rect x="840" y="-34" width="13" height="523" fill="url(#ray)" fill-opacity="0.77"/>
        <rect x="852" y="-50" width="13" height="536" fill="url(#ray)" fill-opacity="0.80"/>
        <rect x="864" y="-5" width="13" height="487" fill="url(#ray)" fill-opacity="0.69"/>
        <rect x="876" y="-22" width="13" height="501" fill="url(#ray)" fill-opacity="0.72"/>
        <rect x="888" y="-31" width="13" height="507" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="900" y="-100" width="13" height="573" fill="url(#ray)" fill-opacity="0.88"/>
        <rect x="912" y="-34" width="13" height="505" fill="url(#ray)" fill-opacity="0.73"/>
        <rect x="924" y="8" width="13" height="460" fill="url(#ray)" fill-opacity="0.63"/>
        <rect x="936" y="-8" width="13" height="474" fill="url(#ray)" fill-opacity="0.66"/>
        <rect x="948" y="42" width="13" height="422" fill="url(#ray)" fill-opacity="0.54"/>
        <rect x="960" y="53" width="13" height="409" fill="url(#ray)" fill-opacity="0.51"/>
        <rect x="972" y="101" width="13" height="360" fill="url(#ray)" fill-opacity="0.40"/>
        <rect x="984" y="82" width="13" height="378" fill="url(#ray)" fill-opacity="0.44"/>
        <rect x="996" y="37" width="13" height="421" fill="url(#ray)" fill-opacity="0.54"/>
        <rect x="1008" y="54" width="13" height="403" fill="url(#ray)" fill-opacity="0.50"/>
        <rect x="1020" y="-35" width="13" height="490" fill="url(#ray)" fill-opacity="0.70"/>
        <rect x="1032" y="-30" width="13" height="484" fill="url(#ray)" fill-opacity="0.68"/>
        </g>
        <path d="M -40 902.5 L -8 899.3 L 24 895.4 L 56 890.6 L 88 884.6 L 120 877.1 L 152 867.9 L 184 857.0 L 216 844.3 L 248 829.7 L 280 813.3 L 312 795.1 L 344 775.3 L 376 754.2 L 408 731.8 L 440 708.6 L 472 684.9 L 504 660.9 L 536 636.9 L 568 613.4 L 600 590.6 L 632 568.8 L 664 548.2 L 696 529.2 L 728 511.8 L 760 496.2 L 792 482.5 L 824 470.7 L 856 460.6 L 888 452.3 L 920 445.5 L 952 440.0 L 984 435.7 L 1016 432.2 L 1048 429.1" fill="none" stroke="#7DFFC8" stroke-width="26" stroke-opacity="0.8" filter="url(#soft)"/>
        <circle cx="199" cy="320" r="3.4" fill="#FFFFFF" fill-opacity="0.36"/>
        <circle cx="215" cy="526" r="2.3" fill="#FFFFFF" fill-opacity="0.39"/>
        <circle cx="401" cy="325" r="3.5" fill="#FFFFFF" fill-opacity="0.44"/>
        <circle cx="206" cy="458" r="3.5" fill="#FFFFFF" fill-opacity="0.52"/>
        <circle cx="918" cy="178" r="3.3" fill="#FFFFFF" fill-opacity="0.51"/>
        <circle cx="388" cy="364" r="2.7" fill="#FFFFFF" fill-opacity="0.61"/>
        <circle cx="822" cy="142" r="3.1" fill="#FFFFFF" fill-opacity="0.44"/>
        <circle cx="160" cy="510" r="3.1" fill="#FFFFFF" fill-opacity="0.40"/>
        <circle cx="658" cy="177" r="4.0" fill="#FFFFFF" fill-opacity="0.42"/>
        <circle cx="118" cy="176" r="2.9" fill="#FFFFFF" fill-opacity="0.50"/>
        <circle cx="376" cy="88" r="2.5" fill="#FFFFFF" fill-opacity="0.68"/>
        <circle cx="478" cy="412" r="2.3" fill="#FFFFFF" fill-opacity="0.36"/>
        <circle cx="351" cy="232" r="2.4" fill="#FFFFFF" fill-opacity="0.41"/>
        <circle cx="111" cy="483" r="3.1" fill="#FFFFFF" fill-opacity="0.39"/>
        <circle cx="714" cy="174" r="2.3" fill="#FFFFFF" fill-opacity="0.55"/>
        <circle cx="846" cy="93" r="3.8" fill="#FFFFFF" fill-opacity="0.41"/>
        <path d="M 342.77 267.73 L 570.77 461.73 A 66.0 66.0 0 0 1 570.77 562.27 L 342.77 756.27 A 66.0 66.0 0 0 1 257.23 655.73 L 426.15 512.00 L 257.23 368.27 A 66.0 66.0 0 0 1 342.77 267.73 Z" fill="url(#glass)"/>
        <rect x="584" y="668" width="212" height="104" rx="52.0" fill="url(#amber)"/>
        </g>
        </g>
        </svg>
        """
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
    }

    /// Back to 1.0 in the file as well as the session: the settings file only ever learns values
    /// and never a removal, so a reset that cleared the defaults alone came back as the old zoom on
    /// the next launch.
    static func reset() {
        SettingsFile.set(nil, forKey: key)
        tailscode_set_text_scale(1.0)
    }
}
