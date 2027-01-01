import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The head of the Your model page: who writes, what that costs and where it runs, and the one button where
/// something is missing. The bar glides from one report of a download to the next, which come about once a second.
final class YourModelHero: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    var onPress: ((YourModelPage.Action) -> Void)?

    private let tile: UnsafeMutablePointer<GtkWidget>
    private let title: UnsafeMutablePointer<GtkWidget>
    private let body: UnsafeMutablePointer<GtkWidget>
    private let facts: UnsafeMutablePointer<GtkWidget>
    private let bar = gtk_progress_bar_new()!
    private let button: UnsafeMutablePointer<GtkWidget>
    private var page: YourModelPage?
    private var glide: UnsafeMutablePointer<AdwAnimation>?

    init() {
        widget = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 14)
        tile = SettingsTile.make(icon: AppIcon.yourModel.name, hue: .info, size: .hero)
        title = BrainUI.label("", "title-2", wrap: true)
        body = BrainUI.label("", "your-model-body", wrap: true)
        facts = gtk_flow_box_new()!
        button = Gtk.button("", css: ["suggested-action", "pill"]) {}
        Gtk.addClass(widget, "your-model-hero")
        let words = BrainUI.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        gtk_widget_set_hexpand(words, 1)
        gtk_widget_set_valign(words, GTK_ALIGN_CENTER)
        for label in [title, body] { gtk_label_set_xalign(op(label), 0) }
        BrainUI.add(words, title, body)
        let head = BrainUI.box(GTK_ORIENTATION_HORIZONTAL, spacing: 16)
        BrainUI.add(head, tile, words)
        gtk_flow_box_set_selection_mode(op(facts), GTK_SELECTION_NONE)
        gtk_flow_box_set_max_children_per_line(op(facts), 2)
        gtk_flow_box_set_min_children_per_line(op(facts), 1)
        gtk_flow_box_set_homogeneous(op(facts), 1)
        gtk_flow_box_set_column_spacing(op(facts), 16)
        gtk_flow_box_set_row_spacing(op(facts), 2)
        gtk_widget_set_halign(button, GTK_ALIGN_START)
        BrainUI.add(widget, head, facts, bar, button)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, let action = self.page?.action?.kind else { return }
                self.onPress?(action)
            }
        }
        gtk_widget_set_visible(bar, 0)
    }

    deinit { glide.map { g_object_unref(UnsafeMutableRawPointer($0)) } }

    func draw(_ next: YourModelPage) {
        let last = page
        page = next
        gtk_label_set_text(op(title), next.title)
        gtk_label_set_text(op(body), next.body)
        SettingsTile.wear(Self.hue(next.tone), on: tile)
        let breathes = next.tone == .working
        if breathes { Gtk.addClass(tile, "your-model-breath") } else { Gtk.removeClass(tile, "your-model-breath") }
        if last?.facts != next.facts { draw(next.facts) }
        gtk_widget_set_visible(button, next.action == nil ? 0 : 1)
        if let action = next.action { gtk_button_set_label(ptr(button), action.title) }
        let calls = next.tone == .waiting
        if calls { Gtk.addClass(button, "suggested-action") } else { Gtk.removeClass(button, "suggested-action") }
        fill(to: next.progress, from: last?.progress)
    }

    private func draw(_ next: [YourModelPage.Fact]) {
        while let cell = gtk_widget_get_first_child(facts) { gtk_flow_box_remove(op(facts), cell) }
        gtk_widget_set_visible(facts, next.isEmpty ? 0 : 1)
        for fact in next {
            let row = BrainUI.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            let glyph = gtk_image_new_from_icon_name(Self.icon(fact.kind).name)!
            Gtk.addClass(glyph, "your-model-glyph")
            let words = BrainUI.label(fact.text, "your-model-fact", wrap: true)
            gtk_label_set_xalign(op(words), 0)
            BrainUI.add(row, glyph, words)
            gtk_flow_box_append(op(facts), row)
            if let cell = gtk_widget_get_parent(row) { gtk_widget_set_focusable(cell, 0) }
        }
    }

    private func fill(to fraction: Double?, from last: Double?) {
        gtk_widget_set_visible(bar, fraction == nil ? 0 : 1)
        guard let fraction else { return }
        glide.map {
            adw_animation_pause($0)
            g_object_unref(UnsafeMutableRawPointer($0))
        }
        glide = nil
        guard let last, fraction > last, RepeatingMotion.deskAllows else {
            return gtk_progress_bar_set_fraction(op(bar), fraction)
        }
        let target = adw_property_animation_target_new(UnsafeMutableRawPointer(bar).assumingMemoryBound(to: GObject.self), "fraction")
        let from = gtk_progress_bar_get_fraction(op(bar))
        guard let animation = adw_timed_animation_new(bar, from, fraction, 1_100, target) else { return }
        adw_timed_animation_set_easing(op(UnsafeMutableRawPointer(animation)), ADW_LINEAR)
        adw_animation_play(animation)
        glide = animation
    }

    private static func hue(_ tone: YourModelPage.Tone) -> SettingsHue {
        switch tone {
        case .ready: .accent
        case .working: .info
        case .waiting: .neutral
        }
    }

    private static func icon(_ kind: YourModelPage.Fact.Kind) -> AppIcon {
        switch kind {
        case .free: .free
        case .stays: .lock
        case .offline: .offline
        case .rests: .rests
        case .size: .download
        case .removable: .remove
        }
    }
}

