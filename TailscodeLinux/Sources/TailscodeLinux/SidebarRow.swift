import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Every kind of row the chat list can draw, in one place: a section heading, a conversation, the
/// banner that says a server stopped answering, and the line that admits there is nothing here.
enum SidebarRow {
    /// A section's heading and the one figure worth putting beside it: how many agents are waiting
    /// or working, or how many rows under it are new. The "new" label is always built and handed
    /// back, so a count that moves is written into the heading that is standing rather than
    /// costing a rebuild of the list under it.
    static func header(_ heading: SectionHeading)
        -> (row: UnsafeMutablePointer<GtkWidget>, fresh: UnsafeMutablePointer<GtkWidget>)
    {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let label = Gtk.label(heading.title, css: "section-header", selectable: false)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_NONE)
        if heading.needsYou { Gtk.addClass(label, "section-needs") }
        gtk_box_append(ptr(row), label)
        if let icon = heading.icon {
            let mark = HourglassMark.held(icon, side: 16)
            Gtk.margins(mark, top: 8)
            gtk_box_append(ptr(row), mark)
        }
        let fresh = Gtk.label("", css: "section-fresh", selectable: false)
        gtk_label_set_ellipsize(op(fresh), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_hexpand(fresh, 1)
        gtk_box_append(ptr(row), fresh)
        setFresh(fresh, heading.freshLabel)
        if let total = heading.total {
            let tally = Gtk.label("\(total)", css: "section-header", selectable: false)
            if heading.needsYou { Gtk.addClass(tally, "section-needs") }
            gtk_label_set_ellipsize(op(tally), PANGO_ELLIPSIZE_NONE)
            gtk_label_set_xalign(op(tally), 1)
            gtk_widget_set_size_request(tally, 34, -1)
            gtk_box_append(ptr(row), tally)
        }
        tailscode_set_accessible_label(row, heading.spoken)
        return (row, fresh)
    }

    /// Writes how many rows under a heading are new, or takes the words away when none are.
    static func setFresh(_ label: UnsafeMutablePointer<GtkWidget>, _ words: String?) {
        gtk_label_set_text(op(label), words ?? "")
        gtk_widget_set_opacity(label, words == nil ? 0 : 1)
    }

