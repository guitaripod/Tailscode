import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// Settings is nine pages the shell builds from one table: each must come out as a page that
    /// answers to its own name (the one `adw_preferences_window_set_visible_page_name` looks for),
    /// the shell must remember the page it was left on, and the theme cards must name the theme
    /// they show as chosen.
    static func checkSettingsPages() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("settings: \(label)") }
            checks += 1
        }
        guard Gtk.hasDisplay else { return checks }
        adw_init()
        let host = gtk_window_new()!
        defer { gtk_window_destroy(ptr(host)) }
        let context = SettingsContext(
            window: Gtk.WeakWidget(host), onLayoutChanged: {}, onShortcutsChanged: {},
            onShowCheatsheet: {}, onOrbChanged: {}, onUsageKeysChanged: {}, onServersChanged: {},
            onOpenUpdates: {}, isPaneShown: { _ in true }, setPaneShown: { _, _ in })
        try expect(SettingsPage.allCases.count == 15, "fifteen pages: General, Servers, Appearance, Icons, Power levels, Conversation, Ironwit, Clean, Notifications, Accounts, Keyboard, Controller, Your model, Advanced, Guide")
        for page in SettingsPage.allCases {
            let root = page.build(context)
            guard let built = SettingsShell.find(adw_preferences_page_get_type(), in: root) else {
                throw SelfTestFailure("settings: \(page.rawValue) holds no page of rows")
            }
            let name = adw_preferences_page_get_name(ptr(built)).map { String(cString: $0) }
            try expect(name == page.rawValue, "\(page.rawValue) answers to its own name")
            let icon = adw_preferences_page_get_icon_name(ptr(built)).map { String(cString: $0) }
            try expect(icon == page.icon, "\(page.rawValue) wears its icon")
            let theme = gtk_icon_theme_get_for_display(gdk_display_get_default())
            try expect(
                gtk_icon_theme_has_icon(theme, page.icon) != 0,
                "\(page.rawValue)'s icon resolves under the icon theme in force")
        }

        checks += try checkSettingsShell(context)
        checks += try checkPowerPage()
        checks += try checkUpdateTiles()
        checks += try checkGroupInsert()
        checks += try checkGuide(context)
        checks += try checkYourModelClosedEarly(context)

        let before = Preferences.settingsPage
        defer { if let before { Preferences.setSettingsPage(before) } }
        Preferences.setSettingsPage(SettingsPage.keyboard.rawValue)
        try expect(
            Preferences.settingsPage == SettingsPage.keyboard.rawValue,
            "the page Settings was left on is remembered")

        let picked = AppTheme.all.last!
        let grid = ThemeSwatchGrid(selected: AppTheme.all[0].id) { _ in }
        try expect(
            grid.names == AppTheme.all.map(\.name) && grid.names.prefix(2) == ["Far Reach", "Cloud Nine"],
            "the two places lead the theme cards and every other theme follows")
        grid.select(picked.id)
        try expect(
            gtk_label_get_text(op(grid.captionWidget)).map { String(cString: $0) }?.hasPrefix(picked.name)
                == true,
            "the caption under the cards names the chosen theme")
        return checks
    }

    /// Settings can be closed in the moment Your model is opening, and again while it looks for a model: a reading
    /// that lands after either one has no page to be drawn on. Drawing it all the same is a crash, so the claim is
    /// that the loop comes back.
    private static func checkYourModelClosedEarly(_ context: SettingsContext) throws -> Int {
        let waits = [0, 0.05, 0.4]
        for wait in waits {
            let window = gtk_window_new()!
            let root = SettingsPage.yourModel.build(context)
            gtk_window_set_child(ptr(window), root)
            let page = Gtk.WeakWidget(root)
            turnLoop(for: wait)
            gtk_window_destroy(ptr(window))
            turnLoop(for: 0.4)
            guard page.widget == nil else { throw SelfTestFailure("settings: Your model is let go when Settings closes") }
        }
        return waits.count
    }

    private static func turnLoop(for seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            while g_main_context_iteration(nil, 0) != 0 {}
            usleep(4000)
        }
    }

    /// What each part is for and cannot do is said twice, on the Guide page and behind the help
    /// button of the part's own window, and both must say all of it.
    private static func checkGuide(_ context: SettingsContext) throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("settings: \(label)") }
            checks += 1
        }
        let areas = FeatureGuideView.groups.flatMap(\.areas)
        try expect(areas.count > 20 && Set(areas).count == areas.count, "the guide has every part of the desktop app once")
        try expect(!areas.contains(.deviceChat), "the guide leaves out Apple's model, which no Linux machine has")
        let shell = SettingsShell(context: context, page: .guide)
        let holder = g_object_ref_sink(UnsafeMutableRawPointer(shell.root))
        defer { g_object_unref(holder) }
        for area in areas {
            let guide = area.guide
            try expect(!guide.purpose.isEmpty && !guide.limits.isEmpty, "\(guide.title) says what it is for and a limit")
            let page = FeatureGuideView.page(area, popover: 0)
            let sunk = g_object_ref_sink(UnsafeMutableRawPointer(page))
            defer { g_object_unref(sunk) }
            let said = labels(in: page)
            try expect(
                ([guide.title, guide.purpose] + guide.limits).allSatisfy(said.contains),
                "the help of \(guide.title) says all of it")
            try expect(
                shell.search(guide.title).contains { $0.page == .guide && $0.title == guide.title },
                "a search in Settings finds \(guide.title) in the guide")
        }
        for page in SettingsPage.allCases where page != .guide {
            if let area = page.area { try expect(areas.contains(area), "\(page.rawValue)'s help is a part the guide has") }
        }
        return checks
    }

    private static func labels(in root: UnsafeMutablePointer<GtkWidget>) -> Set<String> {
        var pending = [root], said: Set<String> = []
        while let widget = pending.popLast() {
            if SettingsSearch.isA(widget, gtk_label_get_type()), let text = gtk_label_get_text(op(widget)) {
                said.insert(String(cString: text))
            }
            var child = gtk_widget_get_first_child(widget)
            while let current = child {
                pending.append(current)
                child = gtk_widget_get_next_sibling(current)
            }
        }
        return said
    }

    /// A machine's section goes above the Servers page's own groups by position. libadwaita has a
    /// call for that only from 1.8, and the release tarball is built against 1.5, where the shim
    /// places the group itself: both ways must leave the same order, with an index past the last
    /// group appending.
    private static func checkGroupInsert() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("settings: \(label)") }
            checks += 1
        }
        typealias Insert = @convention(c) (
            UnsafeMutablePointer<AdwPreferencesPage>?, UnsafeMutablePointer<AdwPreferencesGroup>?, Int32
        ) -> Void
        let ways: [(name: String, insert: Insert)] = [
            ("the insert in use", tailscode_preferences_page_insert),
            ("the placing for libadwaita 1.5", tailscode_preferences_page_insert_placing),
        ]
        for way in ways {
            let page = adw_preferences_page_new()!
            let holder = g_object_ref_sink(UnsafeMutableRawPointer(page))
            defer { g_object_unref(holder) }
            adw_preferences_page_set_description(ptr(page), "The page's own words")
            let own = (0..<2).map { _ in adw_preferences_group_new()! }
            for group in own { adw_preferences_page_add(ptr(page), ptr(group)) }
            let machines = (0..<3).map { _ in adw_preferences_group_new()! }
            for (index, group) in machines.enumerated() {
                way.insert(ptr(page), ptr(group), Int32(index))
            }
            let last = adw_preferences_group_new()!
            way.insert(ptr(page), ptr(last), 99)
            try expect(
                groupOrder(around: own[0]) == machines + own + [last],
                "\(way.name) puts each machine above the page's own groups, in order, and appends past the end"
            )
        }
        return checks
    }

    /// The preferences groups that share a page with `group`, top to bottom.
    private static func groupOrder(around group: UnsafeMutablePointer<GtkWidget>)
        -> [UnsafeMutablePointer<GtkWidget>]
    {
        var order: [UnsafeMutablePointer<GtkWidget>] = []
        var child = gtk_widget_get_first_child(gtk_widget_get_parent(group))
        while let widget = child {
            let instance = UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GTypeInstance.self)
            if g_type_check_instance_is_a(instance, adw_preferences_group_get_type()) != 0 {
                order.append(widget)
            }
            child = gtk_widget_get_next_sibling(widget)
        }
        return order
    }

    /// The window around the pages: a sidebar row per page wearing that page's tile and hue, a
    /// header that names the page shown, and one search that finds a row on any page and leads
    /// back to it.
    private static func checkSettingsShell(_ context: SettingsContext) throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("settings: \(label)") }
            checks += 1
        }
        let shell = SettingsShell(context: context, page: .appearance)
        let holder = g_object_ref_sink(UnsafeMutableRawPointer(shell.root))
        defer { g_object_unref(holder) }
        try expect(shell.sidebarRowCount == SettingsPage.allCases.count, "a sidebar row for every page")
        try expect(
            Set(SettingsPage.allCases.map(\.hue)).count >= 5,
            "the pages are told apart by at least five hues")
        for page in SettingsPage.allCases {
            guard let row = shell.sidebarRow(page) else { throw SelfTestFailure("settings: \(page.rawValue) has no row") }
            try expect(gtk_widget_has_css_class(row, page.hue.cssClass) != 0, "\(page.rawValue)'s row wears its hue")
            let tile = firstTile(in: row)
            try expect(
                tile.map { gtk_widget_has_css_class($0, page.hue.cssClass) != 0 } == true,
                "\(page.rawValue)'s row leads with its tile")
        }
        try expect(shell.current == .appearance && shell.visibleChildName == "appearance", "opens on the page asked for")
        try expect(shell.builtPageCount == 1, "opening builds only the page shown")
        try expect(
            gtk_widget_has_css_class(shell.pageWidget(.appearance), SettingsPage.appearance.hue.cssClass) != 0
                && gtk_widget_has_css_class(shell.headerTile, SettingsPage.appearance.hue.cssClass) != 0,
            "the page and the tile over it wear the page's hue")
        shell.show(.notifications)
        try expect(shell.visibleChildName == "notifications", "a page shown is the page on screen")
        try expect(
            gtk_widget_has_css_class(shell.headerTile, SettingsHue.danger.cssClass) != 0
                && gtk_widget_has_css_class(shell.headerTile, SettingsPage.appearance.hue.cssClass) == 0,
            "moving pages changes the header tile's hue rather than adding one")
        try expect(
            gtk_widget_has_css_class(shell.pageWidget(.appearance), SettingsPage.appearance.hue.cssClass) != 0
                && gtk_widget_has_css_class(shell.pageWidget(.appearance), SettingsHue.danger.cssClass) == 0,
            "a page keeps its own hue whichever page is shown")

        let found = shell.search("vim mode")
        try expect(shell.builtPageCount == SettingsPage.allCases.count, "a search reads every page, built or not")
        try expect(shell.visibleChildName == SettingsShell.searchName, "a search shows its results in place of the page")
        try expect(
            found.contains { $0.page == .conversation && $0.title == Localized.text("Vim mode") },
            "a search finds a row on a page that is not shown")
        try expect(found.first?.title == Localized.text("Vim mode"), "a title that starts with the words comes first")
        let nothing = shell.search("zzqx no such setting")
        try expect(nothing.isEmpty, "a search that matches nothing finds nothing")
        if let vim = found.first(where: { $0.page == .conversation }) {
            let section = enclosingGroup(of: vim.row)
            try expect(section.flatMap(SettingsCollapse.folded) != nil, "every titled section of a page can fold")
            if let section { SettingsCollapse.set(section, folded: true, remember: false) }
            try expect(
                shell.search("vim mode").contains { $0.row == vim.row },
                "a row in a folded section still answers a search")
            shell.reveal(vim)
            try expect(section.flatMap(SettingsCollapse.folded) == false, "revealing a row opens the section it is folded in")
            try expect(
                shell.current == .conversation && shell.visibleChildName == "conversation",
                "a result leads to the page its row is on")
            try expect(shell.search("").isEmpty && shell.visibleChildName == "conversation", "clearing the search goes back to the page")
        }
        return checks
    }

    static func enclosingGroup(of row: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
        var ancestor = gtk_widget_get_parent(row)
        while let current = ancestor {
            if SettingsSearch.isA(current, adw_preferences_group_get_type()) { return current }
            ancestor = gtk_widget_get_parent(current)
        }
        return nil
    }

    static func firstTile(in root: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
        var pending = [root]
        while let widget = pending.popLast() {
            if gtk_widget_has_css_class(widget, "settings-tile") != 0 { return widget }
            var child = gtk_widget_get_first_child(widget)
            while let current = child {
                pending.append(current)
                child = gtk_widget_get_next_sibling(current)
            }
        }
        return nil
    }
}
