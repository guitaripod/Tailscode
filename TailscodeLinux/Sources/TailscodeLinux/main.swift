import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// `--selftest` never opens a display: a headless box, a tty, or a build loop over ssh has no
/// Wayland or X to render into, and that is exactly where this app most needs to be checked.
/// Read before anything asks a preference: the durable copy of the app's own state lives in a
/// file, not in the executable-keyed defaults store a reinstall abandons.
tailscode_malloc_tune()
if Arguments.contains(ColosseumGlass.kindling) { ColosseumGlass.kindleAndExit() }
_ = tailscode_crash_logger_install(AppLog.current.path, TailscodeVersion.current)
Trace.stamp("main")
DesktopGuard.keepPicturesHome()
SettingsFile.load()
NotificationCenter.default.addObserver(
    forName: CleanSetting.didChange, object: nil, queue: nil
) { _ in
    SettingsFile.capture()
}
SettingsYourModelPage.follow()
PowerWatch.begin()
Preferences.welcomeNewcomer()
TailscodeClientFeatures.declare()
Task.detached {
    await UploadDesk.shared.use(
        slimmer: nil,
        hearer: ClipListener(
            recognizer: { DeviceDictation.clips }, sound: ClipSound.read))
}
SculptPaint.install()
AuraSpeaker.shared.warmIfOn()
AgentChatsGate.declare(for: ServerDirectory.atLaunch())

/// The quick ask's actions live beside the settings file, where a hand or an agent can edit them.
QuickAskActions.fileURL = SettingsFile.url.deletingLastPathComponent()
    .appendingPathComponent("quick-actions.json")
QuickAskLaterStore.fileURL = SettingsFile.url.deletingLastPathComponent()
    .appendingPathComponent("quick-later.json")

/// The retired "Tighter rows" switch becomes the chat density once, now that the file has been
/// read back and before the first stylesheet is made from it.
Preferences.migrateLegacyDensity()

/// The keys for panes this client no longer contains. The registry is Core's and every client
/// answers it, so a chord left bound to a pane that was removed is a key that does nothing and a
/// cheat sheet that documents it.
ShortcutSet.unavailable = ["focus.files", "pane.files"]

/// Read after the file and before anything opens a composer, in that order: the store adopts what
/// 1.9 left in the defaults, and only then is the settings file told to stop carrying keys that
/// have moved out of it into the store's own.
DraftStore.warm()
SettingsFile.forget(prefix: "tailscode.draft.")

/// The two video sites' tokens belong wherever this box keeps a secret, which on a session with no
/// keyring is a 0600 file. Handed over before anything reads an account: an uninstalled store makes
/// every account read as signed out, which is a feature quietly missing rather than a failure.
MediaAccounts.install(FileSecretStore())

/// How a press on a chat — read, pinned, filed away, saved — reaches the server that holds it:
/// handed over once, so the press can be answered from this desk and delivered a second later.
SessionMarkSync.shared.configure { await ServerDirectory.shared.backend(forProfileID: $0) }
ProjectIconDesk.shared.configure { await ServerDirectory.shared.backend(forProfileID: $0) }

/// The head's layers are read by a loader this client supplies; Core only asks for them by name.
NeuralAssetFiles.install()

/// Every send carries the reader's Clean stop to the agent, so words nobody reads are never written.
ReplyStyleSource.set { chat in CleanBrief.current(chat: chat, surface: .regular) ?? "" }

if SelfTest.isRequested {
    Task { await SelfTest.run() }
    dispatchMain()
}

if ProbeNewChat.isRequested {
    Task { await ProbeNewChat.run() }
    dispatchMain()
}

/// Anything that is not a request to open a window is answered before GApplication registers on
/// the session bus. An unrecognised flag that reaches `g_application_run` starts a headless
/// instance that owns the name forever, and every launch after it remote-activates that zombie and
/// exits without a window.
if Arguments.contains("--version") {
    print("tailscode \(TailscodeVersion.current)")
    exit(0)
}

if Arguments.contains("--help") || Arguments.contains("-h") {
    print(TailscodeVersion.usage)
    exit(0)
}

/// The flight recorder read back: the ring another launch — or this machine's frozen session —
/// wrote, decoded and newest last. Answered without a window, like `--version`.
if Arguments.contains("--flight") {
    exit(FlightWriter.printRing(minutes: Arguments.value(after: "--flight").flatMap(Double.init)))
}

/// What the watchdog wrote down when the main thread was pinned: the log's last captures, their
/// stacks resolved against this binary. Answered without a window.
if Arguments.contains("--stacks") {
    exit(StackReader.printCaptures(count: Arguments.value(after: "--stacks").flatMap(Int.init) ?? 3))
}

