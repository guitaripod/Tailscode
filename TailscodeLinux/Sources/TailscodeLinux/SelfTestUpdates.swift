import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// Software Updates wears the tiles Settings does: a standalone card is led by its machine's
    /// tile (a server or this desktop) in the hue of where its software stands, the hue follows the
    /// stage as a reading changes, an embedded card draws none, and the window's own tile takes the
    /// loudest hue of them all.
    static func checkUpdateTiles() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("updates: \(label)") }
            checks += 1
        }
        let now = Date()
        let build = VersionFact(text: "1.5.0", provenance: .serverBuild)
        let current = UpdateReading(
            component: .server(profileID: "selftest"), title: "macbook", subtitle: "tailscode-server",
            installed: build, verdict: .current(checkedAt: now, against: build), checkedAt: now)
        let behind = UpdateReading(
            component: .server(profileID: "selftest"), title: "macbook", subtitle: "tailscode-server",
            installed: build, verdict: .behind(UpdateOffer(version: "1.6.0", canInstallHere: true)),
            checkedAt: now)
        let here = UpdateReading(
            component: .app, title: "Tailscode on this machine",
            installed: VersionFact(text: "2.0", provenance: .appBundle),
            verdict: .blocked("Running out of a build directory"), checkedAt: now)

        let card = UpdateCardView(style: .standalone)
        let holder = g_object_ref_sink(UnsafeMutableRawPointer(card.widget))
        defer { g_object_unref(holder) }
        card.apply(UpdateCard(current, now: now))
        let tile = firstTile(in: card.widget)
        try expect(tile != nil, "a machine's card leads with its tile")
        try expect(
            tile.map { gtk_widget_has_css_class($0, SettingsHue.accent.cssClass) != 0 } == true
                && gtk_widget_has_css_class(card.widget, SettingsHue.accent.cssClass) != 0,
            "an up-to-date machine wears the accent")
        try expect(tile.map { glyph(of: $0) == AppIcon.server.name } == true, "a server's tile is a server")

        card.apply(UpdateCard(behind, now: now))
        try expect(
            tile.map {
                gtk_widget_has_css_class($0, SettingsHue.special.cssClass) != 0
                    && gtk_widget_has_css_class($0, SettingsHue.accent.cssClass) == 0
            } == true,
            "news moves the tile to the special hue rather than adding one")
        try expect(
            gtk_widget_has_css_class(card.widget, SettingsHue.special.cssClass) != 0
                && gtk_widget_has_css_class(card.widget, SettingsHue.accent.cssClass) == 0,
            "the card's ring follows its tile")

        card.apply(UpdateCard(here, now: now))
        try expect(tile.map { glyph(of: $0) == AppIcon.desktop.name } == true, "this desktop's tile is a desktop")
        try expect(
            tile.map { gtk_widget_has_css_class($0, UpdateCard(here, now: now).stage.hue.cssClass) != 0 } == true,
            "a machine that cannot update itself wears its stage's hue")

        let embedded = UpdateCardView(style: .embedded)
        let embeddedHolder = g_object_ref_sink(UnsafeMutableRawPointer(embedded.widget))
        defer { g_object_unref(embeddedHolder) }
        embedded.apply(UpdateCard(current, now: now))
        try expect(firstTile(in: embedded.widget) == nil, "a card inside a machine's own screen draws no tile")

        try expect(UpdateCard.Stage.loudestHue([]) == .neutral, "nothing answered is neutral")
        try expect(
            UpdateCard.Stage.loudestHue([.upToDate, .available, .failed]) == .danger,
            "the window wears the loudest machine's hue")
        try expect(
            UpdateCard.Stage.loudestHue([.upToDate, .updated]) == .accent, "every machine current is the accent")
        return checks
    }

    private static func glyph(of tile: UnsafeMutablePointer<GtkWidget>) -> String? {
        guard let image = gtk_widget_get_first_child(tile),
            let name = gtk_image_get_icon_name(op(UnsafeMutableRawPointer(image)))
        else { return nil }
        return String(cString: name)
    }
}
