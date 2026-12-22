import AppKit
import TailscodeCore

/// First run on the Mac, drawn: every state `FirstRunFixtures` can put on screen goes through the
/// real window and the real welcome, and the words, the one primary, Return and Escape are read
/// back from what was drawn. What the plan says is Core's to prove; this proves the Mac draws it.
@MainActor
enum FirstRunChecks {
    static func run() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("first run: \(label)") }
            checks += 1
        }
        let first = try drawn("installing")
        let adding = try drawn("machine-known+add")
        defer {
            first.closeFixture()
            adding.closeFixture()
        }
        try everyStateDraws(first, adding, expect)
        try states(first, expect)
        try addition(adding, expect)
        try welcome(expect)
        try welcomeInItsPane(expect)
        try pane(expect)
        return checks
    }

    private typealias Expect = (Bool, String) throws -> Void

    private static func drawn(_ name: String) throws -> FirstRunWindow {
        guard let window = FirstRunWindow.presentFixture(named: name, ordersFront: false) else {
            throw SelfTestFailure("first run: no state \(name)")
        }
        return window
    }

    private static func everyStateDraws(
        _ first: FirstRunWindow, _ adding: FirstRunWindow, _ expect: Expect
    ) throws {
        for name in FirstRunFixtures.names + FirstRunFixtures.names.map({ $0 + "+add" }) {
            let window = name.hasSuffix("+add") ? adding : first
            try expect(window.redraw(fixtureNamed: name), "\(name) is a state of its window")
            try expect(!window.drawnTexts.isEmpty, "\(name) draws words")
            SelfTest.picture(window.png, named: "first-run-" + name)
            try expect(window.escapeButtons.count == 1, "\(name) has one Escape: \(window.escapeButtons)")
            if let primary = window.returnButton {
                try expect(!primary.title.isEmpty, "\(name) names its primary action")
            }
        }
    }

    private static func states(_ window: FirstRunWindow, _ expect: Expect) throws {
        func show(_ name: String) throws {
            try expect(window.redraw(fixtureNamed: name), "\(name) is a state")
        }
        try show("installing")
        var texts = window.drawnTexts
        try expect(texts.contains("Tailscale on this Mac"), "the Tailscale row is first run's")
        try expect(texts.contains("Run this on your machine"), "a stranger opens on the one command")
        try expect(
            texts.contains(BridgeInstall.installCommand), "which is the one server's, with no password in it: \(texts)")
        try expect(
            ["Claude Code", "opencode", "Oh My Pi"].allSatisfy { texts.contains($0) },
            "the agents it serves are named beside it: \(texts)")
        try expect(!texts.contains { $0.hasSuffix("?") }, "and nobody is asked which they run: \(texts)")
        try expect(texts.contains("Open or paste a link"), "the link way is offered under it")
        try expect(
            !texts.contains("I don't have a machine set up yet"),
            "the install is the row itself, not a way beside it")
        try expect(texts.contains("Try the demo"), "first run keeps the demo one press away")
        try expect(window.returnButton == nil, "a Mac has no code to scan, so nothing is primary while it waits")
        try expect(window.escapeButtons == ["Later"], "Escape is Later")
        try expect(window.windowTitle == "Welcome", "first run is a welcome")

        try show("machine-known")
        texts = window.drawnTexts
        try expect(
            !texts.contains("Run this on your machine"),
            "a person whose machine is set up is shown the ways in, not the command")
        try expect(texts.contains("I don't have a machine set up yet"), "and still has the install as a way")

        try show("tailscale-down")
        texts = window.drawnTexts
        try expect(texts.contains(TailscaleReading.daemonDown.title), "Tailscale not running is the pill")
        try expect(
            texts.filter { $0 == TailscaleReading.daemonDown.detail }.count == 1,
            "and its own remedy is drawn once")

        try show("link-offered")
        texts = window.drawnTexts
        try expect(texts.contains("Use the link you copied"), "a copied link is offered")
        try expect(
            texts.contains("Studio · studio.tail1234.ts.net:4098"), "by the machine's name and place")
        try expect(!texts.contains { $0.contains("key") && $0.contains("tailscode://") }, "never as the link")

        try show("link-pasted")
        texts = window.drawnTexts
        try expect(window.returnButton?.title == "Connect to Studio", "Return connects to the machine")
        try expect(window.returnButton?.isEnabled == true, "and can be pressed")
        try expect(texts.contains("Add Studio"), "the link says what it would add")
        try expect(!texts.contains("Use the link you copied"), "a link in play is not offered again")

        try show("probing")
        try expect(window.drawnTexts.contains("Looking for Studio…"), "a probe says whom it is asking")
        try expect(window.returnButton?.isEnabled == false, "and Connect waits for the answer")

        try show("failed:refused")
        texts = window.drawnTexts
        try expect(
            texts.contains { $0.hasPrefix("Nothing is listening on ") && $0.contains("studio") },
            "a failure names the machine: \(texts)")
        try expect(texts.contains("Try again"), "and offers the one tap that fixes it")

        try show("failed:off-tailnet")
        try expect(window.drawnTexts.contains("Open Tailscale"), "a machine off the tailnet opens Tailscale")

        try show("signed-out")
        texts = window.drawnTexts
        try expect(window.returnButton?.title == "Sign in to Claude", "a signed-out Claude is the primary")
        try expect(window.escapeButtons == ["Later"], "and Escape is Later, not a closed window")
        try expect(!texts.contains("Not now"), "Not now is not offered beside Later")
        try expect(texts.filter { $0 == "Sign in to Claude" }.count == 1, "the sign-in is pressed in one place")

        try show("connected")
        try expect(window.returnButton == nil, "a connected machine has nothing left to press")

        try show("connected-agents")
        texts = window.drawnTexts
        try expect(
            ["opencode", "Oh My Pi"].allSatisfy { texts.contains($0) },
            "a connected machine lists the agents it runs beside Claude Code: \(texts)")
        try expect(!texts.contains("Open…"), "and they are read there, not pressed")

        try show("adding-agents")
        texts = window.drawnTexts
        try expect(texts.contains("Adding…"), "an agent being added says so: \(texts)")
        try expect(window.returnButton?.isEnabled == false, "and nothing is pressed while it is")
        try expect(!texts.contains("Sign in to Claude"), "a machine without Claude Code is not asked to sign in")

        try show("no-agent")
        texts = window.drawnTexts
        try expect(window.returnButton?.title == "Check again", "a machine with no agent is asked again: \(texts)")
        try expect(window.escapeButtons == ["Later"], "and Escape is Later")
    }

    private static func addition(_ window: FirstRunWindow, _ expect: Expect) throws {
        try expect(window.redraw(fixtureNamed: "machine-known+add"), "adding is a state")
        let texts = window.drawnTexts
        try expect(window.windowTitle == "Add a machine", "adding is named")
        try expect(!texts.contains("Try the demo"), "adding offers no demo")
        try expect(!texts.contains { $0.hasPrefix("Tailscale on this") }, "adding never claims Tailscale is missing")
        try expect(window.escapeButtons == ["Not now"], "and Escape is Not now")
    }

    private static func welcome(_ expect: Expect) throws {
        let view = EmptyWelcomeView()
        var answered: [EmptyWelcome.Intent] = []
        view.onAction = { answered.append($0) }
        func press(_ title: String) {
            func find(_ candidate: NSView) -> NSButton? {
                if let button = candidate as? NSButton, button.title == title { return button }
                return candidate.subviews.lazy.compactMap(find).first
            }
            find(view)?.performClick(nil)
        }

        let ready = EmptyWelcome.make(try welcomeState("installing"))
        view.show(ready)
        try expect(
            view.buttonTitles == ["Set up a machine", "Paste a link", "Try the demo"],
            "the welcome offers a machine first, then a link, then the demo: \(view.buttonTitles)")
        press("Paste a link")
        press("Set up a machine")
        press("Try the demo")
        try expect(answered == [.pasteLink, .setUpMachine, .tryDemo], "each button answers its intent")
        try expect(!ready.agents.isEmpty, "and names the agents a machine's one server runs")
        try expect(
            view.look?.choiceTitles == ["Outer Rim", "Cloud Nine"],
            "the looks it offers are the two places: \(view.look?.choiceTitles ?? [])")

        view.show(EmptyWelcome.make(try welcomeState("tailscale-down")))
        let down = TailscaleReading.daemonDown
        try expect(
            view.buttonTitles.first == down.actionTitle, "Tailscale down leads with Tailscale's own remedy")
        try expect(view.buttonTitles.contains("Set up a machine"), "and still offers the machine")

        view.show(EmptyWelcome.make(try welcomeState("signed-out")))
        try expect(view.buttonTitles == ["Sign in to Claude"], "a signed-out Claude is the one thing offered")
    }

    /// A pane with room shows the whole welcome in its middle; a short one keeps it between the
    /// title bar and the foot, and scrolls the rest.
    private static func welcomeInItsPane(_ expect: Expect) throws {
        for (height, cut) in [(900.0, false), (380.0, true)] {
            let pane = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: height))
            let foot = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 30))
            let view = EmptyWelcomeView()
            view.show(EmptyWelcome.make(try welcomeState("tailscale-down")))
            view.isHidden = false
            pane.addSubview(foot)
            pane.addSubview(view)
            NSLayoutConstraint.activate(view.stand(in: pane, above: foot))
            pane.layoutSubtreeIfNeeded()
            try expect(view.isCut == cut, "a pane \(Int(height)) high \(cut ? "scrolls" : "shows all of") the welcome")
            try expect(
                view.frame.minY >= foot.frame.maxY && view.frame.maxY <= height,
                "and holds it between its edges: \(view.frame)")
        }
    }

    private static func welcomeState(_ name: String) throws -> FirstRunState {
        guard let state = FirstRunFixtures.state(named: name, platform: .mac) else {
            throw SelfTestFailure("first run: no state \(name)")
        }
        return state
    }

    private static func pane(_ expect: Expect) throws {
        let pane = TranscriptViewController()
        _ = pane.view
        try expect(pane.shownWelcome == nil, "a pane starts without a welcome")
        pane.showWelcome(EmptyWelcome.make(try welcomeState("installing"))) { _ in }
        try expect(pane.shownWelcome?.primary?.title == "Set up a machine", "an empty pane draws the welcome")
        pane.view.frame = NSRect(x: 0, y: 0, width: 900, height: 640)
        pane.view.layoutSubtreeIfNeeded()
        SelfTest.picture(MacShot.png(of: pane.view, over: .windowBackgroundColor), named: "welcome")
        try expect(!pane.welcomeButtonTitles.isEmpty, "with its buttons")
        pane.clearWelcome()
        try expect(pane.shownWelcome == nil, "and it goes away when a server is saved")

        var chooser = PaneChooser(servers: [], entries: [])
        chooser.offersPreview = false
        pane.showChooser(chooser)
        pane.showWelcome(EmptyWelcome.make(try welcomeState("installing"))) { _ in }
        try expect(pane.shownWelcome == nil, "a pane that is asking which server keeps its question")
        pane.shutdownPane()
    }
}