/// What this launch would put on its own systemd unit, applied and read back.
if Arguments.contains("--limits") {
    exit(ResourceGuard.printLimits())
}

/// The catalog as data — every theme, both appearances, the colours as corrected rather than as
/// authored, with each slot's measured contrast. A theme is judged by how it reads, and this is
/// how anything without eyes on the window reads it.
if Arguments.contains("--themes") {
    print(ThemeReport.text())
    exit(0)
}

/// `--gapplication-service` is GApplication's own flag, and it arrives from the D-Bus service file
/// a packaged install ships rather than from a person: the desktop activates the app by name and
/// the process is expected to register, serve the request and exit on idle. Rejecting it as a stray
/// would make every launcher click on a packaged build print a usage block and exit 2.
let knownOptions: Set<String> = [
    "--selftest", "--probe-newchat", "--connect", "--password", "--name",
    "--version", "--help", "-h", "--themes", "--force-desktop", "--demo", "--ask",
    "--background", "--gapplication-service", "--flight", "--limits", "--stacks",
]
if let stray = Arguments.flags.first(where: {
    $0.hasPrefix("-") && !knownOptions.contains($0)
}) {
    print("unknown option \(stray)\n\n\(TailscodeVersion.usage)")
    exit(2)
}

/// The chosen icons, the same on every device with these servers. After every answer that opens no
/// window, so a self test never tells a real server what it dressed a model in.
MarkLookSync.shared.configure {
    var servers: [MarkLookSync.Server] = []
    for profile in await ServerDirectory.shared.servers() {
        guard let backend = await ServerDirectory.shared.backend(for: profile),
            let server = MarkLookSync.Server(id: profile.id, backend: backend)
        else { continue }
        servers.append(server)
    }
    return servers
}

/// Which of those servers can be asked to set themselves up for pictures.
PictureServers.shared.configure {
    var homes: [PictureServer] = []
    for profile in await ServerDirectory.shared.servers() {
        let password = await ServerDirectory.shared.password(for: profile)
        if let home = PictureServer(profile: profile, password: password) { homes.append(home) }
    }
    return homes
}

if Connect.isRequested, LaunchLink.isHeadlessConnect(arguments: Arguments.all) {
    Task { await Connect.run() }
    dispatchMain()
}

if Arguments.contains("--demo") {
    DemoMode.enter()
    Soak.installIfRequested()
}

ToolkitFloor.enforce()
DesktopGuard.enforce()

/// The first line of every session's log, and the one a bug report is read against: what was
/// running, how it got here, and what it was linked to.
AppLog.write(
    .lifecycle,
    "launch \(TailscodeVersion.current) · \(LinuxAppInstall.read().kind.rawValue) · gtk "
        + "\(gtk_get_major_version()).\(gtk_get_minor_version()) · adw "
        + "\(adw_get_major_version()).\(adw_get_minor_version())")

/// Clean's model asks say their ending in the log beside the rest of the diagnostics: an ask that
/// never landed leaves no trace of its own, and a bug report wants to say why a reply kept words.
CleanDesk.shared.onOutcome = { AppLog.write(.session, $0) }
PictureDirector.shared.onOutcome = { AppLog.write(.session, $0) }

/// The window is built inside `activate`, never before it: GTK widgets cannot be constructed
/// until the toolkit has initialised, and one made at top level segfaults inside `gtk_box_new`
/// before the app has run a line of its own.
nonisolated(unsafe) var mainWindow: MainWindow?
let handlesOpen = GApplicationFlags(rawValue: 1 << 2)
nonisolated(unsafe) let app = adw_application_new(DesktopIntegration.appID, handlesOpen)!
tailscode_tip_watch_windows(
    Localized.text("Minimize"), Localized.text("Maximize"), Localized.text("Restore"),
    Localized.text("Close"))
KeyLayer.shared.install()

/// A pairing link this launch was started with, or one that arrived before the window existed.
/// It waits here until `activate` has built the window, and is read once.
nonisolated(unsafe) var pendingConnectLink: String? = {
    if case .link(let text) = LaunchLink.request(arguments: Arguments.all) { return text }
    return nil
}()

/// A second launch is a request to see the window that already exists, not to build another one.
/// This app is single-instance on the session bus, so every later launch — a `.desktop` click, a
/// terminal, an agent checking a change — remote-activates the running process and lands here.
/// Building a fresh `MainWindow` each time stacked a whole second app inside the one process —
/// sidebar, tiling tree, terminal, polling timers, every session's stream — and let go of none of
/// it, so the window count and the memory both only ever went up.
/// Whether this launch is a question rather than a visit. A summon that arrives before the app is
/// standing opens the window and the composer on top of it; one that arrives after is carried to
/// the process that already exists as an action rather than as a second app.
nonisolated(unsafe) var wantsAsk = Arguments.contains("--ask")