    /// - Parameter isAlarm: something is wrong, which a wait is not.
    static func banner(_ text: String, isAlarm: Bool = true) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(text, css: "row-detail", wrap: true, selectable: false)
        if isAlarm { Gtk.addClass(label, "glyph-error") }
        Gtk.margins(label, top: 8, bottom: 8, leading: 12, trailing: 12)
        return label
    }

    /// The heading over what happened while nobody was here, with the way to dismiss the lot. The
    /// clear lives in the header rather than on each row: the list is read all at once or not at
    /// all, and a per-row dismiss turns catching up into filing.
    static func missedHeader(count: Int, onClear: @escaping @Sendable () -> Void)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let label = Gtk.label(
            Localized.text("MISSED"), css: "section-header", selectable: false)
        gtk_widget_set_hexpand(label, 1)
        gtk_box_append(ptr(row), label)
        let clear = Gtk.button(Localized.text("clear"), css: ["flat", "dim"], onClick: onClear)
        gtk_widget_set_valign(clear, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(
            clear, Localized.text("Clear all %@ missed notices", "\(count)"))
        gtk_box_append(ptr(row), clear)
        return row
    }

    /// One thing that happened out of sight: what it was, in which chat, and how long ago.
    static func missed(_ item: MissedActivity, onOpen: @escaping @Sendable () -> Void)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "session-row")

        let face = item.reason.face
        let glyph = NotificationPlate.badge(face: face, side: 26)
            ?? Gtk.label(
                face.glyph,
                css: item.isBlocking
                    ? face.tone.glyphCSS : item.reason == .turnFailed ? "glyph-error" : "glyph-done",
                selectable: false)
        gtk_widget_set_valign(glyph, GTK_ALIGN_START)
        Gtk.margins(glyph, top: 3)

        let titleRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let title = Gtk.label(item.title, css: "row-title", selectable: false)
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(titleRow), title)
        if item.isBlocking {
            gtk_box_append(ptr(titleRow), makePill(item.kindLabel.uppercased(), css: "pill-needs"))
        }

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_box_append(ptr(column), titleRow)
        gtk_box_append(
            ptr(column),
            Gtk.label(
                "\(item.body) · \(Elapsed.age(Date().timeIntervalSince(item.at))) ago",
                css: "row-detail", selectable: false))
        gtk_widget_set_hexpand(column, 1)

        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.margins(row, top: 4, bottom: 4, leading: 4, trailing: 4)
        gtk_box_append(ptr(row), glyph)
        gtk_box_append(ptr(row), column)
        gtk_button_set_child(ptr(button), row)
        gtk_widget_set_hexpand(button, 1)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked", onOpen)
        return button
    }

    /// The heading over what was found, with the way back to the list. It names the query rather
    /// than saying "results", because the words that were searched for are the only thing that
    /// makes a result list readable a minute later.
    static func searchHeader(
        query: String, count: Int, running: Bool, onLeave: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let label = Gtk.label(
            running
                ? Localized.text("SEARCHING “%@”", query)
                : Localized.text("“%@” · %@", query, "\(count)"),
            css: "section-header", selectable: false)
        gtk_widget_set_hexpand(label, 1)
        gtk_box_append(ptr(row), label)
        let leave = Gtk.button(Localized.text("back"), css: ["flat", "dim"], onClick: onLeave)
        gtk_widget_set_valign(leave, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(leave, Localized.text("Back to the chat list"))
        gtk_box_append(ptr(row), leave)
        return row
    }

    /// One conversation the words were found in: what it is, where it lives, and the places it
    /// said them — each quoted under the register it was in, so an answer, a thought and a shell
    /// command are told apart at a glance rather than read for.
    static func searchResult(
        _ result: TranscriptSearch.Row, onOpen: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "session-row")

        let titleRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let title = Gtk.label(result.title, css: "row-title", selectable: false)
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(titleRow), title)
        if result.isTitleOnly {
            gtk_box_append(ptr(titleRow), makePill(Localized.text("TITLE"), css: "pill-offline"))
        }

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_box_append(ptr(column), titleRow)
        gtk_box_append(
            ptr(column),
            Gtk.label(
                [result.project, result.profileName].compactMap { $0 }.joined(separator: " · "),
                css: "row-detail", selectable: false))
        for match in result.matches.prefix(3) {
            let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
            let kind = Gtk.label(TranscriptSearch.label(for: match), css: "tool-name", selectable: false)
            gtk_label_set_ellipsize(op(kind), PANGO_ELLIPSIZE_NONE)
            gtk_widget_set_valign(kind, GTK_ALIGN_START)
            gtk_box_append(ptr(line), kind)
            let quote = Gtk.label(match.text, css: "row-detail", selectable: false)
            gtk_widget_set_hexpand(quote, 1)
            gtk_box_append(ptr(line), quote)
            gtk_box_append(ptr(column), line)
        }
        if result.total > result.matches.count {
            gtk_box_append(
                ptr(column),
                Gtk.label(
                    Localized.text("… %@ more in this chat", "\(result.total - result.matches.count)"),
                    css: "dim", selectable: false))
        }
        gtk_widget_set_hexpand(column, 1)

        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.margins(row, top: 6, bottom: 6, leading: 4, trailing: 4)
        gtk_box_append(ptr(row), column)
        gtk_button_set_child(ptr(button), row)
        gtk_widget_set_hexpand(button, 1)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked", onOpen)
        return button
    }

    static func empty(_ text: String) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(text, css: "dim", wrap: true, selectable: false)
        Gtk.margins(label, top: 20, bottom: 20, leading: 12, trailing: 12)
        return label
    }

    /// One conversation, in the grammar `docs/session-list.md` sets for all three desks: a state
    /// column whose mark always means something, the title on a line of its own, a line of news
    /// only when there is news, and who, where and with what last, which is the detailed look: the
    /// others keep fewer of those lines or give them more room (``ChatRowShape``).
    /// A right click hands back the row widget (as bits, for the sendable hop) and where inside it
    /// the click landed, so the caller can open a menu under the pointer. The row is also the
    /// handle a pointer picks the chat up by: it carries its own identity to whichever pane it is
    /// dragged onto.
    ///
    /// The mark lives in a button of its own beside the chat rather than inside it, because a
    /// press inside a `GtkButton` belongs to that button: a marker drawn into the row would open
    /// the conversation every time someone tried to select it.
    ///
    /// - Parameter section: the heading the row sits under, whose mark it need not wear again.
    /// - Parameter news: what the row has to say, decided by the list that holds it.
    /// - Parameter preset: how much the row says, the list's one choice.
    static func make(
        _ model: SessionRowModel, focused: Bool, marked: Bool = false,
        vocabulary: ChatListVocabulary = .full, section: SessionSection? = nil,
        news: ChatRowNews? = nil, preset: ChatRowPreset = ChatListSettingsStore.current.preset,
        onOpen: @escaping @Sendable () -> Void,
        onMark: @escaping @Sendable (Bool) -> Void = { _ in },
        onAgents: (@Sendable () -> Void)? = nil,
        onMenu: @escaping @Sendable (UInt, Double, Double) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "session-row")
        if focused { Gtk.addClass(button, "row-focused") }
        if marked { Gtk.addClass(button, "row-marked") }
        let plan = SessionRowPlan.eligible(
            model, preset: preset, vocabulary: vocabulary, section: section, news: news,
            chip: ModelBadge.chip(for: model.entry))

        let shape = preset.shape
        let glyph = stateFace(model, preset: preset)
        gtk_widget_set_valign(glyph, GTK_ALIGN_CENTER)

        let titleRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let wraps = shape.titleLines > 1
        let title = Gtk.label(model.title, css: titleClass(model.emphasis), wrap: wraps, selectable: false)
        if wraps {
            gtk_label_set_lines(op(title), Int32(shape.titleLines))
            gtk_label_set_natural_wrap_mode(op(title), GTK_NATURAL_WRAP_NONE)
            gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_END)
        }
        gtk_widget_set_name(title, Words.title)
        gtk_box_append(ptr(titleRow), title)
        let marks = plan.marks
        for mark in marks {
            let flag = mark == .pullRequest ? plan.pullRequest.map(pullFlag) ?? flag(mark) : flag(mark)
            gtk_widget_set_name(flag, Words.mark(mark))
            gtk_box_append(ptr(titleRow), flag)
        }
        if plan.master {
            let flag = masterFlag(model.entry)
            gtk_widget_set_name(flag, Words.master)
            gtk_box_append(ptr(titleRow), flag)
        }

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_name(column, Words.column)
        gtk_box_append(ptr(column), titleRow)
        if let news = plan.news { gtk_box_append(ptr(column), newsLine(news, preset: preset)) }
        if shape.place == .besideTitle, let beside = plan.beside {
            appendProject(beside, of: model, plan: plan, to: titleRow)
        }
        if shape.figureLeads { appendFigure(model, plan: plan, onAgents: onAgents, to: titleRow) }
        if shape.drawsPlace(news: plan.news != nil) {
            gtk_box_append(ptr(column), detailRow(model, plan: plan, onAgents: onAgents))
        }
        gtk_widget_set_valign(column, GTK_ALIGN_CENTER)
        gtk_widget_set_hexpand(column, 1)

        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let air = Int32((shape.air > 1 ? 4 + 10 * (shape.air - 1) : 4 * shape.air).rounded())
        Gtk.margins(row, top: air, bottom: air, leading: 4, trailing: 4)
        gtk_box_append(ptr(row), glyph)
        gtk_box_append(ptr(row), column)
        gtk_button_set_child(ptr(button), row)
        gtk_widget_set_name(button, Words.button)
        tailscode_set_accessible_label(button, spoken(model, plan: plan, news: plan.news))

        Gtk.connect(UnsafeMutableRawPointer(button), "clicked", onOpen)
        let buttonBits = UInt(bitPattern: button)
        Gtk.onRightClick(button) { x, y in onMenu(buttonBits, x, y) }
        Gtk.makeChatDragSource(
            button,
            payload: PaneDragPayload(
                profileID: model.entry.profileID, sessionID: model.entry.session.id).encoded)
        gtk_widget_set_hexpand(button, 1)

        let holder = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(holder, "session-row-holder")
        Gtk.addClass(holder, "look-\(preset.rawValue)")
        gtk_box_append(ptr(holder), makeMark(marked: marked, onMark: onMark))
        gtk_box_append(ptr(holder), button)
        return holder
    }

    /// The mark of the master a conversation is a task of, small after its title; a plain one
    /// until the shelf has read which master it is.
    static func masterFlag(_ entry: SessionEntry) -> UnsafeMutablePointer<GtkWidget> {
        let row = MasterDesk.shared.master(for: entry)
        let mark = row.map { MasterMarks.mark($0.master, size: .tiny) } ?? MasterMarks.mark("✦", hue: .gray, size: .tiny)
        Tip.set(mark, row.map { Localized.text("A task of %@", $0.master.name) } ?? MasterWords.title)
        return mark
    }

    /// A small mark after the title. This client is set in type, so a mark is a quiet word rather
    /// than a symbol somebody has to learn; the clock is the one glyph the list already uses.
    static func flag(_ mark: ChatRowInk.TitleMark) -> UnsafeMutablePointer<GtkWidget> {
        let word = mark == .scheduled ? mark.glyph : mark.spoken.lowercased()
        let flag = Gtk.label(word, css: "row-flag", selectable: false)
        gtk_label_set_ellipsize(op(flag), PANGO_ELLIPSIZE_NONE)
        Tip.set(flag, mark.spoken)
        return flag
    }

    /// The pull request the chat is in review for: its number in the ink of where it stands, and a
    /// click on it opens the pull request rather than the chat.
    static func pullFlag(_ face: PullRequestFace) -> UnsafeMutablePointer<GtkWidget> {
        let flag = Gtk.label(face.stamp, css: face.tone.css, selectable: false)
        gtk_label_set_ellipsize(op(flag), PANGO_ELLIPSIZE_NONE)
        Tip.set(flag, "\(face.spoken)\n\(face.openTitle)")
        gtk_widget_set_cursor_from_name(flag, "pointer")
        let address = face.url
        Gtk.onClaimedClick(flag) { MachineRows.openLink(address) }
        return flag
    }

    /// What the state column draws: the agent's face, with the state's own glyph on its corner,
    /// the unread dot there on a row at rest, and nothing on a row that has been read, whose face
    /// goes quiet. The face is one width whatever it says, so every title starts on one edge.
    private static func stateFace(
        _ model: SessionRowModel, preset: ChatRowPreset
    ) -> UnsafeMutablePointer<GtkWidget> {
        let crest = AgentCrest.read(model.entry)
        let face = AgentsFace.held(size: preset.shape.face == 1 ? .list : .listed(preset.shape.face))
        face.show(crest, column: model.columnMark, seed: model.entry.session.id)
        switch model.columnMark {
        case .activity(let activity): Tip.set(face.widget, "\(crest.spoken) · \(activity.spoken)")
        case .unread:
            Tip.set(face.widget, "\(crest.spoken) · \(Localized.text("Unread"))")
            Gtk.addClass(face.widget, "unread-dot")
        case .none: Tip.set(face.widget, crest.spoken)
        }
        Gtk.addClass(face.widget, "row-state")
        return face.widget
    }

    /// The title's face on the three rungs of ink.
    static func titleClass(_ emphasis: ChatRowInk.Emphasis) -> String {
        switch emphasis {
        case .strong: return "row-title-unread"
        case .plain: return "row-title"
        case .receded: return "row-title-read"
        }
    }

    /// The class a line of news wears, which is what gives it the tone of what it is.
    static func newsClass(_ voice: ChatRowNews.Voice) -> String {
        switch voice {
        case .asking: return "news-ask"
        case .working: return "news-live"
        case .failed: return "news-fail"
        case .said: return "news-said"
        case .away: return "news-quiet"
        }
    }

    /// The line of news under the title. A quoted answer and a question may take two lines; a
    /// status that is rewritten while the turn runs stays on one and is cut at its end, so a step
    /// that changes never changes the height of the row it is on.
    private static func newsLine(_ news: ChatRowNews, preset: ChatRowPreset) -> UnsafeMutablePointer<GtkWidget> {
        let lines = ChatRowInk.newsLines(news.voice, preset: preset, largeType: false)
        let words = [news.lead, news.object].compactMap { $0 }.filter { !$0.isEmpty }
        let label: UnsafeMutablePointer<GtkWidget>
        if let object = news.object, !object.isEmpty {
            label = Gtk.markupLabel(
                "\(PangoMarkdown.escape(news.lead)) <tt>\(PangoMarkdown.escape(object))</tt>",
                css: "row-news", wrap: lines > 1)
            gtk_label_set_selectable(op(label), 0)
        } else {
            label = Gtk.label(news.lead, css: "row-news", wrap: lines > 1, selectable: false)
        }
        Gtk.addClass(label, newsClass(news.voice))
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
        gtk_label_set_lines(op(label), Int32(lines))
        gtk_label_set_xalign(op(label), 0)
        Tip.set(label, words.joined(separator: " "))
        gtk_widget_set_name(label, Words.news)
        return label
    }

    /// Everything a chat row draws except the words that move while its turn runs — the news
    /// line's text and the age. Two readings with the same face are the same widgets with other
    /// words in them, so the list sets the words (`patchWords`) instead of building the row again.
    struct Face: Equatable {
        let state: SessionRowState
        let column: ChatRowInk.ColumnMark
        /// Whose chat it is, which the face in the state column wears.
        let crest: AgentCrest
        let title: String
        let emphasis: ChatRowInk.Emphasis
        let expert: String?
        let news: ChatRowNews.Voice?
        let newsObject: Bool
        /// What the row may say before its width is known, without the moving words: the news
        /// and the age are set in place, and the width is fitted in place.
        let plan: SessionRowPlan
        let agents: String?
        let focused: Bool
        let marked: Bool
    }

    static func face(
        _ model: SessionRowModel, focused: Bool, marked: Bool, vocabulary: ChatListVocabulary,
        section: SessionSection?, news: ChatRowNews?,
        preset: ChatRowPreset = ChatListSettingsStore.current.preset
    ) -> Face {
        let full = SessionRowPlan.eligible(
            model, preset: preset, vocabulary: vocabulary, section: section, news: nil,
            chip: ModelBadge.chip(for: model.entry))
        let plan = SessionRowPlan(
            preset: full.preset, marks: full.marks, master: full.master, news: nil, project: full.project,
            server: full.server, agent: full.agent, chip: full.chip, chipSpoken: full.chipSpoken,
            moved: full.moved == nil ? nil : "", figure: "", projectMark: full.projectMark)
        let count = model.entry.session.activeAgents ?? 0
        let said = preset.keeps(news)
        return Face(
            state: model.state, column: model.columnMark, crest: AgentCrest.read(model.entry), title: model.title, emphasis: model.emphasis,
            expert: model.entry.session.expertID, news: said?.voice,
            newsObject: !(said?.object ?? "").isEmpty, plan: plan,
            agents: count > 0 && (model.state == .live || model.state == .awaitingApproval)
                ? AgentsReading.agentsWords(count) : nil,
            focused: focused, marked: marked)
    }

    /// The names the moving parts of a row answer to, so a patch or a fit can find them again.
    enum Words {
        static let button = "row-open"
        static let news = "row-news-words"
        static let figure = "row-figure-words"
        static let moved = "row-moved-words"
        static let column = "row-column"
        static let title = "row-title-words"
        static let master = "row-master-mark"
        static let project = "row-project-words"
        static let projectMark = "row-project-mark"
        static let origin = "row-origin-words"
        static let chip = "row-model-words"
        static let agents = "row-agents-chip"

        static func mark(_ mark: ChatRowInk.TitleMark) -> String { "row-mark-\(mark)" }
    }

    /// Lets the project a chat turned out to be about fade in once, when its row first names one.
    static func nameProject(_ row: UnsafeMutablePointer<GtkWidget>, was old: Face?, is new: Face?) {
        guard let old, let new, old.plan.project == nil, new.plan.project != nil, old.title == new.title else {
            return
        }
        for name in [Words.project, Words.projectMark] {
            if let widget = Gtk.descendant(of: row, named: name) { Gtk.addClass(widget, "row-project-arrived") }
        }
    }

    /// Sets the words of a row whose face has not changed: the news line, its tooltip, its times and
    /// what the row is called aloud. Says false when a part it needs is not where it was left, and
    /// the caller builds the row instead.
    static func patchWords(
        _ holder: UnsafeMutablePointer<GtkWidget>, model: SessionRowModel, plan: SessionRowPlan,
        news: ChatRowNews?
    ) -> Bool {
        guard let button = Gtk.descendant(of: holder, named: Words.button),
            let figure = Gtk.descendant(of: holder, named: Words.figure)
        else { return false }
        let news = plan.preset.keeps(news)
        let label = Gtk.descendant(of: holder, named: Words.news)
        guard (label != nil) == (news != nil) else { return false }
        if let news, let label {
            let words = [news.lead, news.object].compactMap { $0 }.filter { !$0.isEmpty }
            if let object = news.object, !object.isEmpty {
                gtk_label_set_markup(
                    op(label), "\(PangoMarkdown.escape(news.lead)) <tt>\(PangoMarkdown.escape(object))</tt>")
            } else {
                gtk_label_set_text(op(label), news.lead)
            }
            Tip.set(label, words.joined(separator: " "))
        }
        let leads = plan.preset.shape.figureLeads
        gtk_label_set_text(op(figure), leads ? model.moved ?? model.figure : model.figure)
        Tip.set(figure, model.time.spoken)
        let moved = Gtk.descendant(of: holder, named: Words.moved)
        guard (moved != nil) == (!leads && model.moved != nil) else { return false }
        if let moved, let words = model.moved { gtk_label_set_text(op(moved), movedWords(words, after: plan)) }
        tailscode_set_accessible_label(button, spoken(model, plan: plan, news: news))
        return true
    }

    /// When a chat last moved, as it reads after where the chat is.
    private static func movedWords(_ words: String, after plan: SessionRowPlan) -> String {
        plan.project == nil && plan.server == nil && plan.agent == nil ? words : "· \(words)"
    }

    /// What the row is called aloud (``SessionRowSpoken``), with the news the list decided for it:
    /// a face's plan leaves the news out so a new step does not count as a new face.
    static func spoken(_ model: SessionRowModel, plan: SessionRowPlan, news: ChatRowNews?) -> String {
        let master = plan.master ? MasterDesk.shared.master(for: model.entry)?.master.name : nil
        var said = SessionRowSpoken(row: model, plan: plan, master: master)
        said.news = news?.spoken
        return said.sentence()
    }

    /// Fits a chat row to the width its list gives it, the way every client does
    /// (``SessionRowPlan/fitted(contentWidth:largeType:measure:)``): a narrow list gives up whole
    /// facts in one order — the master's mark, the bookmark, the schedule, the effort, the model, the
    /// agent, the machine — before the project is cut, rather than the ends of every word. Every
    /// part is shown before it is measured, so a part a narrower width hid is counted again.
    static func fit(_ holder: UnsafeMutablePointer<GtkWidget>, plan: SessionRowPlan, listWidth: Double) {
        guard listWidth > 0, let column = Gtk.descendant(of: holder, named: Words.column),
            let title = Gtk.descendant(of: holder, named: Words.title),
            let figure = Gtk.descendant(of: holder, named: Words.figure)
        else { return }
        let marks = plan.marks.compactMap { mark in
            Gtk.descendant(of: holder, named: Words.mark(mark)).map { (mark, $0) }
        }
        let master = plan.master ? Gtk.descendant(of: holder, named: Words.master) : nil
        let project = Gtk.descendant(of: holder, named: Words.project)
        let projectMark = Gtk.descendant(of: holder, named: Words.projectMark)
        let origin = Gtk.descendant(of: holder, named: Words.origin)
        let moved = Gtk.descendant(of: holder, named: Words.moved)
        let chip = Gtk.descendant(of: holder, named: Words.chip)
        let agents = Gtk.descendant(of: holder, named: Words.agents)
        for (_, widget) in marks { gtk_widget_set_visible(widget, 1) }
        if let master { gtk_widget_set_visible(master, 1) }
        if let project { gtk_widget_set_visible(project, 1) }
        if let projectMark { gtk_widget_set_visible(projectMark, 1) }
        if let moved { gtk_widget_set_visible(moved, 1) }

        let chrome = natural(holder) - natural(column)
        let gap = 6.0
        var markWidth: [ChatRowInk.TitleMark: Double] = [:]
        for (mark, widget) in marks { markWidth[mark] = natural(widget) + gap }
        let masterWidth = master.map { natural($0) + gap } ?? 0
        let projectWidth = (project.map(natural) ?? 0) + (projectMark.map { natural($0) + gap } ?? 0)
        let movedWidth = moved.map(natural) ?? 0
        let agentsWidth = agents.map { natural($0) + gap } ?? 0
        let measure = SessionRowPlan.Measure(
            title: natural(title),
            marks: { line in
                line.marks.reduce(0) { $0 + (markWidth[$1] ?? 0) } + (line.master ? masterWidth : 0)
            },
            meta: { line in
                var parts: [Double] = []
                if line.project != nil { parts.append(projectWidth) }
                if let words = line.origin, let origin {
                    parts.append(textWidth(origin, text: line.project == nil ? words : "· \(words)"))
                }
                if line.moved != nil { parts.append(movedWidth) }
                if let shown = line.chip, let chip {
                    parts.append(textWidth(chip, markup: modelMarkup(shown, effort: line.saysEffort)))
                }
                return parts.reduce(0, +) + gap * Double(max(0, parts.count - 1))
            },
            figure: natural(figure) + gap * 2 + agentsWidth,
            projectFloor: project.map { textWidth($0, text: "Abc…") } ?? 0)
        let fitted = plan.fitted(contentWidth: listWidth - chrome, largeType: false, measure: measure)

        for (mark, widget) in marks { gtk_widget_set_visible(widget, fitted.title.marks.contains(mark) ? 1 : 0) }
        if let master { gtk_widget_set_visible(master, fitted.title.master ? 1 : 0) }
        for widget in [projectMark, project].compactMap({ $0 }) {
            gtk_widget_set_visible(widget, fitted.meta.project == nil ? 0 : 1)
        }
        if let origin {
            let words = fitted.meta.origin
            gtk_label_set_text(op(origin), words.map { fitted.meta.project == nil ? $0 : "· \($0)" } ?? "")
            gtk_widget_set_visible(origin, words == nil ? 0 : 1)
        }
        if let moved { gtk_widget_set_visible(moved, fitted.meta.moved == nil ? 0 : 1) }
        if let chip {
            if let shown = fitted.meta.chip {
                gtk_label_set_markup(op(chip), modelMarkup(shown, effort: fitted.meta.saysEffort))
            }
            gtk_widget_set_visible(chip, fitted.meta.chip == nil ? 0 : 1)
        }
    }

    private static func natural(_ widget: UnsafeMutablePointer<GtkWidget>) -> Double {
        var natural: Int32 = 0
        gtk_widget_measure(widget, GTK_ORIENTATION_HORIZONTAL, -1, nil, &natural, nil, nil)
        return Double(natural)
    }

    /// What some words would take in a widget's own face, whether or not the widget shows them.
    private static func textWidth(
        _ widget: UnsafeMutablePointer<GtkWidget>, text: String? = nil, markup: String? = nil
    ) -> Double {
        guard let layout = gtk_widget_create_pango_layout(widget, text) else { return 0 }
        defer { g_object_unref(UnsafeMutableRawPointer(layout)) }
        if let markup { pango_layout_set_markup(layout, markup, -1) }
        var width: Int32 = 0
        pango_layout_get_pixel_size(layout, &width, nil)
        return Double(width)
    }

    /// Several conversations held in one window, drawn as the one row they are. The names are the
    /// row's title, in the order the panes read; the shape and the count lead the detail line; and
    /// the state is the loudest pane's, because a split with a question waiting in it is a split
    /// that needs you.
    ///
    /// Each member also gets a line of its own under the row, because merging the rows must not
    /// take away the ability to open one chat: those are buttons, and a press inside a `GtkButton`
    /// belongs to that button, so the row's own button is a sibling of them rather than their
    /// parent.
    static func tab(
        _ model: SplitTabRow, focused: Bool, marked: Bool = false,
        onOpen: @escaping @Sendable () -> Void,
        onOpenMember: @escaping @Sendable (Int) -> Void,
        onMark: @escaping @Sendable (Bool) -> Void = { _ in },
        onMenu: @escaping @Sendable (UInt, Double, Double) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "session-row")
        Gtk.addClass(button, "split-tab-row")
        if focused { Gtk.addClass(button, "row-focused") }
        if marked { Gtk.addClass(button, "row-marked") }

        let state = model.state
        let glyph: UnsafeMutablePointer<GtkWidget>
        if let activity = state.activity {
            glyph = Gtk.label(state.glyph.text, css: state.glyph.css, selectable: false)
            ActivityPulse.apply(activity.icon, to: glyph)
            Tip.set(glyph, activity.spoken)
        } else if model.unread {
            glyph = Gtk.label("●", css: "unread-dot", selectable: false)
        } else {
            glyph = Gtk.label("", css: "glyph-pending", selectable: false)
        }
        Gtk.addClass(glyph, "row-state")
        gtk_label_set_ellipsize(op(glyph), PANGO_ELLIPSIZE_NONE)
        gtk_label_set_xalign(op(glyph), 0.5)
        gtk_widget_set_valign(glyph, GTK_ALIGN_START)
        Gtk.margins(glyph, top: 3)

        let titleRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let emphasis = ChatRowInk.emphasis(state: state, unread: model.unread)
        let title = Gtk.label(model.title, css: titleClass(emphasis), selectable: false)
        gtk_box_append(ptr(titleRow), title)
        if model.pinned { gtk_box_append(ptr(titleRow), flag(.pinned)) }

        let facets = model.facets()
        let detail = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let lead = Gtk.label(facets.project ?? "", css: "row-project", selectable: false)
        gtk_box_append(ptr(detail), lead)
        if let origin = facets.origin {
            let label = Gtk.label("· \(origin)", css: "row-detail", selectable: false)
            gtk_box_append(ptr(detail), label)
        }
        if let moved = facets.moved {
            gtk_box_append(ptr(detail), Gtk.label("· \(moved)", css: "row-detail", selectable: false))
        }
        let spacer = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(spacer, 1)
        gtk_box_append(ptr(detail), spacer)
        let age = Gtk.label(facets.figure, css: "row-age", selectable: false)
        gtk_label_set_ellipsize(op(age), PANGO_ELLIPSIZE_NONE)
        gtk_label_set_xalign(op(age), 1)
        gtk_widget_set_size_request(age, 30, -1)
        gtk_box_append(ptr(detail), age)

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_box_append(ptr(column), titleRow)
        gtk_box_append(ptr(column), detail)
        gtk_widget_set_hexpand(column, 1)

        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.margins(row, top: 4, bottom: 4, leading: 4, trailing: 4)
        gtk_box_append(ptr(row), glyph)
        gtk_box_append(ptr(row), column)
        gtk_button_set_child(ptr(button), row)
        gtk_widget_set_hexpand(button, 1)
        Tip.set(button, Localized.text("Open all of these as one split"))
        tailscode_set_accessible_label(button, model.accessibleLabel)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked", onOpen)
        let buttonBits = UInt(bitPattern: button)
        Gtk.onRightClick(button) { x, y in onMenu(buttonBits, x, y) }

        let top = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_box_append(ptr(top), makeMark(marked: marked, onMark: onMark))
        gtk_box_append(ptr(top), button)

        let holder = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(holder, "session-row-holder")
        Gtk.addClass(holder, "split-tab-holder")
        gtk_box_append(ptr(holder), top)
        for (index, member) in model.members.enumerated() {
            gtk_box_append(ptr(holder), memberLine(member, index: index, onOpen: onOpenMember))
        }
        return holder
    }

    /// One conversation inside a remembered split, on a line of its own: pressing it opens that
    /// chat alone, the way its row would have before the split swallowed it.
    private static func memberLine(
        _ model: SessionRowModel, index: Int, onOpen: @escaping @Sendable (Int) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "split-tab-member")
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let glyph =
            model.state.activity == nil && model.unread
            ? Gtk.label("●", css: "unread-dot", selectable: false)
            : Gtk.label(model.state.glyph.text, css: model.state.glyph.css, selectable: false)
        gtk_label_set_ellipsize(op(glyph), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(line), glyph)
        let title = Gtk.label(
            model.title, css: model.unread ? "row-note" : "row-detail", selectable: false)
        gtk_widget_set_hexpand(title, 1)
        gtk_label_set_xalign(op(title), 0)
        gtk_box_append(ptr(line), title)
        gtk_button_set_child(ptr(button), line)
        gtk_widget_set_hexpand(button, 1)
        Tip.set(button, Localized.text("Open just this chat"))
        tailscode_set_accessible_label(
            button, Localized.text("Open just %@", model.title))
        Gtk.makeChatDragSource(
            button,
            payload: PaneDragPayload(
                profileID: model.entry.profileID, sessionID: model.entry.session.id).encoded)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { onOpen(index) }
        return button
    }

    /// The accent moved, not the list: a row that is already on screen is re-marked in place. The
    /// row's own button is found by its class rather than by position, because a remembered split
    /// carries its members' lines under the same holder.
    static func setFocused(_ holder: UnsafeMutablePointer<GtkWidget>, _ focused: Bool) {
        guard gtk_widget_get_parent(holder) != nil, let button = rowButton(in: holder) else {
            return
        }
        if focused {
            gtk_widget_add_css_class(button, "row-focused")
        } else {
            gtk_widget_remove_css_class(button, "row-focused")
        }
    }

    private static func rowButton(_ depth: Int = 0, in widget: UnsafeMutablePointer<GtkWidget>)
        -> UnsafeMutablePointer<GtkWidget>?
    {
        var child = gtk_widget_get_first_child(widget)
        while let current = child {
            if gtk_widget_has_css_class(current, "session-row") != 0 { return current }
            if depth < 2, let found = rowButton(depth + 1, in: current) { return found }
            child = gtk_widget_get_next_sibling(current)
        }
        return nil
    }

    private static func rowButton(in widget: UnsafeMutablePointer<GtkWidget>)
        -> UnsafeMutablePointer<GtkWidget>?
    {
        rowButton(0, in: widget)
    }

    /// The last line, read as three things rather than one: where the conversation is and when it
    /// last moved, what it runs on, and how long its agent has worked. Who and where lead because the
    /// project is what a person recognises a chat by, and the model follows them a step back on a
    /// row at rest. The time worked is pinned to the trailing edge in monospace so it forms a
    /// straight column down the list — a figure that has to be found at the end of a sentence of
    /// varying length is a fact nobody reads.
    private static func detailRow(
        _ model: SessionRowModel, plan: SessionRowPlan,
        onAgents: (@Sendable () -> Void)?
    ) -> UnsafeMutablePointer<GtkWidget> {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let meta = plan.metaLadder[0]
        appendProject(meta, of: model, plan: plan, to: line)
        if let origin = meta.origin {
            let text = meta.project == nil ? origin : "· \(origin)"
            let label = Gtk.label(text, css: "row-detail", selectable: false)
            gtk_widget_set_name(label, Words.origin)
            gtk_box_append(ptr(line), label)
        }
        if let moved = plan.moved {
            let label = Gtk.label(movedWords(moved, after: plan), css: "row-detail", selectable: false)
            gtk_widget_set_name(label, Words.moved)
            gtk_box_append(ptr(line), label)
        }
        if let chip = meta.chip {
            let label = modelLabel(chip)
            gtk_widget_set_name(label, Words.chip)
            if model.emphasis == .receded { Gtk.addClass(label, "row-model-read") }
            gtk_box_append(ptr(line), label)
        }
        if !plan.preset.shape.figureLeads { appendFigure(model, plan: plan, onAgents: onAgents, to: line) }
        return line
    }

    /// The project's mark and name, on whichever line the look has them.
    private static func appendProject(
        _ meta: SessionRowPlan.Meta, of model: SessionRowModel, plan: SessionRowPlan,
        to line: UnsafeMutablePointer<GtkWidget>
    ) {
        guard let project = meta.project else { return }
        if let mark = plan.projectMark.flatMap(ProjectMarkWidget.make) {
            gtk_widget_set_name(mark, Words.projectMark)
            if model.emphasis == .receded { Gtk.addClass(mark, "row-project-icon-read") }
            gtk_box_append(ptr(line), mark)
        }
        let label = Gtk.label(project, css: "row-project", selectable: false)
        gtk_widget_set_name(label, Words.project)
        if model.emphasis == .receded { Gtk.addClass(label, "row-facts-read") }
        if let origin = model.entry.session.projectOrigin { Tip.set(label, origin) }
        gtk_box_append(ptr(line), label)
    }

    /// The end of whichever line the look keeps the time on: how many agents are at work, and the
    /// time in a column of its own.
    private static func appendFigure(
        _ model: SessionRowModel, plan: SessionRowPlan, onAgents: (@Sendable () -> Void)?,
        to line: UnsafeMutablePointer<GtkWidget>
    ) {
        if let agents = onAgents.flatMap({ agentsChip(model, onOpen: $0) }) {
            gtk_widget_set_name(agents, Words.agents)
            gtk_box_append(ptr(line), agents)
        }
        let spacer = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(spacer, 1)
        gtk_box_append(ptr(line), spacer)
        let age = Gtk.label(plan.figure, css: "row-age", selectable: false)
        gtk_widget_set_name(age, Words.figure)
        if model.emphasis == .receded { Gtk.addClass(age, "row-facts-read") }
        Tip.set(age, model.time.spoken)
        gtk_label_set_ellipsize(op(age), PANGO_ELLIPSIZE_NONE)
        gtk_label_set_xalign(op(age), 1)
        gtk_widget_set_size_request(age, 30, -1)
        gtk_box_append(ptr(line), age)
    }

    /// The mark itself: quiet until the pointer is over the row or the chat is actually marked,
    /// so a list nobody is selecting in does not wear a column of empty boxes. It states which it
    /// is in its accessible name too — an opacity is not a label a screen reader can read. The
    /// handler is told whether shift was held, because the same press means two gestures: alone it
    /// marks the row, shifted it marks the whole span back to the anchored one.
    private static func makeMark(
        marked: Bool, onMark: @escaping @Sendable (Bool) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "row-mark")
        button.isKeyPart(TAILSCODE_KEY_DETAIL)
        if marked { Gtk.addClass(button, "row-mark-on") }
        let glyph = Gtk.label(marked ? "☑" : "☐", css: "row-mark-glyph", selectable: false)
        gtk_label_set_ellipsize(op(glyph), PANGO_ELLIPSIZE_NONE)
        gtk_button_set_child(ptr(button), glyph)
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        let label =
            marked
            ? Localized.text("Marked — click to unmark; shift-click marks the span to here")
            : Localized.text("Mark this chat — shift-click marks every chat back to it")
        Tip.set(button, label)
        tailscode_set_accessible_label(button, label)
        let buttonBits = UInt(bitPattern: button)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") {
            onMark(Gtk.shiftHeld(UnsafeMutablePointer<GtkWidget>(bitPattern: buttonBits)!))
        }
        return button
    }

    /// A pill is a word or it is nothing: three letters ellipsized to two and a dot say less than
    /// the state they stand for, so the pill keeps its whole width and the title — which ellipsizes
    /// gracefully and has room to spare — is what gives way when the list is narrow.
    private static func makePill(_ text: String, css: String) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(text, css: "pill", selectable: false)
        Gtk.addClass(label, css)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_valign(label, GTK_ALIGN_CENTER)
        return label
    }

    /// The model wearing its family's hue and the effort wearing its heat, as the coloured words
    /// the detail line opens with. Typography, not chrome: pills on this list mean *state*, and a
    /// bordered box repeated down every row shouts over the titles it sits under — the identity
    /// is two emphasised words whose colour is the fact. Ultracode is not a heat, so its word is
    /// set letter by letter from the shared rainbow — the same stops the aura runs — held to the
    /// canvas's own contrast floor.
    /// The model's words in its family's hue, and — where the caller can afford the room — the
    /// maker's character before them. The chat list takes the words alone: its rows are measured
    /// against the fit ladder and drawn by the hundred, so an icon there would cost a measurement
    /// and a drawing area per row.
    static func modelLabel(_ chip: ModelChip, mark: MarkLook? = nil) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.markupLabel(modelMarkup(chip, effort: true), css: "row-model", wrap: false)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
        gtk_label_set_selectable(op(label), 0)
        guard let mark else { return label }
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        gtk_widget_set_valign(row, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(row), BrandMarkView.widget(mark, side: BrandMarkView.rowSide))
        gtk_widget_set_valign(label, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(row), label)
        return row
    }

    /// The model's words in its family's hue, with the effort in its heat when `effort` asks.
    static func modelMarkup(_ chip: ModelChip, effort saysEffort: Bool) -> String {
        let palette = MatrixTheme.palette
        let family = ModelTint.identityHex(family: chip.family, name: chip.name, in: palette)
        var markup =
            "<span foreground=\"\(family)\" weight=\"600\">\(PangoMarkdown.escape(chip.name))</span>"
        if saysEffort, let effort = chip.effort {
            markup += " "
            if chip.isUltracode {
                let colors = ModelTint.rainbow(letters: effort.count, onCanvas: palette.canvas)
                markup += zip(effort, colors)
                    .map { "<span foreground=\"\($1)\" weight=\"600\">\($0)</span>" }
                    .joined()
            } else {
                let heat = ModelTint.effortHex(effort, in: palette) ?? palette.textDim
                markup +=
                    "<span foreground=\"\(heat)\" weight=\"600\">\(PangoMarkdown.escape(effort))</span>"
            }
        }
        return markup
    }
}

extension PullRequestFace.Tone {
    /// The stylesheet's own tones: dimmed, the accent, the warning and the danger.
    var css: String {
        switch self {
        case .draft: return "dim-label"
        case .open: return "glyph-done"
        case .ready: return "glyph-running"
        case .pending: return "glyph-needs"
        case .blocked: return "glyph-error"
        }
    }
}
