import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// What the chat list promises without a window: a burst of draws asked for in the same
    /// instant is the draw that went first and the one that closes it, the closing draw is the
    /// last request's, a flush spends the promise it overtakes, the interval stretches with the
    /// shed level, and the accent never reaches into a row widget that has no parent to belong to.
    static func checkSidebar() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("sidebar: \(label)") }
            checks += 1
        }

        var coalescer = RenderCoalescer()
        var draws = 0
        var promised: [(token: Int, delay: TimeInterval)] = []
        var now: TimeInterval = 1_000
        var lastAsked = 0
        for request in 0..<200 {
            lastAsked = request
            switch coalescer.request(at: now, interval: 0.1) {
            case .runNow: draws += 1
            case .wait(let delay, let token): promised.append((token, delay))
            case .covered: break
            }
            now += 0.0001
        }
        try expect(draws == 1, "a burst of 200 requests draws once at once (\(draws))")
        try expect(promised.count == 1, "and promises exactly one closing draw")
        now += promised[0].delay
        if coalescer.fire(token: promised[0].token, at: now) { draws += 1 }
        try expect(draws == 2, "the burst costs two draws (\(draws))")
        try expect(lastAsked == 199 && !coalescer.isWaiting, "nothing is left owed after the closing draw")

        let slow = coalescer.request(at: now + 0.01, interval: 1)
        guard case .wait(let delay, _) = slow else { throw SelfTestFailure("sidebar: a stretched interval waits") }
        try expect(delay > 0.9, "a critical window waits about a second (\(delay))")
        try expect(
            SidebarCadence.interval(at: .critical, visible: true)
                > SidebarCadence.interval(at: .calm, visible: true),
            "the interval grows with the shed level")

        guard Gtk.hasDisplay else { return checks }
        let holder = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        let button = gtk_button_new()!
        gtk_widget_add_css_class(button, "session-row")
        gtk_box_append(ptr(holder), button)
        SidebarRow.setFocused(holder, true)
        try expect(
            gtk_widget_has_css_class(button, "row-focused") == 0,
            "a row holder with no parent is left alone")
        let list = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_box_append(ptr(list), holder)
        SidebarRow.setFocused(holder, true)
        try expect(gtk_widget_has_css_class(button, "row-focused") != 0, "a placed row takes the accent")
        SidebarRow.setFocused(holder, false)
        try expect(gtk_widget_has_css_class(button, "row-focused") == 0, "and gives it back")
        checks += try checkRowFit()
        return checks
    }

    /// A chat row narrowed a point at a time gives up whole facts in the one order every client
    /// gives them up — the model before the machine and the agent, those before the project — and
    /// takes each back as it widens, while the title, the age and a pin never go.
    static func checkRowFit() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("sidebar row fit: \(label)") }
            checks += 1
        }
        let entry = SessionEntry(
            profileID: "fit", profileName: "workshop", host: "workshop", backendType: .claudeCode,
            session: AgentSession(
                id: "fit", agentType: .claudeCode, title: "Fit the chat row to a narrow list",
                directory: "/home/demo/dev/acme-api", createdAt: Date(timeIntervalSinceNow: -7200),
                updatedAt: Date(timeIntervalSinceNow: -600), isActive: false, model: "claude-opus-5",
                reasoningEffort: "xhigh"))
        let model = SessionRowModel(
            entry: entry, unreachable: false, unread: false, saved: true, pinned: true, presence: .unobserved,
            observedAt: nil)
        let vocabulary = ChatListVocabulary.full
        let face = SidebarRow.face(
            model, focused: false, marked: false, vocabulary: vocabulary, section: nil, news: nil, preset: .standard)
        let row = SidebarRow.make(
            model, focused: false, vocabulary: vocabulary, preset: .standard, onOpen: {}, onMenu: { _, _, _ in })
        let window = gtk_window_new()!
        gtk_window_set_child(ptr(window), row)
        defer { gtk_window_destroy(ptr(window)) }
        func shown(_ name: String) -> Bool {
            Gtk.descendant(of: row, named: name).map { gtk_widget_get_visible($0) != 0 } ?? false
        }
        let parts = [
            SidebarRow.Words.chip, SidebarRow.Words.origin, SidebarRow.Words.project,
            SidebarRow.Words.mark(.saved),
        ]
        var lastShown: [String: Bool] = [:]
        var goneAt: [String: Double] = [:]
        for width in stride(from: 900.0, through: 80, by: -10) {
            SidebarRow.fit(row, plan: face.plan, listWidth: width)
            try expect(shown(SidebarRow.Words.title), "the title stays at \(Int(width))")
            try expect(shown(SidebarRow.Words.figure), "the time stays at \(Int(width))")
            try expect(shown(SidebarRow.Words.mark(.pinned)), "the pin stays at \(Int(width))")
            for part in parts {
                let now = shown(part)
                if let before = lastShown[part], !before {
                    try expect(!now, "\(part) does not come back as the list narrows (\(Int(width)))")
                }
                if !now, goneAt[part] == nil { goneAt[part] = width }
                lastShown[part] = now
            }
        }
        try expect(goneAt[SidebarRow.Words.chip] != nil, "a narrow list gives up the model")
        try expect(goneAt[SidebarRow.Words.project] != nil, "the narrowest gives up the project")
        try expect(
            (goneAt[SidebarRow.Words.chip] ?? 0) >= (goneAt[SidebarRow.Words.origin] ?? 0),
            "the model goes before the machine and the agent")
        try expect(
            (goneAt[SidebarRow.Words.origin] ?? 0) >= (goneAt[SidebarRow.Words.project] ?? 0),
            "the machine and the agent go before the project")
        SidebarRow.fit(row, plan: face.plan, listWidth: 900)
        for part in parts {
            try expect(shown(part), "\(part) comes back at full width")
        }
        try expect(!shown(SidebarRow.Words.projectMark), "a folder the person chose wears no sign")
        try checkWorkedOutProject(vocabulary: vocabulary, expect: expect)
        try checkCaptionHeight(vocabulary: vocabulary, expect: expect)
        return checks
    }

    /// A chat its server placed wears the sign and says why, gives the sign up with the name and
    /// never before it, and lets the name fade in only when the row had none.
    private static func checkWorkedOutProject(
        vocabulary: ChatListVocabulary, expect: (Bool, String) throws -> Void
    ) throws {
        guard let model = ChatListFixture.models().first(where: { $0.entry.session.id == "fx-away" }) else {
            return try expect(false, "the fixture holds a chat with no folder")
        }
        func face(_ model: SessionRowModel) -> SidebarRow.Face {
            SidebarRow.face(
                model, focused: false, marked: false, vocabulary: vocabulary, section: nil, news: nil,
                preset: .standard)
        }
        let row = SidebarRow.make(
            model, focused: false, vocabulary: vocabulary, preset: .standard, onOpen: {}, onMenu: { _, _, _ in })
        let window = gtk_window_new()!
        gtk_window_set_child(ptr(window), row)
        defer { gtk_window_destroy(ptr(window)) }
        guard let mark = Gtk.descendant(of: row, named: SidebarRow.Words.projectMark),
            let name = Gtk.descendant(of: row, named: SidebarRow.Words.project)
        else { return try expect(false, "a project the server found wears the sign") }
        try expect(Tip.text(of: name)?.contains("gpu-notes") == true, "the name says where it was found")
        for width in stride(from: 900.0, through: 80, by: -20) {
            SidebarRow.fit(row, plan: face(model).plan, listWidth: width)
            try expect(
                (gtk_widget_get_visible(mark) != 0) == (gtk_widget_get_visible(name) != 0),
                "the sign goes with the name at \(Int(width))")
        }
        SidebarRow.nameProject(row, was: face(model), is: face(model))
        try expect(gtk_widget_has_css_class(name, "row-project-arrived") == 0, "a name that stood stays still")
        var session = model.entry.session
        session.workedIn = nil
        let unplaced = SessionRowModel(
            entry: SessionEntry(
                profileID: model.entry.profileID, profileName: model.entry.profileName, host: model.entry.host,
                backendType: model.entry.backendType, session: session),
            unreachable: false, unread: false, saved: false)
        SidebarRow.nameProject(row, was: face(unplaced), is: face(model))
        try expect(gtk_widget_has_css_class(name, "row-project-arrived") != 0, "a name that is new fades in")
    }

    /// A row is as tall under a script of many lines as under a word: the label counts its line limit
    /// anew after every line break, so one script made its row as tall as itself.
    private static func checkCaptionHeight(
        vocabulary: ChatListVocabulary, expect: (Bool, String) throws -> Void
    ) throws {
        guard let model = ChatListFixture.models().first(where: { $0.entry.session.id == ChatListFixture.openSessionID })
        else { return try expect(false, "the fixture holds a working chat") }
        let script = "cd ~/app\npython3 - <<'E'\nimport json\nfor a in b:\n    pass\nE\nls"
        func height(_ news: ChatRowNews) -> Int32 {
            let row = SidebarRow.make(
                model, focused: false, vocabulary: vocabulary, news: news, preset: .standard, onOpen: {},
                onMenu: { _, _, _ in })
            let window = gtk_window_new()!
            gtk_window_set_child(ptr(window), row)
            defer { gtk_window_destroy(ptr(window)) }
            var least: Int32 = 0
            gtk_widget_measure(row, GTK_ORIENTATION_VERTICAL, 340, &least, nil, nil, nil)
            return least
        }
        let one = height(ChatRowNews(lead: "Working", voice: .working))
        try expect(
            height(ChatRowNews(lead: script, voice: .working)) == one, "a script makes a working row no taller")
        let asked = height(ChatRowNews(lead: "Wants to run", object: String(repeating: "word ", count: 40), voice: .asking))
        try expect(
            height(ChatRowNews(lead: "Wants to run", object: script + script + script, voice: .asking)) <= asked,
            "a script waiting to run takes two lines at most")
    }
}