Gtk.connect(UnsafeMutableRawPointer(app), "activate") {
    tailscode_export_display_env()
    if let existing = mainWindow {
        existing.raise()
    } else {
        ResourceGuard.apply()
        let window = MainWindow()
        mainWindow = window
        window.present(in: app, showing: !BackgroundAgent.startsHidden && !wantsAsk)
        BackgroundAgent.hold()
        DeskSense.start()
        Summon.shared.start { mainWindow?.summonQuickAsk() }
        KRunnerCommits.serve(on: app)
        Gtk.after(1500) { Gtk.onMain { mainWindow?.prepareQuickAsk() } }
        Gtk.after(20_000) { FormerSpeechModel.retire() }
    }
    if wantsAsk {
        wantsAsk = false
        mainWindow?.summonQuickAsk()
    }
    if let link = pendingConnectLink {
        pendingConnectLink = nil
        mainWindow?.openConnectLink(link)
    }
}

/// A link reaches a window that may not exist yet: a desktop starting the app to open it builds
/// the window first, and the link waits for it.
func deliverConnectLink(_ link: String) {
    if mainWindow == nil {
        pendingConnectLink = link
        g_application_activate(ptr(app))
    } else {
        mainWindow?.openConnectLink(link)
    }
}

AppActions.installConnectLink(on: UnsafeMutableRawPointer(app), handle: deliverConnectLink)
AppActions.installOpen(on: UnsafeMutableRawPointer(app), handle: deliverConnectLink)

/// The one thing this app can be asked to do from outside its own window. GApplication proxies an
/// action to the instance that already holds the session bus name, which is what lets a chord bound
/// anywhere on the desktop reach the running app instead of starting a second one.
AppActions.installAsk(on: UnsafeMutableRawPointer(app)) {
    if mainWindow == nil {
        g_application_activate(ptr(app))
    }
    mainWindow?.summonQuickAsk()
}

/// A login entry that finds the app already standing is not a second copy and has no window to
/// raise: it has done its job already, and the process that holds the name keeps holding it.
if BackgroundAgent.startsHidden, !wantsAsk {
    var registerError: UnsafeMutablePointer<GError>?
    g_application_register(ptr(app), nil, &registerError)
    if let registerError { g_error_free(registerError) }
    if g_application_get_is_remote(ptr(app)) != 0 {
        exit(0)
    }
}

/// A `--ask` that finds the name already taken hands the request over and gets out of the way.
/// Registering here rather than inside `run` is what makes that answerable at all: `is_remote` has
/// no meaning until the application has tried for the name.
if wantsAsk {
    var registerError: UnsafeMutablePointer<GError>?
    g_application_register(ptr(app), nil, &registerError)
    if let registerError { g_error_free(registerError) }
    if g_application_get_is_remote(ptr(app)) != 0 {
        g_action_group_activate_action(op(UnsafeMutableRawPointer(app)), "ask", nil)
        if let connection = g_application_get_dbus_connection(ptr(app)) {
            g_dbus_connection_flush_sync(connection, nil, nil)
        }
        exit(0)
    }
}

/// A link given on the command line to a process that is already running goes to it and the new
/// process leaves, the way `--ask` does; one that finds the name free keeps the link for its own
/// window.
if let link = pendingConnectLink {
    var registerError: UnsafeMutablePointer<GError>?
    g_application_register(ptr(app), nil, &registerError)
    if let registerError { g_error_free(registerError) }
    if g_application_get_is_remote(ptr(app)) != 0 {
        AppActions.sendConnectLink(link, on: UnsafeMutableRawPointer(app))
        if let connection = g_application_get_dbus_connection(ptr(app)) {
            g_dbus_connection_flush_sync(connection, nil, nil)
        }
        exit(0)
    }
}

/// Whatever the last window did not get to write. `close-request` covers the ordinary quit while
/// the composers still exist to be read; this is the backstop for every other way the loop ends,
/// and it touches no widget because by here there may be none left.
Gtk.connect(UnsafeMutableRawPointer(app), "shutdown") {
    Gtk.markQuitting()
    DeskSense.leave()
    Notifier.shared.leave()
    OwnModelDesk.shared.close()
    mainWindow?.tearDown()
    DraftStore.flush()
    SettingsFile.flush()
    SessionListCache.flushEnqueuedSave()
    Seatbelts.shared.exitClean()
}

tailscode_on_terminate(
    { _ in
        if let window = mainWindow {
            window.quitCleanly()
        } else {
            g_application_quit(ptr(app))
        }
    }, nil)

Trace.stamp("gtk run")
let status = g_application_run(ptr(app), 0, nil)
g_object_unref(app)
exit(status)
