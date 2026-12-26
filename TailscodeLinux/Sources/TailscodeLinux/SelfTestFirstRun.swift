import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// What first run promises on this desk that Core cannot prove: that the desktop entry
    /// declares the `tailscode://` scheme and takes a URL, that the launch arguments a desktop
    /// hands over reach the link handler, and that the window draws each state of the plan —
    /// the question, the install command without a password for tailscode-server, the machine
    /// that was found, the signed-out Claude — with nothing in it the plan did not say.
    static func checkFirstRun() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("first run: \(label)") }
            checks += 1
        }

        let entry = DesktopIntegration.entryText(exec: "/usr/bin/tailscode")
        try expect(entry.contains("MimeType=x-scheme-handler/tailscode;"), "the entry declares the scheme")
        try expect(entry.contains("Exec=/usr/bin/tailscode %u"), "the entry takes a URL")

        let link = "tailscode://connect?v=1&host=studio.tail1.ts.net&port=4098&agent=claude"
        try expect(
            LaunchLink.request(arguments: ["tailscode", link]) == .link(link),
            "a bare link argument reaches the handler")
        try expect(
            LaunchLink.request(arguments: ["tailscode", "--connect", link]) == .link(link),
            "--connect with a link reaches the handler")
        try expect(
            LaunchLink.isHeadlessConnect(arguments: ["tailscode", "--connect", "100.64.0.9"]),
            "--connect with an address stays headless")

        guard gtk_init_check() != 0 else { return checks }
        try checkFirstRunWindow(expect)
        return checks
    }

    private static func checkFirstRunWindow(_ expect: (Bool, String) throws -> Void) throws {
        var state = FirstRunState(platform: .linux)
        state.tailscale = .up(address: "100.101.102.103")
        let dialog = FirstRunDialog.forTesting(mode: .firstRun)

        dialog.applyForTesting(FirstRunPlan.make(state))
        var texts = dialog.renderedTexts()
        try expect(texts.contains("Run this on your machine"), "a stranger opens on the one command")
        try expect(
            texts.contains { $0.hasPrefix("curl -fsSL") && !$0.contains("PASSWORD") },
            "which is the one server's and carries no password: \(texts)")
        try expect(
            ["Claude Code", "opencode", "Oh My Pi"].allSatisfy { texts.contains($0) },
            "the agents it serves are named beside it: \(texts)")
        try expect(!texts.contains { $0.hasSuffix("?") }, "and nobody is asked which they run: \(texts)")
        try expect(texts.contains("Open or paste a link"), "the way to paste a link is drawn under it")
        try expect(
            !texts.contains("I don't have a machine set up yet"),
            "the install is the row itself, not a way beside it")
        try expect(!texts.contains { $0.hasPrefix("Scan the code") }, "a desktop draws no scanner")
        try expect(texts.contains("100.101.102.103"), "Tailscale is proven by its address")
        try expect(texts.contains("Waiting"), "the install waits for the machine")
        try expect(!dialog.isShowingPassword(), "no password field before one is asked for")

        state.alreadySetUp = true
        state.way = state.home
        dialog.applyForTesting(FirstRunPlan.make(state))
        texts = dialog.renderedTexts()
        try expect(
            !texts.contains("Run this on your machine"),
            "a person whose machine is set up is shown the ways in, not the command")
        try expect(texts.contains("I don't have a machine set up yet"), "and still has the install as a way")

        state = FirstRunState(platform: .linux)
        state.tailscale = .up(address: "100.101.102.103")
        state.way = .link
        state.link = ConnectLinkPlan.make(
            link: PairingLink(host: "studio.tail1.ts.net", port: 4098, agent: .claude, name: "Studio")!,
            profiles: [])
        state.machine = .found(
            FirstRunState.Found(
                agent: .claudeCode, version: "1.14.0",
                url: URL(string: "http://studio.tail1.ts.net:4098")!, label: "Studio"))
        dialog.applyForTesting(FirstRunPlan.make(state))
        texts = dialog.renderedTexts()
        try expect(texts.contains("tailscode-server 1.14.0"), "the machine that answered is named")
        try expect(texts.contains("Connect to Studio"), "the one press is Connect to the machine")
        try expect(texts.contains("Add Studio"), "the link says what it would add")
        try expect(!dialog.isShowingPassword(), "no password field for a machine that wants none")

        state.connection = .saved(name: "Studio")
        state.claude = .signedOut
        dialog.applyForTesting(FirstRunPlan.make(state))
        texts = dialog.renderedTexts()
        try expect(
            texts.filter { $0 == "Sign in to Claude" }.count >= 1,
            "a signed-out Claude opens the sign-in inside first run")
        try expect(texts.contains("Signed out"), "and the row says so")
        try expect(
            texts.filter { $0 == "Sign in to Claude" }.count == 1,
            "and the sign-in is pressed in one place")
        try checkAgentsOfAMachine(dialog, expect)
        try checkFirstRunStates(expect)
    }

    private static func checkAgentsOfAMachine(
        _ dialog: FirstRunDialog, _ expect: (Bool, String) throws -> Void
    ) throws {
        func drawn(_ name: String) throws -> [String] {
            guard let state = FirstRunFixtures.state(named: name, platform: .linux) else {
                throw SelfTestFailure("first run: no state \(name)")
            }
            dialog.applyForTesting(FirstRunPlan.make(state))
            return dialog.renderedTexts()
        }
        var texts = try drawn("connected-agents")
        try expect(
            ["opencode", "Oh My Pi"].allSatisfy { texts.contains($0) },
            "a connected machine lists the agents it runs beside Claude Code: \(texts)")
        texts = try drawn("adding-agents")
        try expect(texts.contains("Adding…"), "an agent being added says so: \(texts)")
        try expect(!texts.contains("Sign in to Claude"), "a machine without Claude Code is not asked to sign in")
        texts = try drawn("no-agent")
        try expect(texts.contains("Check again"), "a machine with no agent is asked again: \(texts)")
        try expect(texts.contains("No agent yet"), "and the row says so")
    }

    private static func checkFirstRunStates(_ expect: (Bool, String) throws -> Void) throws {
        func texts(_ dialog: FirstRunDialog, _ name: String) throws -> [String] {
            guard let state = FirstRunFixtures.state(named: name, platform: .linux) else {
                throw SelfTestFailure("first run: no state \(name)")
            }
            dialog.applyForTesting(FirstRunPlan.make(state))
            return dialog.renderedTexts()
        }
        let dialog = FirstRunDialog.forTesting(mode: .firstRun)
        for name in FirstRunFixtures.names {
            try expect(!(try texts(dialog, name)).isEmpty, "\(name) draws words")
        }

        var drawn = try texts(dialog, "link-offered")
        try expect(drawn.contains("Use the link you copied"), "a copied link is offered")
        try expect(
            drawn.contains("Studio · studio.tail1234.ts.net:4098"), "by the machine's name and place")

        drawn = try texts(dialog, "link-pasted")
        try expect(drawn.contains("Connect to Studio"), "a link in play is connected to by name")
        try expect(!drawn.contains("Use the link you copied"), "and is not offered again")

        drawn = try texts(dialog, "tailscale-down")
        try expect(drawn.contains(TailscaleReading.daemonDown.title), "Tailscale not running is the pill")
        try expect(
            drawn.contains(TailscaleReading.daemonDown.actionTitle ?? ""), "and its own remedy is a button")

        drawn = try texts(dialog, "failed:refused")
        try expect(
            drawn.contains { $0.hasPrefix("Nothing is listening on ") && $0.contains("studio") },
            "a failure names the machine")
        try expect(drawn.contains("Try again"), "and offers the one tap that fixes it")

        drawn = try texts(dialog, "failed:off-tailnet")
        try expect(drawn.contains("Open Tailscale"), "a machine off the tailnet opens Tailscale")

        let adding = FirstRunDialog.forTesting(mode: .addition)
        drawn = try texts(adding, "machine-known+add")
        try expect(!drawn.contains("Try the demo"), "adding offers no demo")
        try expect(!drawn.contains { $0.hasPrefix("Tailscale on this") }, "adding never claims Tailscale is missing")
        try expect(drawn.contains("Not now"), "adding is dismissed with Not now")

        try checkWelcome(expect)
    }

    private static func checkWelcome(_ expect: (Bool, String) throws -> Void) throws {
        func shown(_ name: String) throws -> [String] {
            guard let state = FirstRunFixtures.state(named: name, platform: .linux) else {
                throw SelfTestFailure("first run: no state \(name)")
            }
            let view = ChatPane.welcomeView(EmptyWelcome.make(state)) { _ in }
            var texts: [String] = []
            FirstRunDialog.collect(from: view, into: &texts)
            return texts
        }
        var drawn = try shown("installing")
        try expect(drawn.contains("Welcome to Tailscode"), "an empty pane draws the welcome")
        try expect(
            drawn.filter { ["Set up a machine", "Paste a link", "Try the demo"].contains($0) }
                == ["Set up a machine", "Paste a link", "Try the demo"],
            "with a machine first, then a link, then the demo")
        try expect(
            drawn.filter { name in AppTheme.all.contains { $0.name == name } } == ["Far Reach", "Cloud Nine"],
            "and offers the two places as looks and no other theme")
        try expect(
            drawn.contains { $0.hasPrefix(ThemeShelf.places.reason ?? "-") }, "saying why these two")
        try checkAvatars({ try shown("installing") }, expect)
        drawn = try shown("tailscale-down")
        try expect(
            drawn.contains(TailscaleReading.daemonDown.actionTitle ?? ""),
            "Tailscale down leads with Tailscale's own remedy")
        drawn = try shown("signed-out")
        try expect(
            drawn.filter { $0 == "Sign in to Claude" }.count == 1,
            "a signed-out Claude is the one thing offered")
    }

    /// The table of avatars has the app's own cast and every pack, and the check stands at the one that is worn.
    private static func checkAvatars(_ shown: () throws -> [String], _ expect: (Bool, String) throws -> Void) throws {
        defer { MarkLookStore.pose(nil) }
        let sets = ["Original Cast"] + AvatarPack.allCases.map(\.title)
        for (place, pack) in ([nil] + AvatarPack.allCases.map(Optional.some)).enumerated() {
            var looks = MarkLooks.automatic
            looks.pack = pack
            MarkLookStore.pose(looks)
            let drawn = try shown()
            try expect(drawn.filter(sets.contains) == sets, "the welcome offers every set of avatars: \(drawn)")
            let checks = drawn.filter { ["●", "○"].contains($0) }
            try expect(checks.firstIndex(of: "●") == place && checks.count == sets.count, "\(sets[place]) is checked while it is worn")
        }
    }
}
