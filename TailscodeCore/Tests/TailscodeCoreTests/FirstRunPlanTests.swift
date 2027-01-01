import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private func state(
    _ platform: FirstRunPlatform = .iPhone, tailscale: TailscaleReading? = .up(address: "100.101.102.103")
) -> FirstRunState {
    var state = FirstRunState(platform: platform)
    state.tailscale = tailscale
    return state
}

private func found(_ agent: AgentType = .claudeCode) -> FirstRunState.Found {
    FirstRunState.Found(
        agent: agent, version: "1.14.0", url: URL(string: "http://studio.tail1234.ts.net:4098")!,
        label: "Studio")
}

private func ways(in row: FirstRunPlan.Row) -> [FirstRunPlan.Way] {
    row.blocks.compactMap { block -> [FirstRunPlan.Way]? in
        if case .ways(let ways) = block { return ways }
        return nil
    }.first ?? []
}

private func shortcuts(in row: FirstRunPlan.Row) -> [FirstRunPlan.Way] {
    row.blocks.compactMap { if case .shortcuts(let ways) = $0 { ways } else { nil } }.first ?? []
}

private func card(in row: FirstRunPlan.Row) -> FirstRunPlan.CommandCard? {
    row.blocks.compactMap { if case .command(let card) = $0 { card } else { nil } }.first
}

@Suite("First run plan")
struct FirstRunPlanTests {
    @Test("the rows are Tailscale, the machine, then connected, in that order, on every client")
    func orderedRows() {
        for platform in FirstRunPlatform.allCases {
            var store = state(platform)
            store.connection = .saving
            let plan = FirstRunPlan.make(store)
            #expect(plan.rows.map(\.id) == [.tailscale, .machine, .connected])
            #expect(plan.rows.map(\.number) == [1, 2, 3])
        }
    }

    @Test("a phone counts two steps until something is being connected, and a desktop shows where it ends")
    func twoStepsOnAPhone() {
        for platform in [FirstRunPlatform.iPhone, .iPad] {
            #expect(FirstRunPlan.make(state(platform)).rows.map(\.id) == [.tailscale, .machine])
            #expect(FirstRunPlan.make(state(platform)).headline == "Connect your computer")
        }
        for platform in [FirstRunPlatform.mac, .linux] {
            #expect(FirstRunPlan.make(state(platform)).rows.map(\.id) == [.tailscale, .machine, .connected])
            #expect(FirstRunPlan.make(state(platform)).headline == nil)
        }
    }

    @Test("with Tailscale missing a phone shows that step alone, until the person goes on to the computer")
    func oneStepAtATime() throws {
        for reading in [TailscaleReading.notInstalled, .daemonDown, .loggedOut] {
            var store = state(.iPhone, tailscale: reading)
            store.listens = true
            let closed = try #require(FirstRunPlan.make(store).row(.machine))
            #expect(closed.glyph == .waiting)
            #expect(closed.blocks == [.ahead("Start on the computer now")])
            #expect(FirstRunPlan.make(store).primary?.intent == .openTailscale)
            store.looksAhead = true
            let open = FirstRunPlan.make(store)
            let row = try #require(open.row(.machine))
            #expect(card(in: row)?.place?.address == SetupHandoff.pageAddress)
            #expect(card(in: row)?.sendTitle == SetupHandoff.action)
            #expect(!row.blocks.contains { if case .listening = $0 { true } else { false } })
            #expect(open.primary?.intent == .openTailscale)
        }
        for platform in [FirstRunPlatform.mac, .linux] {
            let row = try #require(FirstRunPlan.make(state(platform, tailscale: .daemonDown)).row(.machine))
            #expect(!row.blocks.contains { if case .ahead = $0 { true } else { false } })
        }
    }

    @Test("Tailscale that is not on the phone is fetched, and one that is off is opened")
    func getsOrOpensTailscale() {
        let missing = FirstRunPlan.make(state(.iPhone, tailscale: .notInstalled))
        #expect(missing.primary?.title == "Get Tailscale")
        #expect(missing.rows[0].detail?.contains("free app") == true)
        let off = FirstRunPlan.make(state(.iPhone, tailscale: .daemonDown))
        #expect(off.primary?.title == "Open Tailscale")
        #expect(off.rows[0].detail?.contains("free app") == false)
    }

