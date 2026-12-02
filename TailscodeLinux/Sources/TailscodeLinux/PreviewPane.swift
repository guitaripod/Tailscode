import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A running iOS app living inside the split tree: a Mac's simulator, streamed picture by picture
/// by a preview host and drawn in the pane the way a page or a stream is. The pane is a skin over
/// ``PreviewSlot`` and ``PreviewRunner``; every word on it is Core's and every fact comes from the
/// runner's two latest-wins mailboxes, which one frame tick drains.
///
/// The tick exists only while there is something to drain. The runner wakes it when a picture or a
/// state lands, it decodes the newest picture and no more than one per tick, and it takes itself
/// off the frame clock the moment both mailboxes are clean — so a pane showing a still screen owns
/// no clock at all, and a parked or shut-down pane owns neither a clock nor a stream.
final class PreviewPane: @unchecked Sendable {
    let root = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private(set) var slot: PreviewSlot
    let fixedHost: String?

    var onChange: (@Sendable () -> Void)?
    var onAskAgent: (@Sendable (String) -> Void)?
    var onOpenDevice: (@Sendable (PreviewTarget) -> Void)?

    private enum Face: String {
        case ask, setup, status, live
    }

    private let secrets: any SecretStore = FileSecretStore()
    private let lifetime = PaneLifetime()
    private let clock = PreviewClock()
    private var runner: PreviewRunner?
    private var probeTask: Task<Void, Never>?
    private var tick: UInt = 0
    private let decodeQueue = DispatchQueue(label: "tailscode.preview.decode", qos: .userInteractive)
    private var decoding = false
    private var pictureGeneration = 0
    private var isParked = false
    private var isShutDown = false
    private var announced = ""

    private var jpeg: Data?
    private var pictureSize: (width: Int, height: Int)?

    private let faces = gtk_stack_new()!
    private(set) var lenses: PreviewLenses!

    private let askBox = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
    private let hostEntry = gtk_entry_new()!
    private let folderEntry = gtk_entry_new()!
    private let passwordEntry = gtk_entry_new()!
    private let reasonLabel = Gtk.label("", css: "dim", wrap: true, selectable: false)
    private let hostLabel = Gtk.label("", css: "dim", selectable: false)

    private let setupHeading = Gtk.label("", css: "video-heading", wrap: true, selectable: false)
    private let checklist = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
    private var drawnChecklist: [PreviewChecklistRow] = []

    private let statusLabel = Gtk.label("", css: "preview-status", wrap: true, selectable: false)
    private let retryPassword = gtk_entry_new()!
    private let statusBanner = PreviewBanner()