/// What the model does, on a real turn: the commands an agent ran, and under them what a person reads. A light
/// runs down the commands while the model reads them. It moves opacity alone, which the desk's own compositor
/// blends, so nothing is laid out again on any frame.
final class YourModelShowCard: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    var onAgain: (() -> Void)?

    private let log: UnsafeMutablePointer<GtkWidget>
    private let told: UnsafeMutablePointer<GtkWidget>
    private let caption: UnsafeMutablePointer<GtkWidget>
    private let title: UnsafeMutablePointer<GtkWidget>
    private let now: UnsafeMutablePointer<GtkWidget>
    private let again: UnsafeMutablePointer<GtkWidget>

    init() {
        widget = BrainUI.box(GTK_ORIENTATION_VERTICAL, spacing: 12, "your-model-show")
        log = BrainUI.box(GTK_ORIENTATION_VERTICAL, spacing: 3, "your-model-log")
        told = BrainUI.box(GTK_ORIENTATION_VERTICAL, spacing: 4, "your-model-told")
        caption = BrainUI.label("", "your-model-caption", ellipsize: true)
        title = BrainUI.label("", "your-model-title", wrap: true)
        now = BrainUI.label("", "your-model-now", wrap: true)
        again = Gtk.button(YourModelPageWords.tellAgain, css: ["flat"]) {}
        let before = BrainUI.label(YourModelPageWords.showBefore, "your-model-caption")
        gtk_label_set_xalign(op(before), 0)
        gtk_box_append(ptr(log), before)
        for line in YourModelShow.lines {
            let row = BrainUI.label(line.text, "your-model-line", "line-\(line.id)", ellipsize: true)
            gtk_label_set_ellipsize(op(row), PANGO_ELLIPSIZE_END)
            gtk_label_set_xalign(op(row), 0)
            gtk_widget_set_hexpand(row, 1)
            gtk_box_append(ptr(log), row)
        }
        let foot = BrainUI.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        for label in [caption, title, now] { gtk_label_set_xalign(op(label), 0) }
        gtk_widget_set_hexpand(caption, 1)
        gtk_widget_set_halign(again, GTK_ALIGN_END)
        BrainUI.add(foot, caption, again)
        BrainUI.add(told, title, now)
        BrainUI.add(widget, log, told, foot)
        Gtk.connect(UnsafeMutableRawPointer(again), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.onAgain?() }
        }
    }

    func draw(_ next: YourModelShow) {
        let isReading = next.stage == .reading
        if isReading { Gtk.addClass(widget, "reading") } else { Gtk.removeClass(widget, "reading") }
        gtk_widget_set_visible(again, next.stage == .told || next.stage == .failed ? 1 : 0)
        gtk_label_set_text(op(caption), Self.caption(next))
        guard !isReading else { return }
        gtk_label_set_text(op(title), NeuralGistWords.mark + " " + next.title)
        gtk_label_set_text(op(now), next.now)
        guard next.stage == .told else { return }
        Gtk.removeClass(told, "shipped-rise")
        Gtk.addClass(told, "shipped-rise")
    }

    private static func caption(_ show: YourModelShow) -> String {
        switch show.stage {
        case .example: YourModelPageWords.showExample
        case .reading: YourModelPageWords.showReading
        case .told: show.took ?? ""
        case .failed: YourModelPageWords.showFailed
        }
    }
}