    @Test("a phone that hears computers call sends the page as its one press, and keeps the other ways small")
    func listeningPhone() throws {
        for platform in [FirstRunPlatform.iPhone, .iPad] {
            var store = state(platform)
            store.listens = true
            let plan = FirstRunPlan.make(store)
            #expect(plan.primary?.intent == .send)
            #expect(plan.primary?.title == SetupHandoff.action)
            let row = try #require(plan.row(.machine))
            #expect(row.pill == nil)
            #expect(row.blocks.contains { if case .listening = $0 { true } else { false } })
            #expect(!row.blocks.contains { if case .waiting = $0 { true } else { false } })
            #expect(card(in: row)?.sendTitle == nil)
            #expect(ways(in: row).isEmpty)
            #expect(shortcuts(in: row).map(\.kind) == [.scan, .known])
            #expect(row.blocks.contains { if case .reminder = $0 { true } else { false } })
        }
    }

    @Test("adding another machine is called too, without the reminder a stranger gets")
    func listeningAddition() throws {
        var store = FirstRunState(platform: .iPhone, mode: .addition)
        store.listens = true
        let resting = try #require(FirstRunPlan.make(store).row(.machine))
        #expect(resting.blocks.contains { if case .listening = $0 { true } else { false } })
        store.way = .install
        let plan = FirstRunPlan.make(store)
        let row = try #require(plan.row(.machine))
        #expect(plan.primary?.intent == .send)
        #expect(shortcuts(in: row).map(\.kind) == [.scan, .link])
        #expect(!row.blocks.contains { if case .reminder = $0 { true } else { false } })
    }