    private let picture = gtk_picture_new()!
    private let frame = gtk_aspect_frame_new(0.5, 0.5, 0.5, 0)!
    private let reconnectChip = Gtk.label("", css: "preview-chip", selectable: false)
    private let banner = PreviewBanner()
    private let lightChip: UnsafeMutablePointer<GtkWidget>
    private let darkChip: UnsafeMutablePointer<GtkWidget>
    private let copyChip: UnsafeMutablePointer<GtkWidget>
    private let touchChip: UnsafeMutablePointer<GtkWidget>
    private let homeChip: UnsafeMutablePointer<GtkWidget>
    private let keysChip: UnsafeMutablePointer<GtkWidget>
    private let lockChip: UnsafeMutablePointer<GtkWidget>
    private let rotateChip: UnsafeMutablePointer<GtkWidget>
    private let switcherChip: UnsafeMutablePointer<GtkWidget>
    private let volumeUpChip: UnsafeMutablePointer<GtkWidget>
    private let volumeDownChip: UnsafeMutablePointer<GtkWidget>
    private let siriChip: UnsafeMutablePointer<GtkWidget>
    private let poseChip: UnsafeMutablePointer<GtkWidget>
    private let sideChip: UnsafeMutablePointer<GtkWidget>
    private let crease = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private let poseScale = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 180, 15)!
    private let poseRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
    private let touchGroup = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
    private let deviceGroup = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
    private let extraGroup = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
    private var rotateStep = 0
    private var poseAngle = 180.0
    private let touchNote = Gtk.label("", css: "preview-chip", selectable: false)
    private let touchLayer = PreviewTouchLayer()
    private var touchOn = PreviewTouchPreference.isOn()
    private(set) var keysOn = false
    private var touchUnsupported = false
    private var noteTicket = 0
    private var shownSurface: PreviewTouchSurface?

    init(target: PreviewTarget?, fixedHost: String? = nil, runs: Bool = true) {
        slot = PreviewSlot(target: target)
        self.fixedHost = fixedHost
        lightChip = Self.iconChip("weather-clear-symbolic", Localized.text("Light"))
        darkChip = Self.iconChip("weather-clear-night-symbolic", Localized.text("Dark"))
        copyChip = Self.iconChip("edit-copy-symbolic", Localized.text("Copy picture"))
        touchChip = Self.iconChip("input-touchpad-symbolic", Localized.text("Touch"))
        homeChip = Self.iconChip("go-home-symbolic", Localized.text("Home"))
        keysChip = Self.iconChip("input-keyboard-symbolic", Localized.text("Keys"))
        lockChip = Self.iconChip("system-lock-screen-symbolic", Localized.text("Lock"))
        rotateChip = Self.iconChip("object-rotate-left-symbolic", Localized.text("Turn"))
        switcherChip = Self.iconChip("view-grid-symbolic", Localized.text("Switcher"))
        volumeUpChip = Self.iconChip("audio-volume-high-symbolic", Localized.text("Volume up"))
        volumeDownChip = Self.iconChip("audio-volume-low-symbolic", Localized.text("Volume down"))
        siriChip = Self.iconChip("audio-input-microphone-symbolic", Localized.text("Siri"))
        poseChip = Self.iconChip("zoom-fit-best-symbolic", Localized.text("Pose"))
        sideChip = Self.iconChip("system-shutdown-symbolic", Localized.text("Side button"))
        clock.pane = self
        buildRoot()
        wireControls()
        if let target {
            runsRunner = runs
            if runs { startRunner(for: target) }
        }
        render()
    }

    deinit {
        liftTick()
    }

    private var runsRunner = true

    var target: PreviewTarget? { slot.target }
    var isAsking: Bool { slot.isAsking }

    private func buildRoot() {
        Gtk.addClass(root, "canvas")
        Gtk.addClass(root, "preview-pane")
        gtk_widget_set_hexpand(root, 1)
        gtk_widget_set_vexpand(root, 1)
        gtk_widget_set_hexpand(faces, 1)
        gtk_widget_set_vexpand(faces, 1)
        gtk_stack_set_transition_type(op(faces), GTK_STACK_TRANSITION_TYPE_NONE)
        gtk_stack_set_hhomogeneous(op(faces), 0)
        gtk_stack_set_vhomogeneous(op(faces), 0)
        gtk_stack_add_named(op(faces), buildAsk(), Face.ask.rawValue)
        gtk_stack_add_named(op(faces), buildSetup(), Face.setup.rawValue)
        gtk_stack_add_named(op(faces), buildStatus(), Face.status.rawValue)
        gtk_stack_add_named(op(faces), buildLive(), Face.live.rawValue)
        gtk_box_append(ptr(root), faces)
    }

    private static func iconChip(
        _ icon: String, _ spoken: String
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new_from_icon_name(icon)!
        Gtk.addClass(button, "preview-chip")
        Gtk.addClass(button, "preview-glyph")
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        gtk_widget_set_size_request(button, 36, -1)
        tailscode_set_accessible_label(button, spoken)
        Tip.set(button, spoken)
        return button
    }

    private func buildAsk() -> UnsafeMutablePointer<GtkWidget> {
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_hexpand(scroller, 1)
        gtk_widget_set_vexpand(scroller, 1)
        gtk_widget_set_valign(askBox, GTK_ALIGN_CENTER)
        gtk_widget_set_halign(askBox, GTK_ALIGN_CENTER)
        gtk_widget_set_size_request(askBox, 460, -1)
        Gtk.margins(askBox, 24)

        let hero = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 20)
        gtk_widget_set_halign(hero, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(hero), welcomeDevice())
        let copy = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_widget_set_valign(copy, GTK_ALIGN_CENTER)
        gtk_widget_set_hexpand(copy, 1)
        let heading = Gtk.label(Localized.text("Preview"), css: "preview-welcome-title", selectable: false)
        let alpha = BetaBadge(feature: .device) { [weak self] in
            guard let self else { return [] }
            return [self.slot.state.line, self.slot.target?.address ?? "No Mac"]
        }
        let badgeRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_halign(badgeRow, GTK_ALIGN_START)
        gtk_box_append(ptr(badgeRow), alpha.widget)
        let subtitle = Gtk.label(
            Localized.text("The Mac's apps, and its iPhone Duo, on this screen."),
            css: "preview-welcome-sub", wrap: true, selectable: false)
        Self.capWidth(subtitle, 30)
        let note = Gtk.label(
            Localized.text("Real touch, real buttons. Over Tailscale."),
            css: "preview-welcome-note", wrap: true, selectable: false)
        Self.capWidth(note, 32)
        for child in [heading, badgeRow, subtitle, note] { gtk_box_append(ptr(copy), child) }
        gtk_box_append(ptr(hero), copy)

        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.addClass(card, "preview-welcome-card")
        let macLabel = Gtk.label(Localized.text("The Mac"), css: "preview-field-label", selectable: false)
        gtk_entry_set_placeholder_text(ptr(hostEntry), Localized.text("Mac address or Tailscale name"))
        gtk_entry_set_placeholder_text(ptr(folderEntry), Localized.text("Folder of an app on the Mac"))
        gtk_entry_set_visibility(ptr(passwordEntry), 0)
        gtk_entry_set_placeholder_text(ptr(passwordEntry), Localized.text("Password"))
        gtk_entry_set_icon_from_icon_name(ptr(hostEntry), GTK_ENTRY_ICON_PRIMARY, "network-wireless-symbolic")
        gtk_entry_set_icon_from_icon_name(ptr(folderEntry), GTK_ENTRY_ICON_PRIMARY, "folder-symbolic")
        gtk_entry_set_icon_from_icon_name(ptr(passwordEntry), GTK_ENTRY_ICON_PRIMARY, "changes-prevent-symbolic")
        for field in [hostEntry, folderEntry, passwordEntry] {
            Gtk.addClass(field, "preview-entry")
            gtk_widget_set_hexpand(field, 1)
            Gtk.connect(UnsafeMutableRawPointer(field), "activate") { [weak self] in
                self?.submit()
            }
        }
        gtk_widget_set_visible(passwordEntry, 0)
        gtk_widget_set_visible(reasonLabel, 0)
        Self.capWidth(reasonLabel, 40)
        if let fixedHost {
            gtk_label_set_text(op(hostLabel), PreviewAccessStore.access(host: fixedHost)?.label ?? fixedHost)
            gtk_widget_set_visible(hostEntry, 0)
        } else {
            gtk_widget_set_visible(hostLabel, 0)
            let known = PreviewAccessStore.all()
            if known.count == 1, let only = known.first { gtk_editable_set_text(op(hostEntry), only.host) }
        }
        let folderLabel = Gtk.label(
            Localized.text("App folder (only for an app preview)"), css: "preview-field-label", selectable: false)
        for child in [macLabel, hostLabel, hostEntry, folderLabel, folderEntry, passwordEntry, reasonLabel] {
            gtk_box_append(ptr(card), child)
        }

        let buttons = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(
            ptr(buttons),
            actionButton(
                Localized.text("Open the iPhone Duo"), icon: "phone-symbolic", primary: true
            ) { [weak self] in self?.useDevice() })
        gtk_box_append(
            ptr(buttons),
            actionButton(
                Localized.text("Preview an app"), icon: "media-playback-start-symbolic", primary: false
            ) { [weak self] in self?.submit() })

        let features = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        gtk_widget_set_halign(features, GTK_ALIGN_CENTER)
        for (icon, word) in [
            ("go-home-symbolic", "Home"), ("view-grid-symbolic", "Switcher"),
            ("audio-volume-high-symbolic", "Volume"), ("object-rotate-left-symbolic", "Turn"),
            ("zoom-fit-best-symbolic", "Fold"),
        ] {
            gtk_box_append(ptr(features), welcomeFeature(icon, Localized.text(word)))
        }

        let hint = Gtk.label(
            Localized.text("Enter opens the Duo. The folder is only for an app preview."),
            css: "dim", wrap: true, selectable: false)
        Self.capWidth(hint, 44)
        for child in [hero, card, buttons, features, hint] { gtk_box_append(ptr(askBox), child) }
        gtk_scrolled_window_set_child(op(scroller), askBox)
        return scroller
    }

    /// The small Duo drawn beside the welcome words: a dark frame, a lit screen, a crease.
    private func welcomeDevice() -> UnsafeMutablePointer<GtkWidget> {
        let frame = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(frame, "preview-welcome-device")
        gtk_widget_set_size_request(frame, 176, 136)
        let overlay = gtk_overlay_new()!
        let screen = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(screen, "preview-welcome-screen")
        gtk_widget_set_hexpand(screen, 1)
        gtk_widget_set_vexpand(screen, 1)
        let time = Gtk.label("9:41", css: "preview-welcome-time", selectable: false)
        gtk_widget_set_halign(time, GTK_ALIGN_END)
        gtk_widget_set_valign(time, GTK_ALIGN_START)
        Gtk.margins(time, top: 8, bottom: 0, leading: 0, trailing: 10)
        gtk_box_append(ptr(screen), time)
        let name = Gtk.label("iPhone Duo", css: "preview-welcome-device-name", selectable: false)
        gtk_widget_set_valign(name, GTK_ALIGN_CENTER)
        gtk_widget_set_halign(name, GTK_ALIGN_CENTER)
        gtk_widget_set_vexpand(name, 1)
        gtk_box_append(ptr(screen), name)
        let dots = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_widget_set_halign(dots, GTK_ALIGN_CENTER)
        Gtk.margins(dots, top: 0, bottom: 10)
        for _ in 0..<3 {
            let dot = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            Gtk.addClass(dot, "preview-welcome-dot")
            gtk_widget_set_size_request(dot, 12, 12)
            gtk_box_append(ptr(dots), dot)
        }
        gtk_box_append(ptr(screen), dots)
        let crease = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(crease, "preview-welcome-crease")
        gtk_widget_set_size_request(crease, 1, -1)
        gtk_widget_set_halign(crease, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(crease, GTK_ALIGN_FILL)
        gtk_overlay_set_child(op(overlay), screen)
        gtk_overlay_add_overlay(op(overlay), crease)
        gtk_box_append(ptr(frame), overlay)
        return frame
    }

    private func welcomeFeature(
        _ icon: String, _ word: String
    ) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        gtk_widget_set_valign(row, GTK_ALIGN_CENTER)
        if let image = gtk_image_new_from_icon_name(icon) {
            Gtk.addClass(image, "preview-feature-icon")
            gtk_box_append(ptr(row), image)
        }
        let label = Gtk.label(word, css: "preview-feature-word", selectable: false)
        gtk_box_append(ptr(row), label)
        return row
    }

    private func actionButton(
        _ title: String, icon: String, primary: Bool, action: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, primary ? "preview-primary" : "preview-secondary")
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 7)
        gtk_widget_set_halign(row, GTK_ALIGN_CENTER)
        if let image = gtk_image_new_from_icon_name(icon) {
            Gtk.addClass(image, "preview-action-icon")
            gtk_box_append(ptr(row), image)
        }
        let label = Gtk.label(title, css: "preview-action-label", selectable: false)
        gtk_box_append(ptr(row), label)
        gtk_button_set_child(UnsafeMutableRawPointer(button).assumingMemoryBound(to: GtkButton.self), row)
        tailscode_set_accessible_label(button, title)
        Tip.set(button, title)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { Gtk.onMain(action) }
        return button
    }

    private func buildSetup() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 14)
        gtk_widget_set_halign(column, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(column, GTK_ALIGN_CENTER)
        gtk_widget_set_hexpand(column, 1)
        Gtk.margins(column, 24)
        Self.capWidth(setupHeading, 30)
        gtk_box_append(ptr(column), setupHeading)
        gtk_box_append(ptr(column), checklist)
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_EXTERNAL, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_child(op(scroller), column)
        gtk_scrolled_window_set_propagate_natural_height(op(scroller), 0)
        return scroller
    }

    private func buildStatus() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 12)
        gtk_widget_set_halign(column, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(column, GTK_ALIGN_CENTER)
        gtk_widget_set_size_request(column, 260, -1)
        Gtk.margins(column, 24)
        Self.capWidth(statusLabel, 40)
        gtk_label_set_justify(op(statusLabel), GTK_JUSTIFY_CENTER)
        gtk_label_set_xalign(op(statusLabel), 0.5)
        gtk_entry_set_visibility(ptr(retryPassword), 0)
        gtk_entry_set_placeholder_text(ptr(retryPassword), Localized.text("Password"))
        Gtk.addClass(retryPassword, "preview-entry")
        gtk_widget_set_visible(retryPassword, 0)
        Gtk.connect(UnsafeMutableRawPointer(retryPassword), "activate") { [weak self] in
            self?.retryWithPassword()
        }
        gtk_box_append(ptr(column), statusLabel)
        gtk_box_append(ptr(column), retryPassword)
        gtk_box_append(ptr(column), statusBanner.widget)
        statusBanner.onAsk = { [weak self] in self?.askAgent() }
        return column
    }

    private func buildLive() -> UnsafeMutablePointer<GtkWidget> {
        let look = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(look, "preview-portal")
        gtk_widget_set_hexpand(look, 1)
        gtk_widget_set_vexpand(look, 1)
        let stage = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(stage, 1)
        gtk_widget_set_vexpand(stage, 1)
        gtk_box_append(ptr(look), stage)
        let context = PreviewLensContext(
            runner: { [weak self] in self?.runner }, livePicture: { [weak self] in self?.jpeg },
            ask: { [weak self] words in self?.onAskAgent?(words) }, tasks: LensTasks())
        let inspecting = PreviewInspectModel(context: context)

        gtk_picture_set_content_fit(op(picture), GTK_CONTENT_FIT_FILL)
        gtk_picture_set_can_shrink(op(picture), 1)
        gtk_widget_set_hexpand(picture, 1)
        gtk_widget_set_vexpand(picture, 1)

        let overlay = gtk_overlay_new()!
        Gtk.addClass(overlay, "preview-picture")
        Gtk.addClass(overlay, "preview-device")
        gtk_widget_set_overflow(overlay, GTK_OVERFLOW_HIDDEN)
        gtk_overlay_set_child(op(overlay), picture)
        gtk_overlay_add_overlay(op(overlay), inspecting.outline)
        touchLayer.pictureSize = { [weak self] in self?.pictureSize }
        touchLayer.onNote = { [weak self] words in
            Gtk.onMain { [weak self] in self?.showTouchNote(words) }
        }
        touchLayer.onUnsupported = { [weak self] in
            Gtk.onMain { [weak self] in
                self?.touchUnsupported = true
                self?.refreshTouch()
            }
        }
        gtk_overlay_add_overlay(op(overlay), touchLayer.widget)
        gtk_widget_set_size_request(crease, 1, -1)
        gtk_widget_set_halign(crease, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(crease, GTK_ALIGN_FILL)
        Gtk.addClass(crease, "preview-crease")
        gtk_widget_set_visible(crease, 0)
        gtk_overlay_add_overlay(op(overlay), crease)

        gtk_widget_set_halign(touchNote, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(touchNote, GTK_ALIGN_START)
        gtk_widget_set_margin_top(touchNote, 48)
        gtk_widget_set_visible(touchNote, 0)
        gtk_overlay_add_overlay(op(overlay), touchNote)

        gtk_widget_set_halign(reconnectChip, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(reconnectChip, GTK_ALIGN_START)
        gtk_widget_set_margin_top(reconnectChip, 12)
        gtk_widget_set_visible(reconnectChip, 0)
        gtk_overlay_add_overlay(op(overlay), reconnectChip)

        gtk_widget_set_halign(banner.widget, GTK_ALIGN_FILL)
        gtk_widget_set_valign(banner.widget, GTK_ALIGN_END)
        gtk_widget_set_margin_start(banner.widget, 10)
        gtk_widget_set_margin_end(banner.widget, 10)
        gtk_widget_set_margin_bottom(banner.widget, 10)
        gtk_overlay_add_overlay(op(overlay), banner.widget)
        banner.onAsk = { [weak self] in self?.askAgent() }

        gtk_widget_set_hexpand(frame, 1)
        gtk_widget_set_vexpand(frame, 1)
        Gtk.margins(frame, top: 14, bottom: 6, leading: 14, trailing: 14)
        gtk_aspect_frame_set_child(op(frame), Gtk.roomless(overlay))
        gtk_box_append(ptr(stage), frame)

        let chips = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_halign(chips, GTK_ALIGN_CENTER)
        Gtk.margins(chips, top: 4, bottom: 12, leading: 12, trailing: 12)
        let appearance = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        gtk_box_append(ptr(appearance), lightChip)
        gtk_box_append(ptr(appearance), darkChip)
        gtk_box_append(ptr(chips), appearance)
        let actions = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        let rebuild = Self.iconChip("view-refresh-symbolic", Localized.text("Rebuild"))
        Gtk.connect(UnsafeMutableRawPointer(rebuild), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.rebuild() }
        }
        gtk_box_append(ptr(actions), rebuild)
        gtk_box_append(ptr(actions), copyChip)
        gtk_box_append(ptr(chips), actions)
        for chip in [touchChip, keysChip] {
            gtk_box_append(ptr(touchGroup), chip)
        }
        gtk_widget_set_visible(touchGroup, 0)
        gtk_box_append(ptr(chips), touchGroup)
        for group in [appearance, actions, touchGroup] { gtk_widget_set_halign(group, GTK_ALIGN_CENTER) }
        gtk_box_append(ptr(stage), chips)
        for chip in [homeChip, switcherChip, lockChip, volumeUpChip, volumeDownChip] {
            gtk_box_append(ptr(deviceGroup), chip)
        }
        for chip in [siriChip, sideChip, rotateChip, poseChip] {
            gtk_box_append(ptr(extraGroup), chip)
        }
        for group in [deviceGroup, extraGroup] {
            gtk_widget_set_halign(group, GTK_ALIGN_CENTER)
            Gtk.margins(group, top: 0, bottom: 4, leading: 12, trailing: 12)
            gtk_widget_set_visible(group, 0)
            gtk_box_append(ptr(stage), group)
        }

        gtk_widget_set_size_request(poseScale, 180, -1)
        gtk_range_set_value(UnsafeMutablePointer<GtkRange>(op(poseScale)), 180)
        Gtk.addClass(poseScale, "preview-fold")
        let foldLabel = Gtk.label(Localized.text("Fold"), css: "dim", selectable: false)
        gtk_box_append(ptr(poseRow), foldLabel)
        gtk_box_append(ptr(poseRow), poseScale)
        gtk_widget_set_halign(poseRow, GTK_ALIGN_CENTER)
        Gtk.margins(poseRow, top: 0, bottom: 10, leading: 12, trailing: 12)
        gtk_widget_set_visible(poseRow, 0)
        gtk_box_append(ptr(stage), poseRow)
        let lenses = PreviewLenses(look: look, stageChips: chips, context: context, inspect: inspecting)
        self.lenses = lenses
        lenses.onLensChanged = { [weak self] in self?.refreshTouch() }
        return lenses.root
    }

    private func wireControls() {
        Gtk.connect(UnsafeMutableRawPointer(lightChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.choose(appearance: "light") }
        }
        Gtk.connect(UnsafeMutableRawPointer(darkChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.choose(appearance: "dark") }
        }
        Gtk.connect(UnsafeMutableRawPointer(copyChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.copyPicture() }
        }
        Gtk.connect(UnsafeMutableRawPointer(touchChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.toggleTouch() }
        }
        Gtk.connect(UnsafeMutableRawPointer(homeChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressHome() }
        }
        Gtk.connect(UnsafeMutableRawPointer(keysChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.setKeys(!(self?.keysOn ?? false)) }
        }
        Gtk.connect(UnsafeMutableRawPointer(lockChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressLock() }
        }
        Gtk.connect(UnsafeMutableRawPointer(rotateChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.turn() }
        }
        Gtk.connect(UnsafeMutableRawPointer(switcherChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressButton("switcher") }
        }
        Gtk.connect(UnsafeMutableRawPointer(volumeUpChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressButton("volumeUp") }
        }
        Gtk.connect(UnsafeMutableRawPointer(volumeDownChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressButton("volumeDown") }
        }
        Gtk.connect(UnsafeMutableRawPointer(siriChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressButton("siri") }
        }
        Gtk.connect(UnsafeMutableRawPointer(poseChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.nextPose() }
        }
        Gtk.connect(UnsafeMutableRawPointer(sideChip), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressButton("side") }
        }
        Gtk.connect(UnsafeMutableRawPointer(poseScale), "value-changed") { [weak self] in
            Gtk.onMain { [weak self] in self?.poseChanged() }
        }
        for (chip, name) in [
            (touchChip, "Touch"), (homeChip, "Home"), (keysChip, "Keys"), (lockChip, "Lock"),
            (rotateChip, "Turn"), (switcherChip, "Switcher"), (volumeUpChip, "Volume up"),
            (volumeDownChip, "Volume down"), (siriChip, "Siri"), (sideChip, "Side button"),
            (poseChip, "Pose"),
        ] {
            tailscode_set_accessible_label(chip, Localized.text(name))
        }
        paintTouchChips()
    }

    func focusPrompt() {
        guard slot.isAsking else { return }
        gtk_widget_grab_focus(fixedHost == nil ? hostEntry : folderEntry)
    }

    /// One line for the headless driver and the selftest: the phase, then what the pane shows.
    var summary: String {
        let size = pictureSize.map { " \($0.width)x\($0.height)" } ?? ""
        guard !slot.isAsking else { return "asking" }
        let state = slot.state
        switch face {
        case .ask: return "asking"
        case .setup: return "settingUp rows=\(slot.checklist.count)"
        case .status:
            if state.light == .broken { return "broken banner=\(statusBanner.problem)" }
            return "\(phaseWord(state.phase)) [\(state.line)]"
        case .live:
            if state.light == .broken { return "broken\(size) banner=\(banner.problem)" }
            return "\(phaseWord(state.phase))\(size)"
        }
    }

    private func phaseWord(_ phase: PreviewPhase) -> String {
        switch phase {
        case .connecting: return "connecting"
        case .settingUp: return "settingUp"
        case .starting: return "starting"
        case .live: return "live"
        case .reconnecting: return "reconnecting"
        case .failed: return "failed"
        }
    }

    var lastPictureJPEG: Data? { jpeg }
    var hasTick: Bool { tick != 0 }
    var isRunning: Bool { runner != nil && !isParked && !isShutDown }

    private var face: Face {
        if slot.isAsking { return .ask }
        let state = slot.state
        switch state.phase {
        case .settingUp: return .setup
        case .connecting: return .status
        case .starting, .live, .reconnecting: return pictureSize == nil ? .status : .live
        case .failed: return pictureSize != nil && state.session != nil ? .live : .status
        }
    }

    private func render() {
        let showing = face
        gtk_stack_set_visible_child_name(op(faces), showing.rawValue)
        switch showing {
        case .ask: break
        case .setup: renderSetup()
        case .status: renderStatus()
        case .live: renderLive()
        }
        announceIfChanged()
    }

    private func announceIfChanged() {
        let line = "\(slot.title)|\(slot.subtitle)|\(slot.light)|\(slot.target?.address ?? "")"
        guard line != announced else { return }
        announced = line
        onChange?()
    }

    private func renderSetup() {
        gtk_label_set_text(op(setupHeading), slot.state.line)
        let rows = slot.checklist
        guard rows != drawnChecklist else { return }
        drawnChecklist = rows
        Gtk.removeChildren(of: checklist)
        for row in rows { gtk_box_append(ptr(checklist), rowWidget(row)) }
    }

    private func rowWidget(_ row: PreviewChecklistRow) -> UnsafeMutablePointer<GtkWidget> {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        Gtk.addClass(line, "preview-row")
        let glyph = Gtk.label(glyph(for: row.state), css: glyphClass(for: row.state), selectable: false)
        gtk_widget_set_valign(glyph, GTK_ALIGN_START)
        gtk_widget_set_size_request(glyph, 18, -1)
        gtk_box_append(ptr(line), glyph)

        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_hexpand(words, 1)
        let heading = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let title = Gtk.label(row.title, css: "preview-row-title", wrap: true, selectable: false)
        Self.capWidth(title, 40)
        gtk_box_append(ptr(heading), title)
        if let tag = row.tag {
            let optional = Gtk.label(tag, css: "dim", selectable: false)
            gtk_widget_set_valign(optional, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(heading), optional)
        }
        gtk_box_append(ptr(words), heading)
        if let detail = row.detail {
            let detailLabel = Gtk.label(detail, css: "preview-row-detail", wrap: true, selectable: true)
            Self.capWidth(detailLabel, 44)
            gtk_box_append(ptr(words), detailLabel)
        }
        if row.working || row.state == .working, let progress = row.progress {
            let bar = gtk_progress_bar_new()!
            gtk_progress_bar_set_fraction(op(bar), min(1, max(0, progress)))
            Gtk.addClass(bar, "preview-progress")
            gtk_widget_set_margin_top(bar, 4)
            gtk_box_append(ptr(words), bar)
        }
        gtk_box_append(ptr(line), words)

        if row.state == .fixable, !row.working, let fix = row.fix {
            let button = Gtk.button(row.fixLabel ?? Localized.text("Fix it"), css: ["preview-chip"]) {
                [weak self] in
                Gtk.onMain { [weak self] in self?.runner?.runFix(fix) }
            }
            gtk_widget_set_valign(button, GTK_ALIGN_START)
            gtk_box_append(ptr(line), button)
        }
        return line
    }

    static func capWidth(_ label: UnsafeMutablePointer<GtkWidget>, _ characters: Int32) {
        gtk_label_set_max_width_chars(op(label), characters)
    }

    private func glyph(for state: DoctorCheck.State) -> String {
        switch state {
        case .ok: return "✓"
        case .working: return "…"
        case .needsYou: return "!"
        case .fixable: return "•"
        case .failed: return "✕"
        }
    }

    private func glyphClass(for state: DoctorCheck.State) -> String {
        switch state {
        case .ok: return "preview-ok"
        case .working, .fixable: return "dim"
        case .needsYou: return "preview-attention"
        case .failed: return "preview-bad"
        }
    }

    private func renderStatus() {
        let state = slot.state
        gtk_label_set_text(op(statusLabel), state.line)
        gtk_widget_set_visible(retryPassword, state.needsPassword ? 1 : 0)
        let broken = state.light == .broken
        gtk_widget_set_visible(statusBanner.widget, broken ? 1 : 0)
        if broken { statusBanner.show(headline: headline(of: state), problem: state.firstProblem) }
    }

    private func renderLive() {
        let state = slot.state
        let stale = state.phase == .reconnecting
        let changing = state.phase == .starting
        gtk_widget_set_opacity(picture, stale || changing ? 0.55 : 1)
        gtk_widget_set_visible(reconnectChip, stale || changing ? 1 : 0)
        gtk_label_set_text(op(reconnectChip), stale ? PreviewLight.stale.line : state.line)
        let broken = state.light == .broken
        gtk_widget_set_visible(banner.widget, broken ? 1 : 0)
        if broken { banner.show(headline: headline(of: state), problem: state.firstProblem) }
        renderAppearance()
        refreshTouch()
    }

    private func renderAppearance() {
        let dark = slot.appearance == "dark"
        Gtk.setTone(lightChip, dark ? nil : "preview-chip-on", from: ["preview-chip-on"])
        Gtk.setTone(darkChip, dark ? "preview-chip-on" : nil, from: ["preview-chip-on"])
    }

    private func headline(of state: PreviewState) -> String {
        state.lastBuild.map(PreviewReading.headline(of:)) ?? state.line
    }

    /// Picks a lens, when the pane is showing a picture to read another way. False otherwise, so
    /// a digit typed over the setup checklist is left for the window to use.
    @discardableResult
    func chooseLens(_ lens: PreviewLens) -> Bool {
        guard !slot.isAsking, face == .live else { return false }
        return lenses.select(lens)
    }

    func retheme() {
        lenses.retheme()
        touchLayer.retheme()
    }

    /// Lets go of what a lens has pinned on the picture. False when nothing was pinned.
    @discardableResult
    func escape() -> Bool {
        guard !slot.isAsking else { return false }
        return lenses.escape()
    }

    /// What the touch controls show and do right now, from the host's word on touch, the lens and
    /// the person's choice. Core decides; the pane draws it.
    var touchSurface: PreviewTouchSurface {
        PreviewTouchSurface.read(
            acceptsTouch: slot.state.acceptsTouch, unsupported: touchUnsupported, phase: slot.state.phase,
            lens: lenses?.current ?? .look, touchOn: touchOn)
    }

    private func refreshTouch() {
        guard !isParked, !isShutDown else { return }
        let surface = touchSurface
        if keysOn && !surface.keysSurvive { setKeys(false) }
        guard surface != shownSurface else { return }
        shownSurface = surface
        gtk_widget_set_visible(touchGroup, surface.showsChips ? 1 : 0)
        lenses?.setTouchChips(shown: surface.showsChips)
        gtk_widget_set_visible(deviceGroup, surface.showsChips ? 1 : 0)
        gtk_widget_set_visible(extraGroup, surface.showsChips ? 1 : 0)
        let isDuo = slot.state.session?.device.deviceType.localizedCaseInsensitiveContains("duo") == true
        gtk_widget_set_visible(poseRow, surface.showsChips && isDuo ? 1 : 0)
        gtk_widget_set_visible(crease, isDuo && slot.state.phase == .live ? 1 : 0)
        for chip in [
            homeChip, lockChip, rotateChip, switcherChip, volumeUpChip, volumeDownChip, siriChip, sideChip,
            poseChip,
        ] {
            gtk_widget_set_sensitive(chip, surface.homeEnabled ? 1 : 0)
        }
        touchLayer.setOperating(surface.pointerOperates)
        paintTouchChips()
    }

    private func letGoOfTouch() {
        touchLayer.suspend()
        shownSurface = nil
        setKeys(false)
    }

    private func toggleTouch() {
        touchOn.toggle()
        PreviewTouchPreference.set(touchOn)
        refreshTouch()
        paintTouchChips()
    }

    private func pressHome() {
        pressButton("home")
    }

    private func pressLock() {
        guard touchSurface.homeEnabled, let runner else { return }
        Task { try? await runner.sendTouch(.button("lock")) }
    }

    private func turn() {
        guard touchSurface.homeEnabled, let runner else { return }
        let values = ["portrait", "landscapeLeft", "portraitUpsideDown", "landscapeRight"]
        rotateStep = (rotateStep + 1) % values.count
        runner.setOrientation(values[rotateStep])
    }

    private func pressButton(_ button: String) {
        guard touchSurface.homeEnabled, let runner else { return }
        Task { try? await runner.sendTouch(.button(button)) }
    }

    private func nextPose() {
        guard touchSurface.homeEnabled, let runner else { return }
        poseAngle = poseAngle >= 180 ? 90 : (poseAngle > 0 ? 0 : 180)
        gtk_range_set_value(UnsafeMutablePointer<GtkRange>(op(poseScale)), poseAngle)
        runner.setHinge(poseAngle)
    }

    private func poseChanged() {
        guard touchSurface.homeEnabled, let runner else { return }
        let angle = gtk_range_get_value(UnsafeMutablePointer<GtkRange>(op(poseScale)))
        guard abs(angle - poseAngle) >= 0.5 else { return }
        poseAngle = angle
        runner.setHinge(angle)
    }

    func setKeys(_ on: Bool) {
        guard on != keysOn else { return }
        guard !on || touchSurface.keysSurvive else { return }
        keysOn = on
        if !on { touchLayer.flushTypingNow() }
        paintTouchChips()
    }

    /// Takes a key while Keys is on. False for a chord that belongs to the window.
    func forwardKey(_ chord: KeyChord) -> Bool {
        guard keysOn, let action = PreviewKeyReading.action(for: chord) else { return false }
        switch action {
        case .type(let character): touchLayer.type(character)
        case .key(let name): touchLayer.press(key: name)
        case .stopKeys: setKeys(false)
        case .cannotType: showTouchNote(PreviewKeyReading.cannotTypeWords)
        }
        return true
    }

    private func paintTouchChips() {
        Gtk.setTone(touchChip, touchOn ? "preview-chip-on" : nil, from: ["preview-chip-on"])
        Gtk.setTone(keysChip, keysOn ? "preview-chip-on" : nil, from: ["preview-chip-on"])
        tailscode_set_accessible_pressed(touchChip, touchOn ? 1 : 0)
        tailscode_set_accessible_pressed(keysChip, keysOn ? 1 : 0)
        Tip.set(
            touchChip,
            touchOn
                ? Localized.text("The pointer operates the app. Press to only watch.")
                : Localized.text("The pointer only watches. Press to operate the app."))
        Tip.set(homeChip, Localized.text("Send the Home button to the app"))
        Tip.set(lockChip, Localized.text("Press the hardware Lock button"))
        Tip.set(rotateChip, Localized.text("Turn the device to the next orientation"))
        Tip.set(switcherChip, Localized.text("Show the app switcher"))
        Tip.set(volumeUpChip, Localized.text("Press volume up"))
        Tip.set(volumeDownChip, Localized.text("Press volume down"))
        Tip.set(siriChip, Localized.text("Press and hold the side button for Siri"))
        Tip.set(poseChip, Localized.text("Fold the iPhone Duo to the next pose"))
        Tip.set(sideChip, Localized.text("Press the side button"))
        Tip.set(
            keysChip,
            keysOn
                ? Localized.text("Keys are going to the app. Press Esc to stop.")
                : Localized.text("Type into the app with the keyboard. Esc stops."))
    }

    private func showTouchNote(_ words: String) {
        gtk_label_set_text(op(touchNote), words)
        gtk_widget_set_visible(touchNote, 1)
        noteTicket += 1
        let ticket = noteTicket
        Gtk.after(4000) { [weak self] in
            guard let self, ticket == self.noteTicket else { return }
            gtk_widget_set_visible(self.touchNote, 0)
        }
    }

    var touchNoteText: String? {
        gtk_widget_get_visible(touchNote) != 0 ? gtk_label_get_text(op(touchNote)).map(String.init(cString:)) : nil
    }

    var touchChipsShown: Bool { gtk_widget_get_visible(touchGroup) != 0 }
    var touchTasks: Int { touchLayer.activeTasks }
    var touchIsOn: Bool { touchOn }
    var touchLayerView: PreviewTouchLayer { touchLayer }
    var touchChipWidgets: (touch: UnsafeMutablePointer<GtkWidget>, home: UnsafeMutablePointer<GtkWidget>, keys: UnsafeMutablePointer<GtkWidget>) {
        (touchChip, homeChip, keysChip)
    }

    func useTouchSink(_ sink: PreviewTouchSink?) {
        touchLayer.setSink(sink)
    }

    func toggleTouchForTest() {
        toggleTouch()
    }

    func pressHomeForTest() {
        pressHome()
    }

    var lens: PreviewLens { lenses.current }
    var lensSummary: String { lenses.summary }
    var lensTasks: Int { lenses.activeTasks + touchLayer.activeTasks }

    func driveLens(_ command: String) -> Bool {
        lenses.drive(command)
    }

    func handle(_ command: PreviewCommand) {
        guard !slot.isAsking else { return }
        switch command {
        case .toggleAppearance: choose(appearance: slot.nextAppearance)
        case .rebuild: rebuild()
        case .copyPicture: copyPicture()
        }
    }

    private func choose(appearance: String) {
        guard appearance != slot.appearance else { return }
        slot.appearance = appearance
        runner?.setAppearance(appearance)
        renderAppearance()
    }

    private func rebuild() {
        runner?.rebuild()
    }

    private func copyPicture() {
        guard let jpeg else { return }
        jpeg.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            tailscode_clipboard_set_image_png(base, gsize(jpeg.count))
        }
    }

    private func askAgent() {
        let problem = slot.state.firstProblem ?? slot.state.line
        let words = Localized.text(
            "The preview of %@ would not build. The first problem is: %@. Please fix it.",
            slot.target?.appName ?? slot.title, problem)
        onAskAgent?(words)
    }

    func submit() {
        let typedHost = fixedHost ?? text(of: hostEntry)
        let folder = text(of: folderEntry)
        guard !typedHost.isEmpty else {
            gtk_widget_grab_focus(hostEntry)
            return
        }
        guard !folder.isEmpty else {
            gtk_widget_grab_focus(folderEntry)
            return
        }
        let (host, typedPort) = Self.split(typedHost)
        let remembered = PreviewAccessStore.access(host: host)
        let access = PreviewAccess(
            host: host, port: typedPort ?? remembered?.port ?? PreviewAccess(host: host).port,
            name: remembered?.name)
        let typedPassword = gtk_editable_get_text(op(passwordEntry)).map(String.init(cString:)) ?? ""
        let stored = (try? secrets.value(for: access.secretKey)) ?? nil
        let password = typedPassword.isEmpty ? stored : typedPassword
        show(reason: PreviewReach.checking.line)
        probeTask?.cancel()
        probeTask = Task { [weak self] in
            let reach = await PreviewProbe.probe(access, password: password)
            Gtk.onMain { [weak self] in
                self?.probed(reach, access: access, folder: folder, typedPassword: typedPassword)
            }
        }
    }

    static func split(_ address: String) -> (host: String, port: Int?) {
        let parts = address.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let port = Int(parts[1]) else {
            return (address.trimmingCharacters(in: CharacterSet(charactersIn: ":")), nil)
        }
        return (parts[0], port)
    }

    private func useDevice() {
        let typedHost = fixedHost ?? text(of: hostEntry)
        guard !typedHost.isEmpty else {
            gtk_widget_grab_focus(hostEntry)
            return
        }
        let (host, typedPort) = Self.split(typedHost)
        let remembered = PreviewAccessStore.access(host: host)
        let access = PreviewAccess(
            host: host, port: typedPort ?? remembered?.port ?? PreviewAccess(host: host).port,
            name: remembered?.name)
        let typedPassword = gtk_editable_get_text(op(passwordEntry)).map(String.init(cString:)) ?? ""
        let stored = (try? secrets.value(for: access.secretKey)) ?? nil
        let password = typedPassword.isEmpty ? stored : typedPassword
        show(reason: PreviewReach.checking.line)
        probeTask?.cancel()
        probeTask = Task { [weak self] in
            let reach = await PreviewProbe.probe(access, password: password)
            Gtk.onMain { [weak self] in
                self?.probed(
                    reach, access: access, folder: "iPhone Duo", typedPassword: typedPassword,
                    deviceOnly: true)
            }
        }
    }

    private func probed(
        _ reach: PreviewReach, access: PreviewAccess, folder: String, typedPassword: String,
        deviceOnly: Bool = false
    ) {
        guard !isShutDown, slot.isAsking else { return }
        guard reach.isAnswering else {
            show(reason: reach.line)
            if reach.asksForPassword {
                gtk_widget_set_visible(passwordEntry, 1)
                gtk_widget_grab_focus(passwordEntry)
            }
            return
        }
        PreviewAccessStore.remember(access)
        if !typedPassword.isEmpty { try? secrets.setValue(typedPassword, for: access.secretKey) }
        show(reason: nil)
        let target = PreviewTarget(host: access.host, port: access.port, project: folder, deviceOnly: deviceOnly)
        if deviceOnly, let onOpenDevice {
            onOpenDevice(target)
            return
        }
        point(at: target)
    }

    private func show(reason: String?) {
        gtk_widget_set_visible(reasonLabel, reason == nil ? 0 : 1)
        gtk_label_set_text(op(reasonLabel), reason ?? "")
    }

    private func text(of entry: UnsafeMutablePointer<GtkWidget>) -> String {
        (gtk_editable_get_text(op(entry)).map(String.init(cString:)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func retryWithPassword() {
        guard let target = slot.target else { return }
        let typed = gtk_editable_get_text(op(retryPassword)).map(String.init(cString:)) ?? ""
        guard !typed.isEmpty else { return }
        try? secrets.setValue(typed, for: target.access.secretKey)
        gtk_editable_set_text(op(retryPassword), "")
        point(at: target)
    }

    func point(at target: PreviewTarget) {
        endRun()
        slot.point(at: target)
        resetPicture()
        startRunner(for: target)
        render()
    }

    func ask() {
        endRun()
        slot.ask()
        resetPicture()
        gtk_editable_set_text(op(folderEntry), slot.draft)
        render()
        focusPrompt()
    }

    private func startRunner(for target: PreviewTarget) {
        guard runsRunner else { return }
        let password = (try? secrets.value(for: target.access.secretKey)) ?? nil
        guard let config = target.access.config(password: password) else {
            var failed = PreviewState()
            failed.phase = .failed(PreviewReach.unreachable(target.access.address).line)
            slot.apply(failed)
            return
        }
        let runner = PreviewRunner(target: target, config: config, clock: clock)
        self.runner = runner
        touchLayer.setSink { try await runner.sendTouch($0) }
        guard !isParked, !isShutDown else { return }
        begin(runner)
    }

    private func begin(_ runner: PreviewRunner) {
        runner.start()
        lifetime.add { runner.stop() }
        lifetime.add { [weak self] in self?.liftTick() }
        arm()
    }

    private func endRun() {
        pictureGeneration += 1
        decoding = false
        lifetime.cancelAll()
        letGoOfTouch()
        touchLayer.setSink(nil)
        touchUnsupported = false
        lenses.reset()
        runner = nil
    }

    func park() {
        guard !isParked else { return }
        isParked = true
        lifetime.cancelAll()
        letGoOfTouch()
        lenses.suspend()
        probeTask?.cancel()
    }

    func unpark() {
        guard isParked else { return }
        isParked = false
        refreshTouch()
        guard !isShutDown, let runner else { return }
        begin(runner)
        lenses.resume()
    }

    func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        pictureGeneration += 1
        decoding = false
        probeTask?.cancel()
        probeTask = nil
        lifetime.cancelAll()
        letGoOfTouch()
        touchLayer.setSink(nil)
        lenses.suspend()
        runner = nil
        clock.pane = nil
    }

    /// The window's keyboard went to another pane: this one stops forwarding keys.
    func focusLost() {
        setKeys(false)
    }

    fileprivate func wake() {
        guard runner != nil else { return }
        arm()
    }

    private func arm() {
        guard tick == 0, runner != nil, !isParked, !isShutDown else { return }
        g_object_ref(UnsafeMutableRawPointer(root))
        tick = UInt(
            tailscode_add_tick(
                root,
                { raw in
                    guard let raw else { return }
                    Unmanaged<PreviewPane>.fromOpaque(raw).takeUnretainedValue().step()
                }, Unmanaged.passUnretained(self).toOpaque()))
        if tick == 0 { g_object_unref(UnsafeMutableRawPointer(root)) }
    }

    private func liftTick() {
        guard tick != 0 else { return }
        tailscode_remove_tick(root, guint(tick))
        tick = 0
        g_object_unref(UnsafeMutableRawPointer(root))
    }

    /// One frame of the pane's whole work: the newest state, then the newest picture decoded on its
    /// own queue, then the clock off the display once the stream has gone quiet. A decode already
    /// in flight takes no second picture, so the newest frame wins and nothing queues.
    private func step() {
        guard let runner else {
            liftTick()
            return
        }
        if let state = runner.states.take() { apply(state) }
        if runner.pictures.isDirty, !decoding, let newest = runner.pictures.take() {
            decoding = true
            let generation = pictureGeneration
            decodeQueue.async { [weak self] in
                let pixbufBits: UInt = newest.jpeg.withUnsafeBytes { buffer in
                    guard let base = buffer.baseAddress,
                        let pixbuf = tailscode_pixbuf_from_jpeg(base, gsize(newest.jpeg.count))
                    else { return 0 }
                    return UInt(bitPattern: UnsafeMutableRawPointer(pixbuf))
                }
                Gtk.onMain { [weak self] in
                    guard let self else {
                        if pixbufBits != 0, let raw = UnsafeMutableRawPointer(bitPattern: pixbufBits) {
                            g_object_unref(raw)
                        }
                        return
                    }
                    self.decoding = false
                    guard pixbufBits != 0, let pixbuf = UnsafeMutableRawPointer(bitPattern: pixbufBits)
                    else { return }
                    guard let texture = tailscode_texture_from_pixbuf(OpaquePointer(pixbuf)) else {
                        g_object_unref(pixbuf)
                        return
                    }
                    g_object_unref(pixbuf)
                    let bits = UInt(bitPattern: UnsafeMutableRawPointer(texture))
                    guard let size = Gtk.textureSize(bits: bits), self.pictureGeneration == generation else {
                        if let raw = UnsafeMutableRawPointer(bitPattern: bits) { g_object_unref(raw) }
                        return
                    }
                    self.adopt(bits: bits, size: size, jpeg: newest.jpeg)
                }
            }
        }
        if !runner.states.isDirty, !runner.pictures.isDirty, !decoding { liftTick() }
    }

    private func apply(_ state: PreviewState) {
        slot.apply(state)
        render()
        lenses.stateArrived(state)
    }

    /// Decodes a JPEG into the picture the pane shows. A bad frame keeps the last good one, which
    /// is the whole point of a preview that outlives a broken build.
    @discardableResult
    private func adopt(bits: UInt, size: (width: Int, height: Int), jpeg bytes: Data) -> Bool {
        Gtk.replacePicture(of: picture, bits: bits)
        if let raw = UnsafeMutableRawPointer(bitPattern: bits) { g_object_unref(raw) }
        jpeg = bytes
        if pictureSize?.width != size.width || pictureSize?.height != size.height {
            gtk_aspect_frame_set_ratio(op(frame), Float(size.width) / Float(size.height))
        }
        pictureSize = size
        render()
        return true
    }

    @discardableResult
    private func adopt(_ bytes: Data) -> Bool {
        let bits: UInt = bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress,
                let texture = tailscode_texture_from_bytes(base, gsize(bytes.count))
            else { return 0 }
            return UInt(bitPattern: UnsafeMutableRawPointer(texture))
        }
        guard bits != 0, let size = Gtk.textureSize(bits: bits) else { return false }
        return adopt(bits: bits, size: size, jpeg: bytes)
    }

    private func resetPicture() {
        pictureGeneration += 1
        decoding = false
        gtk_picture_set_paintable(op(picture), nil)
        jpeg = nil
        pictureSize = nil
    }

    func freeze() {
        endRun()
    }

    func discardPicture() {
        resetPicture()
        render()
    }

    func applyForTest(_ state: PreviewState, jpeg bytes: Data? = nil) {
        if let bytes { adopt(bytes) }
        apply(state)
    }
}