    @Test("a computer that called is named with one press, and says how it got there")
    func calledMachine() throws {
        var store = try #require(FirstRunFixtures.state(named: "called", platform: .iPhone))
        let plan = FirstRunPlan.make(store)
        let row = try #require(plan.row(.machine))
        #expect(row.pill == "Ready")
        #expect(
            row.blocks == [
                .arrival(FirstRunPlan.Arrival(name: "Studio", detail: "It found this iPhone by itself."))
            ])
        #expect(plan.primary?.title == "Connect to Studio")
        store.wasCalled = false
        let scanned = try #require(FirstRunPlan.make(store).row(.machine))
        #expect(
            scanned.blocks == [.arrival(FirstRunPlan.Arrival(name: "Studio", detail: FirstRunFixtures.host))])
    }

    @Test("a reminder that is set says when, and can be taken back")
    func reminder() throws {
        var store = state()
        store.listens = true
        store.reminder = Date(timeIntervalSinceNow: 3600)
        let row = try #require(FirstRunPlan.make(store).row(.machine))
        let set = try #require(row.blocks.compactMap { if case .reminder(let reminder) = $0 { reminder } else { nil } }.first)
        #expect(set.title.hasPrefix("Reminder: "))
        #expect(set.cancelTitle != nil)
    }

    @Test("the page over the steps says how far the walk has come")
    func headlineFollowsTheWalk() throws {
        let expected = [
            "listening": "Connect your computer", "called": "Found your computer",
            "called-probing": "Connect your computer", "called-failed": "Connect your computer",
            "signed-out": "Almost there", "no-agent": "Almost there", "connected": "You're connected",
        ]
        for (name, headline) in expected {
            let store = try #require(FirstRunFixtures.state(named: name, platform: .iPhone))
            #expect(FirstRunPlan.make(store).headline == headline, "\(name)")
        }
    }

    @Test("a computer that arrived is turned down by name of what it is, and a way in is left with Back")
    func wordsOfTheWayBack() throws {
        let called = try #require(FirstRunFixtures.state(named: "called", platform: .iPhone))
        #expect(FirstRunPlan.make(called).back == "Not this one")
        let desktop = try #require(FirstRunFixtures.state(named: "link-pasted", platform: .linux))
        #expect(FirstRunPlan.make(desktop).back == "Back")
    }

    @Test("a computer that did not answer is asked again from the page's one press, and from nowhere else")
    func retryIsTheOnePress() throws {
        for platform in FirstRunPlatform.allCases {
            let store = try #require(FirstRunFixtures.state(named: "failed:no-answer", platform: platform))
            let plan = FirstRunPlan.make(store)
            #expect(plan.primary == .init(title: "Try again", intent: .retry, isEnabled: true, isLoading: false))
            let cards = plan.rows.flatMap(\.blocks).compactMap { if case .diagnosis(let card) = $0 { card } else { nil } }
            #expect(cards.count == 1)
            #expect(cards.first?.actionTitle == nil)
            #expect(cards.first?.cause == .noAnswer)
        }
    }

    @Test("every state a phone can be put in by name exists")
    func phoneFixtures() {
        for name in FirstRunFixtures.names + FirstRunFixtures.phoneNames {
            #expect(FirstRunFixtures.state(named: name, platform: .iPhone) != nil, "\(name)")
        }
    }

    @Test("the title of the first row says whose Tailscale it is")
    func titles() {
        let titles = FirstRunPlatform.allCases.map {
            FirstRunPlan.make(state($0)).rows[0].title
        }
        #expect(
            titles == [
                "Tailscale on this iPhone", "Tailscale on this iPad", "Tailscale on this Mac",
                "Tailscale on this computer",
            ])
    }

    @Test("Tailscale is proven by an address, still being read, or not proven")
    func tailscaleRow() throws {
        let up = try #require(FirstRunPlan.make(state(.linux)).row(.tailscale))
        #expect(up.glyph == .proven)
        #expect(up.pill == "100.101.102.103")
        #expect(up.blocks.isEmpty)

        let phone = try #require(FirstRunPlan.make(state()).row(.tailscale))
        #expect(phone.glyph == .proven)
        #expect(phone.pill == "Connected")
        #expect(phone.detail == nil)

        let reading = try #require(FirstRunPlan.make(state(tailscale: nil)).row(.tailscale))
        #expect(reading.glyph == .working)
        #expect(reading.pill == "Checking…")

        let down = try #require(FirstRunPlan.make(state(tailscale: .daemonDown)).row(.tailscale))
        #expect(down.glyph == .attention)
        #expect(down.pill == "Not connected")
        #expect(down.blocks == [.remedy(.daemonDown)])
    }

    @Test("a desktop says which of the four reasons Tailscale is missing, a phone does not guess")
    func tailscaleReasons() throws {
        let linux = try #require(FirstRunPlan.make(state(.linux, tailscale: .loggedOut)).row(.tailscale))
        #expect(linux.pill == "Signed out")
        let phone = try #require(FirstRunPlan.make(state(.iPhone, tailscale: .loggedOut)).row(.tailscale))
        #expect(phone.pill == "Not connected")
    }

    @Test("the Mac that cannot see Tailscale from its sandbox says so rather than failing the row")
    func sandboxedMac() throws {
        let plan = FirstRunPlan.make(state(.mac, tailscale: .sandboxed))
        let row = try #require(plan.row(.tailscale))
        #expect(row.glyph == .current)
        #expect(row.pill == "Cannot see it")
        #expect(row.detail?.contains("sandbox") == true)
        #expect(TailscaleReading.sandboxed.blocksReaching == false)
    }

    @Test("a stranger is asked nothing: the machine row opens on the one command for every agent")
    func opensOnTheCommand() throws {
        for platform in FirstRunPlatform.allCases {
            let store = state(platform)
            #expect(store.way == .install)
            let plan = FirstRunPlan.make(store)
            let row = try #require(plan.row(.machine))
            #expect(
                row.detail
                    == (platform.isPhone
                        ? nil : "A machine is the computer that runs your coding agent, on your Tailscale network."))
            guard case .command(let card) = row.blocks.first else {
                Issue.record("expected the command first on \(platform)")
                return
            }
            #expect(card.command == BridgeInstall.installCommand)
            #expect(card.agents.map(\.name) == (platform.isPhone ? [] : ["Claude Code", "opencode", "Oh My Pi"]))
            #expect((card.place != nil) == platform.isPhone)
            #expect(plan.back == nil)
        }
    }

    @Test("a person who said their machine is set up sees every way in, in order, and is not asked")
    func alreadySetUp() throws {
        var store = state(.iPhone)
        store.alreadySetUp = true
        store.way = store.home
        let row = try #require(FirstRunPlan.make(store).row(.machine))
        #expect(row.blocks.count == 1)
        #expect(ways(in: row).map(\.kind) == [.scan, .link, .install, .tailnet])
        #expect(ways(in: row)[2].title == "It isn't set up yet")
        var desktop = state(.linux)
        desktop.alreadySetUp = true
        desktop.way = desktop.home
        let desktopRow = try #require(FirstRunPlan.make(desktop).row(.machine))
        #expect(ways(in: desktopRow).map(\.kind) == [.link, .install, .tailnet])
    }

    @Test("adding another machine is not a stranger's first run: it rests on the ways in, the install among them")
    func additionRestsOnTheWays() throws {
        for platform in FirstRunPlatform.allCases {
            let store = FirstRunState(platform: platform, mode: .addition)
            #expect(store.way == .choosing)
            let row = try #require(FirstRunPlan.make(store).row(.machine))
            #expect(!row.blocks.contains { if case .command = $0 { true } else { false } })
            #expect(ways(in: row).contains { $0.kind == .install })
        }
    }

    @Test("a client that cannot scan its tailnet does not offer it")
    func noTailnetScan() throws {
        var store = state(.mac)
        store.offersTailnetScan = false
        let row = try #require(FirstRunPlan.make(store).row(.machine))
        #expect(ways(in: row).map(\.kind) == [.link])
        #expect(row.blocks.contains { if case .note = $0 { true } else { false } })
        #expect(row.blocks.contains(.waiting("Waiting for your machine. When the install finishes, paste the link it prints.")))
        store.alreadySetUp = true
        store.way = store.home
        let known = try #require(FirstRunPlan.make(store).row(.machine))
        #expect(ways(in: known).map(\.kind) == [.link, .install])
    }

    @Test("the install shows one command with no password in it, and waits")
    func installCommand() throws {
        let store = state(.iPhone)
        let row = try #require(FirstRunPlan.make(store).row(.machine))
        #expect(row.pill == "Waiting")
        let command = try #require(row.blocks.compactMap { block -> FirstRunPlan.CommandCard? in
            if case .command(let card) = block { return card }
            return nil
        }.first)
        #expect(!command.command.contains("PASSWORD"))
        #expect(command.sendTitle == SetupHandoff.action)
        #expect(command.sharedMessage.contains(SetupHandoff.pageURL))
        #expect(!(command.note ?? "").contains("password"))
        #expect(row.blocks.contains { if case .waiting = $0 { return true } else { return false } })
        #expect(!row.blocks.contains { if case .password = $0 { return true } else { return false } })
    }

    @Test("a client that watches its own tailnet while it waits does not also offer to look")
    func installWaysOnDesktop() throws {
        for platform in [FirstRunPlatform.linux, .mac] {
            var store = state(platform)
            store.way = .install
            let plan = FirstRunPlan.make(store)
            #expect(ways(in: try #require(plan.row(.machine))).map(\.kind) == [.link])
            #expect(plan.primary == nil)
        }
    }

    @Test("a phone waiting on an install holds the scan as its one press, and does not list it twice")
    func phoneScansAsItsOnePress() throws {
        for platform in [FirstRunPlatform.iPhone, .iPad] {
            var phone = state(platform)
            phone.way = .install
            let plan = FirstRunPlan.make(phone)
            #expect(plan.primary?.intent == .scan)
            #expect(plan.primary?.title == "Scan the code")
            #expect(plan.primary?.isEnabled == true)
            #expect(plan.primary?.isLoading == false)
            #expect(ways(in: try #require(plan.row(.machine))).map(\.kind) == [.link, .tailnet])
        }
    }

    @Test("with Tailscale down a phone's one press is still Tailscale, and the scan goes back in the list")
    func phoneInstallWithTailscaleDown() throws {
        var phone = state(.iPhone, tailscale: .daemonDown)
        phone.way = .install
        let plan = FirstRunPlan.make(phone)
        #expect(plan.primary?.intent == .openTailscale)
        phone.looksAhead = true
        let ahead = FirstRunPlan.make(phone)
        #expect(ahead.primary?.intent == .openTailscale)
        #expect(ways(in: try #require(ahead.row(.machine))).map(\.kind) == [.scan, .link, .tailnet])
    }

    @Test("a phone adding another machine scans as its one press too")
    func phoneAdditionScans() {
        var phone = FirstRunState(platform: .iPhone, mode: .addition)
        phone.way = .install
        #expect(FirstRunPlan.make(phone).primary?.intent == .scan)
    }

    @Test("waiting words differ by what the client can watch")
    func waitingWords() {
        #expect(FirstRunReading.waitingForMachine(state(.iPhone)).contains("scan the code"))
        #expect(FirstRunReading.waitingForMachine(state(.linux)).contains("shows up here"))
        var blind = state(.mac)
        blind.offersTailnetScan = false
        #expect(!FirstRunReading.waitingForMachine(blind).contains("shows up here"))
    }

    @Test("a found machine proves its row, names the agent and version, and offers Connect")
    func foundMachine() throws {
        var phone = state()
        phone.machine = .found(found())
        #expect(FirstRunPlan.make(phone).row(.machine)?.pill == "Ready")
        #expect(FirstRunPlan.make(phone).primary?.title == "Connect to Studio")
        var store = state(.linux)
        store.machine = .found(found())
        let plan = FirstRunPlan.make(store)
        let machine = try #require(plan.row(.machine))
        #expect(machine.glyph == .proven)
        #expect(machine.pill == "tailscode-server 1.14.0")
        let connected = try #require(plan.row(.connected))
        #expect(connected.glyph == .current)
        #expect(connected.detail == "Saved nothing yet. Press Connect to add Studio.")
        #expect(plan.primary?.title == "Connect to Studio")
        #expect(plan.primary?.intent == .connect)
        #expect(plan.primary?.isEnabled == true)
    }

    @Test("a machine that wants its password and holds the link's key says so")
    func holdsKey() throws {
        var store = state()
        store.machine = .holdsKey(label: "Studio", agent: .omp, url: URL(string: "http://studio:4099")!)
        let plan = FirstRunPlan.make(store)
        let machine = try #require(plan.row(.machine))
        #expect(machine.pill == "Wants its password")
        #expect(machine.detail?.contains("The link brought it") == true)
        #expect(plan.primary?.isEnabled == true)
    }

    @Test("a probe under way is the working glyph and a disabled button")
    func looking() throws {
        var store = state()
        store.way = .paste
        store.typed = "studio"
        store.machine = .looking(label: "studio")
        let plan = FirstRunPlan.make(store)
        #expect(plan.row(.machine)?.glyph == .working)
        #expect(plan.primary?.isLoading == true)
        #expect(plan.primary?.isEnabled == false)
        #expect(plan.row(.machine)?.blocks.contains(.waiting("Looking for studio…")) == true)
    }

    @Test("a failure is the diagnosis and nothing else about ports")
    func failure() throws {
        let address = HostAddress(url: URL(string: "http://studio:4098")!, portWasInferred: false)
        let diagnosis = try #require(
            ConnectDiagnosis.make(
                outcome: .unreachable(""), address: address, tailnetAddress: "100.1.1.1",
                alternatePort: nil, sentPassword: false, reachability: .refused))
        var store = state()
        store.way = .paste
        store.typed = "studio"
        store.machine = .failed(diagnosis)
        let row = try #require(FirstRunPlan.make(store).row(.machine))
        #expect(row.glyph == .attention)
        #expect(row.blocks.contains(.diagnosis(diagnosis.withoutAction)))
        #expect(!diagnosis.detail.localizedCaseInsensitiveContains("check the port"))
        #expect(diagnosis.detail.contains("studio"))
    }

    @Test("a phone with Tailscale down and nothing chosen gets Open Tailscale as its one press")
    func phoneOpensTailscale() {
        let plan = FirstRunPlan.make(state(.iPhone, tailscale: .daemonDown))
        #expect(plan.primary?.intent == .openTailscale)
        let desktop = FirstRunPlan.make(state(.linux, tailscale: .daemonDown))
        #expect(desktop.primary == nil)
    }

    @Test("a connected machine lists the agents its server runs beside Claude Code, and one being added says so")
    func hostedAgents() throws {
        var store = state()
        store.connection = .saved(name: "Studio")
        store.claude = .signedIn(account: "me@example.com")
        store.hosted = [
            FirstRunState.Hosted(
                agent: MachineAgent(id: "opencode", name: "opencode", source: "found", added: true, state: .ready)),
            FirstRunState.Hosted(
                agent: MachineAgent(id: "omp", name: "Oh My Pi", source: "found", added: false, state: .notAdded),
                isBeingAdded: true),
        ]
        let row = try #require(FirstRunPlan.make(store).row(.connected))
        #expect(row.glyph == .proven)
        guard case .agents(let rows) = row.blocks.first else {
            Issue.record("expected the agents")
            return
        }
        #expect(rows.map(\.title) == ["opencode", "Oh My Pi"])
        #expect(rows.map(\.tone) == [.ready, .working])
        #expect(rows[1].subtitle == "Adding…")
        #expect(rows.allSatisfy { $0.press == nil })
        #expect(rows.map(\.kind) == [.openCode, .omp])
    }

    @Test("an agent Tailscode has a mark for is known by it, and any other wears its initial")
    func rowKinds() {
        let goose = MachineAgent(id: "goose", name: "goose", source: "found", added: true, state: .ready)
        #expect(MachineAgentReading.row(goose, machine: "Studio").kind == nil)
        #expect(ServerLabel.server(.claudeCode) == "tailscode-server")
        #expect(ServerLabel.server(.omp) == "omp-bridge")
        #expect(ServerLabel.server(.openCode) == "opencode")
    }

    @Test("a machine without Claude Code says what it is adding, then what it runs, and never offers Claude's sign-in")
    func withoutClaudeCode() throws {
        var store = state()
        store.connection = .saved(name: "Studio")
        store.claude = .absent
        store.hosted = [
            FirstRunState.Hosted(
                agent: MachineAgent(id: "opencode", name: "opencode", source: "found", added: false, state: .notAdded),
                isBeingAdded: true)
        ]
        var plan = FirstRunPlan.make(store)
        #expect(plan.row(.connected)?.glyph == .working)
        #expect(plan.row(.connected)?.detail == "Connected to Studio. Adding opencode…")
        #expect(plan.primary?.isLoading == true)
        #expect(plan.later == nil)
        store.hosted = [
            FirstRunState.Hosted(
                agent: MachineAgent(id: "opencode", name: "opencode", source: "found", added: true, state: .ready))
        ]
        plan = FirstRunPlan.make(store)
        #expect(plan.row(.connected)?.glyph == .proven)
        #expect(plan.primary == nil)
        #expect(!plan.rows.flatMap(\.blocks).contains { if case .signIn = $0 { true } else { false } })
    }

    @Test("a way that was chosen can be left, and where the row rests has nothing to go back to")
    func back() {
        #expect(FirstRunPlan.make(state()).back == nil)
        var store = state()
        for way in [FirstRunState.Way.paste, .choosing, .link] {
            store.way = way
            #expect(FirstRunPlan.make(store).back == "Back")
        }
        var adding = FirstRunState(platform: .iPhone, mode: .addition)
        #expect(FirstRunPlan.make(adding).back == nil)
        adding.way = .install
        #expect(FirstRunPlan.make(adding).back == "Back")
        store.connection = .saving
        #expect(FirstRunPlan.make(store).back == nil)
    }

    @Test("the way out says Later on a first run and Not now on a question")
    func dismissWords() {
        #expect(FirstRunPlan.make(state()).dismiss == "Later")
        #expect(FirstRunPlan.make(FirstRunState(platform: .linux, mode: .addition)).dismiss == "Not now")
    }

    @Test("the demo is one tap away until a server is being saved")
    func demo() {
        #expect(FirstRunPlan.make(state()).demo?.title == "Try the demo")
        var inDemo = state()
        inDemo.offersDemo = false
        #expect(FirstRunPlan.make(inDemo).demo == nil)
        var saving = state()
        saving.connection = .saving
        #expect(FirstRunPlan.make(saving).demo == nil)
    }

    @Test("connected is proven by a saved server and a Claude that is signed in")
    func connectedSignedIn() throws {
        var store = state()
        store.machine = .found(found())
        store.connection = .saved(name: "Studio")
        store.claude = .signedIn(account: "me@example.com")
        let plan = FirstRunPlan.make(store)
        let row = try #require(plan.row(.connected))
        #expect(row.glyph == .proven)
        #expect(row.detail == "Connected to Studio, signed in to Claude as me@example.com.")
        #expect(plan.primary == nil)
    }

    @Test("a signed-out Claude is read right away and opens the sign-in inside first run")
    func connectedSignedOut() throws {
        var store = state()
        store.machine = .found(found())
        store.connection = .saved(name: "Studio")
        store.claude = .signedOut
        let plan = FirstRunPlan.make(store)
        let row = try #require(plan.row(.connected))
        #expect(row.glyph == .attention)
        #expect(row.blocks.contains { if case .signIn = $0 { return true } else { return false } })
        #expect(plan.primary?.intent == .signIn)
        #expect(plan.primary?.title == "Sign in to Claude")
        #expect(plan.later == "Later")
        #expect(!plan.isFinished)
    }

    @Test("a server that cannot say whether it is signed in is connected, not signed out")
    func cannotSay() throws {
        var store = state()
        store.machine = .found(found(.openCode))
        store.connection = .saved(name: "Studio")
        store.claude = .cannotSay
        let row = try #require(FirstRunPlan.make(store).row(.connected))
        #expect(row.glyph == .proven)
        #expect(row.detail == "Connected to Studio.")
    }

    @Test("an addition has no Tailscale row and no demo, and its button says Add")
    func addition() throws {
        var store = FirstRunState(platform: .iPhone, mode: .addition)
        store.machine = .found(found())
        let plan = FirstRunPlan.make(store)
        #expect(plan.rows.map(\.id) == [.machine, .connected])
        #expect(plan.rows.map(\.number) == [1, 2])
        #expect(plan.demo == nil)
        #expect(plan.primary?.title == "Add Studio")
    }

    @Test("the link card lands with its lines and offers to go on when the host is off the tailnet")
    func linkCard() throws {
        let parsed = try #require(
            PairingLink(host: "192.168.1.20", port: 4098, agent: .claude, name: "Desk"))
        var store = state()
        store.way = .link
        store.link = ConnectLinkPlan.make(link: parsed, profiles: [])
        let row = try #require(FirstRunPlan.make(store).row(.machine))
        guard case .link(let card) = row.blocks.first else {
            Issue.record("expected the link card")
            return
        }
        #expect(card.headline == "Add Desk")
        #expect(card.connectAnywayTitle == "Connect anyway")
        #expect(card.lines.contains { $0.hasPrefix("This address is not on a tailnet") })
        store.offTailnetConfirmed = true
        guard case .link(let after) = FirstRunPlan.make(store).row(.machine)?.blocks.first else { return }
        #expect(after.connectAnywayTitle == nil)
    }

    @Test("the paste field offers a link found on the clipboard and reads what is typed")
    func pasteField() throws {
        var store = state(.linux)
        store.way = .paste
        store.typed = "studio"
        store.clipboard = PairingLink(host: "studio", port: 4098, agent: .claude, name: "Studio")
        let row = try #require(FirstRunPlan.make(store).row(.machine))
        guard case .paste(let paste) = row.blocks.first else {
            Issue.record("expected the paste field")
            return
        }
        #expect(paste.offer == "Add Studio from your clipboard")
        #expect(paste.reading == "→ http://studio:4098")
    }

    @Test("a link that could not be read is told in plain words in the paste field")
    func pasteMessage() throws {
        var store = state()
        store.way = .paste
        store.notice = ConnectLinkReading.rejection(.malformed)
        let row = try #require(FirstRunPlan.make(store).row(.machine))
        guard case .paste(let paste) = row.blocks.first else { return }
        #expect(paste.message?.title == "That link is damaged")
    }

    @Test("the password field appears only once something asked for it")
    func passwordField() throws {
        var store = state()
        store.way = .paste
        store.typed = "studio"
        #expect(!FirstRunPlan.make(store).rows[1].blocks.contains { if case .password = $0 { return true } else { return false } })
        store.passwordShown = true
        store.passwordNote = "note"
        store.password = "typed"
        #expect(
            FirstRunPlan.make(store).rows[1].blocks.contains(
                .password(FirstRunPlan.PasswordField(text: "typed", note: "note"))))
    }
}