/// The wake-up the runner is given: a drain request from any thread becomes one frame tick on the
/// main loop, and nothing else. It holds the pane weakly, so a runner outliving its pane for a
/// moment wakes nothing.
private final class PreviewClock: HostClock, @unchecked Sendable {
    nonisolated(unsafe) weak var pane: PreviewPane?

    func now() -> TimeInterval { Double(g_get_monotonic_time()) / 1_000_000 }

    func requestDrain() {
        Gtk.onMain { [weak self] in self?.pane?.wake() }
    }
}

/// What a failed build looks like over a picture: the headline, the first problem in mono ink, and
/// the one button that hands it to the agent.
final class PreviewBanner: @unchecked Sendable {
    let widget = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
    var onAsk: (@Sendable () -> Void)?
    private let headline = Gtk.label("", css: "preview-banner-title", wrap: true, selectable: false)
    private let problemLabel = Gtk.label("", css: "preview-problem", wrap: true, selectable: true)
    private(set) var problem = ""

    init() {
        Gtk.addClass(widget, "preview-banner")
        gtk_widget_set_visible(widget, 0)
        let ask = Gtk.button(Localized.text("Ask the agent to fix it"), css: ["preview-chip"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.onAsk?() }
        }
        gtk_widget_set_halign(ask, GTK_ALIGN_START)
        if let child = gtk_button_get_child(ptr(ask)) {
            gtk_label_set_wrap(op(child), 1)
            gtk_label_set_wrap_mode(op(child), PANGO_WRAP_WORD_CHAR)
            gtk_label_set_max_width_chars(op(child), 14)
            gtk_label_set_justify(op(child), GTK_JUSTIFY_CENTER)
        }
        PreviewPane.capWidth(headline, 30)
        PreviewPane.capWidth(problemLabel, 36)
        gtk_box_append(ptr(widget), headline)
        gtk_box_append(ptr(widget), problemLabel)
        gtk_box_append(ptr(widget), ask)
    }

    func show(headline text: String, problem line: String?) {
        gtk_label_set_text(op(headline), text)
        problem = line ?? ""
        gtk_label_set_text(op(problemLabel), problem)
        gtk_widget_set_visible(problemLabel, problem.isEmpty ? 0 : 1)
    }
}
