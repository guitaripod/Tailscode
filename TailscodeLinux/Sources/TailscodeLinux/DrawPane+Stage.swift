import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension DrawPane {
    /// The stage: one canvas, two faces. Empty is the machine's most recent picture held dimmed
    /// behind four starter ideas; the other face is a frame of exactly the picture's shape holding
    /// a stack of three things that are never rebuilt while a job runs — the machine's sketch, the
    /// finished picture, and the picture held dimmed while the machine thinks. Which one shows is
    /// a decision about visibility, not about layout, so nothing moves when a render lands.
    func buildStage() {
        Gtk.addClass(backdrop, "studio-backdrop")
        gtk_widget_set_hexpand(backdrop, 1)
        gtk_widget_set_vexpand(backdrop, 1)
        Gtk.addClass(emptyOverlay, "studio-drop")
        gtk_widget_set_overflow(emptyOverlay, GTK_OVERFLOW_HIDDEN)
        gtk_overlay_set_child(op(emptyOverlay), backdrop)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        gtk_widget_set_valign(column, GTK_ALIGN_CENTER)
        gtk_widget_set_halign(column, GTK_ALIGN_CENTER)
        Gtk.margins(column, leading: 20, trailing: 20)
        gtk_label_set_text(op(emptyTitle), StudioWords.dropTitle)
        gtk_label_set_xalign(op(emptyTitle), 0.5)
        gtk_label_set_ellipsize(op(emptyTitle), PANGO_ELLIPSIZE_NONE)
        gtk_label_set_wrap(op(emptyTitle), 1)
        gtk_label_set_justify(op(emptyTitle), GTK_JUSTIFY_CENTER)
        gtk_label_set_max_width_chars(op(emptyTitle), 48)
        gtk_label_set_text(op(emptyBody), StudioWords.dropBody)
        gtk_label_set_xalign(op(emptyBody), 0.5)
        gtk_label_set_justify(op(emptyBody), GTK_JUSTIFY_CENTER)
        gtk_box_append(ptr(column), emptyTitle)
        gtk_box_append(ptr(column), emptyBody)
        let grid = buildStarters()
        starters = grid
        gtk_box_append(ptr(column), grid)
        gtk_overlay_add_overlay(op(emptyOverlay), column)
        emptyColumn = column

        gtk_aspect_frame_set_child(op(frame), Gtk.roomless(art))
        gtk_widget_set_hexpand(frame, 1)
        gtk_widget_set_vexpand(frame, 1)
        gtk_widget_set_hexpand(art, 1)
        gtk_widget_set_vexpand(art, 1)
        gtk_widget_set_overflow(art, GTK_OVERFLOW_HIDDEN)
        Gtk.addClass(art, "studio-art")
        gtk_stack_set_transition_type(op(art), GTK_STACK_TRANSITION_TYPE_NONE)
        gtk_stack_set_hhomogeneous(op(art), 1)
        gtk_stack_set_vhomogeneous(op(art), 1)

        gtk_picture_set_content_fit(op(sketchPicture), GTK_CONTENT_FIT_FILL)
        gtk_widget_set_hexpand(sketchPicture, 1)
        gtk_widget_set_vexpand(sketchPicture, 1)
        Gtk.setHidden(sketchPicture, true)
        gtk_overlay_set_child(op(sketchOverlay), sketchPicture)
        gtk_widget_set_halign(sketchBadge, GTK_ALIGN_START)
        gtk_widget_set_valign(sketchBadge, GTK_ALIGN_START)
        Gtk.margins(sketchBadge, top: 10, leading: 10)
        gtk_widget_set_can_target(sketchBadge, 0)
        gtk_label_set_ellipsize(op(sketchBadge), PANGO_ELLIPSIZE_NONE)
        gtk_overlay_add_overlay(op(sketchOverlay), sketchBadge)
        Tip.set(sketchOverlay, ImageGenPreviewWords.note)

        for child in [mainSlot, heldSlot] {
            gtk_widget_set_hexpand(child, 1)
            gtk_widget_set_vexpand(child, 1)
        }
        gtk_stack_add_named(op(art), sketchOverlay, "sketch")
        gtk_stack_add_named(op(art), mainSlot, "main")
        gtk_stack_add_named(op(art), heldSlot, "held")

        gtk_stack_add_named(op(faces), emptyOverlay, "empty")
        gtk_stack_add_named(op(faces), frame, "picture")
        gtk_widget_set_hexpand(faces, 1)
        gtk_widget_set_vexpand(faces, 1)
        gtk_box_append(ptr(shell.content), faces)

        Gtk.acceptFileDrops(on: shell.root) { [weak self] paths in
            Gtk.onMain { [weak self] in self?.dropOnStage(paths) }
        }
        Gtk.onRightClick(shell.root) { [weak self] x, y in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.presentStageMenu(on: self.shell.root, x: x, y: y)
            }
        }
        shell.onResize = { [weak self] _, height in
            Gtk.onMain { [weak self] in self?.stageResized(height: height) }
        }
    }

    /// A stage too short to hold four starter cards under its sentence shows the sentence alone:
    /// the starters are an invitation, and an invitation that is cut off at the bottom of the
    /// stage is clutter. The stage's size does not depend on them, so hiding them cannot loop.
    func stageResized(height: Double) {
        let fits: gboolean = height >= 420 ? 1 : 0
        gtk_widget_set_visible(starters, fits)
        gtk_widget_set_visible(emptyBody, fits)
    }

    /// Four briefs that are known to come back right. They fill the words rather than sending
    /// anything: an empty stage argues for itself and then hands over something to press.
    private func buildStarters() -> UnsafeMutablePointer<GtkWidget> {
        let examples = ImageGenBrief.starters
        starterIDs = examples.map(\.id)
        let grid = gtk_flow_box_new()!
        gtk_flow_box_set_selection_mode(op(grid), GTK_SELECTION_NONE)
        gtk_flow_box_set_max_children_per_line(op(grid), 2)
        gtk_flow_box_set_min_children_per_line(op(grid), 1)
        gtk_flow_box_set_row_spacing(op(grid), 8)
        gtk_flow_box_set_column_spacing(op(grid), 8)
        gtk_flow_box_set_homogeneous(op(grid), 1)
        gtk_widget_set_halign(grid, GTK_ALIGN_CENTER)
        gtk_widget_set_margin_top(grid, 14)
        for example in examples {
            let prompt = example.prompt
            let aspect = example.aspect
            let card = gtk_button_new()!
            Gtk.addClass(card, "draw-example")
            let lines = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
            let name = Gtk.label(example.title, css: "draw-example-title", selectable: false)
            let detail = Gtk.label(example.detail, css: "draw-example-detail", wrap: true, selectable: false)
            gtk_label_set_max_width_chars(op(detail), 30)
            gtk_box_append(ptr(lines), name)
            gtk_box_append(ptr(lines), detail)
            if example.detail.isEmpty { Gtk.setHidden(detail, true) }
            gtk_button_set_child(ptr(card), lines)
            Tip.set(card, ImageGenWords.scaffoldHint)
            Gtk.connect(UnsafeMutableRawPointer(card), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    self?.studio.choose(aspect: aspect)
                    self?.fill(prompt)
                }
            }
            gtk_flow_box_insert(op(grid), card, -1)
        }
        return grid
    }

    /// Puts up the ones there are now: somebody's first picture is offered other words than the ones after it.
    private func renewStarters() {
        guard starterIDs != ImageGenBrief.starters.map(\.id) else { return }
        let isShown = gtk_widget_get_visible(starters)
        gtk_box_remove(ptr(emptyColumn), starters)
        starters = buildStarters()
        gtk_widget_set_visible(starters, isShown)
        gtk_box_append(ptr(emptyColumn), starters)
    }

    /// What the stage says around the picture it is showing. Every state fills the same one, so
    /// nothing a state does not mention is left over from the state before it.
    private struct Reading {
        var sentence: String?
        var detail: String?
        /// Whether the sentence is only the picture's words, said elsewhere in a narrow pane.
        var yields = false
        var tone: ActivityTone?
        var bar: Double?
        var card: StudioStageCard?
        var verbs: [StudioVerb] = []
        var spoken = ImageGenWords.emptyBody
    }

    /// Everything the stage shows and says, from what the desk holds right now.
    func refreshStage() {
        let reading: Reading
        if desk.refusal != nil {
            reading = refused()
        } else {
            switch desk.stage {
            case .empty: reading = empty()
            case .showing(let exhibit): reading = showing(exhibit)
            case .making(let job, _): reading = making(job)
            case .failed(let job, _): reading = failed(job)
            }
        }
        shell.setState(
            reading.sentence, detail: reading.detail, yields: reading.yields, tone: reading.tone,
            breathing: reading.tone == .live)
        shell.setProgress(reading.bar.map { [$0] })
        shell.setVerbs(reading.verbs, visible: !reading.verbs.isEmpty)
        shell.describe(reading.spoken)
        shell.setCard(reading.card)
        startTicking()
    }

    private func empty() -> Reading {
        guard let reference = slot.references.first else {
            showStarters()
            return Reading(
                sentence: backdropKey == nil
                    ? nil : StudioWords.heldFromShelf(machine: studio.endpoint.shortName))
        }
        showHeld(key: reference.id, bits: studio.bits(for: reference))
        let hint = ImageGenWords.referenceHint(reference)
        return Reading(sentence: hint, spoken: hint)
    }

    /// A finished picture, or until its own pixels are here the shelf's small one in its place.
    private func showing(_ exhibit: ImageGenExhibit) -> Reading {
        let caption = studio.caption(of: exhibit)
        let facts = studio.factsLine(of: exhibit)
        var reading = Reading(
            sentence: caption, detail: facts.isEmpty ? nil : facts, yields: true,
            verbs: verbs(for: exhibit),
            spoken: [caption, facts].filter { !$0.isEmpty }.joined(separator: ". "))
        let bits = studio.bits(for: exhibit)
        if bits != 0 {
            showPicture(exhibit, bits: bits)
            return reading
        }
        let small = studio.smallBits(for: exhibit)
        if small != 0 {
            showPicture(exhibit, bits: small, isSmall: true)
        } else {
            showHeld(key: exhibit.id, bits: 0)
            if let shape = studio.shape(of: exhibit) {
                setRatio(Double(shape.width) / Double(shape.height))
            }
        }
        reading.detail = studio.pictures.isUnreadable(exhibit.id)
            ? ImageGenJobWords.notAnswering(machine: studio.endpoint.shortName)
            : ImageGenJobWords.collecting
        return reading
    }

    /// While the machine paints: the sketch fills the frame, and until the first one arrives the
    /// picture being changed, or the one that was there, stays held dimmed in the same rectangle, so
    /// the wait has a shape from the first moment.
    private func making(_ job: ImageGenJob) -> Reading {
        gtk_stack_set_visible_child_name(op(faces), "picture")
        setRatio(ratio(of: job))
        let sketch = studio.sketch(of: job)
        if sketch != 0 {
            showSketch(sketch, of: job)
        } else {
            showUnderlay(dim: 0.45, shaping: false)
        }
        return Reading(
            sentence: job.waitingLine(), detail: waitNote(for: job), tone: .live, bar: job.bar,
            verbs: verbs(for: job), spoken: job.line())
    }

    /// How many are on their way when it is more than this one, else why another picture is still
    /// there while this one has nothing to show.
    private func waitNote(for job: ImageGenJob) -> String? {
        let out = desk.out.count
        if out > 1 { return ImageGenJobWords.out(out) }
        return studio.sketch(of: job) == 0 ? desk.underNote : nil
    }

    private func failed(_ job: ImageGenJob) -> Reading {
        showUnderlay(dim: 0.35, shaping: true)
        let held = studio
        let reason = job.failure ?? job.line()
        return Reading(
            tone: .danger,
            card: StudioStageCard(
                subject: job.id, sentence: reason,
                remedies: [
                    (title: ImageGenJobWords.tryAgain, primary: true, perform: { held.retry(job) }),
                    (title: ImageGenJobWords.putAway, primary: false, perform: { held.putAway(job) }),
                    (
                        title: ImageGenMachineWords.title + "…", primary: false,
                        perform: { [weak self] in self?.machine.open() }
                    ),
                ]),
            verbs: desk.exhibit.map(verbs(for:)) ?? [], spoken: reason)
    }

    /// Nothing was sent, because the machine lacks what the engine needs. What follows from that is
    /// the engine it does have, the list of what is missing, and another look.
    private func refused() -> Reading {
        let reason = desk.refusal ?? ""
        let under = desk.exhibit.map(ImageGenUnderlay.previous)
            ?? slot.references.first.map(ImageGenUnderlay.changing)
        show(under, dim: 0.35, shaping: true)
        let held = studio
        let wanted = studio.refused?.ask.engine ?? slot.engine
        var remedies: [(title: String, primary: Bool, perform: @Sendable () -> Void)] = []
        if let other = studio.sighting?.readyEngines.first(where: { $0 != wanted }) {
            remedies.append(
                (
                    title: Localized.text("Paint with %@", other.label), primary: true,
                    perform: { held.sendRefused(with: other) }
                ))
        }
        remedies.append(
            (
                title: Localized.text("See what is missing"), primary: remedies.isEmpty,
                perform: { [weak self] in self?.machine.open() }
            ))
        remedies.append(
            (
                title: ImageGenMachineWords.checkAgain, primary: false,
                perform: { held.recheckMachine() }
            ))
        return Reading(
            tone: .danger,
            card: StudioStageCard(
                sentence: reason, note: StudioWords.nothingSent, remedies: remedies),
            verbs: desk.exhibit.map(verbs(for:)) ?? [], spoken: reason)
    }

    /// The shape of the picture a render is about to make, decided before it starts: a picture
    /// being changed sets the shape by its own, otherwise it is the shape and size asked for. The
    /// sketch and the finished picture are both fitted to this one rectangle.
    private func ratio(of job: ImageGenJob) -> Double {
        if let reference = job.ask.references.first,
            let size = Gtk.textureSize(bits: studio.bits(for: reference))
        {
            return Double(size.width) / Double(size.height)
        }
        let pixels = job.ask.aspect.pixels(job.ask.size)
        return Double(pixels.width) / Double(max(pixels.height, 1))
    }

    private func setRatio(_ ratio: Double) {
        guard ratio > 0, ratio.isFinite else { return }
        gtk_aspect_frame_set_ratio(op(frame), Float(ratio))
    }

    private func showStarters() {
        renewStarters()
        gtk_stack_set_visible_child_name(op(faces), "empty")
        gtk_widget_set_visible(emptyColumn, 1)
        refreshBackdrop(dim: 0.16)
    }

    /// The machine's newest picture, held dimmed behind everything the empty stage says. It is
    /// the thumbnail the shelf already decoded, drawn far larger than it is, which is exactly the
    /// soft held-behind-glass look the stage wants — no second decode, no blur pass.
    private func refreshBackdrop(dim: Double) {
        let id = entries.first { $0.job == nil }?.id
        let bits = id.map { thumbnailBits(for: $0) } ?? 0
        guard bits != 0, let id else {
            if backdropKey != nil {
                Gtk.removeChildren(of: backdrop)
                backdropKey = nil
            }
            return
        }
        if backdropKey != id {
            Gtk.removeChildren(of: backdrop)
            if let picture = Gtk.studioPicture(bits: bits, fit: GTK_CONTENT_FIT_COVER) {
                Gtk.setHidden(picture, true)
                gtk_box_append(ptr(backdrop), picture)
            }
            backdropKey = id
        }
        gtk_widget_set_opacity(backdrop, dim)
    }

    private func showSketch(_ bits: UInt, of job: ImageGenJob) {
        Gtk.replacePicture(of: sketchPicture, bits: bits)
        sketching = job.id
        gtk_stack_set_transition_type(op(art), GTK_STACK_TRANSITION_TYPE_NONE)
        gtk_stack_set_visible_child_name(op(art), "sketch")
        let finishing: Bool
        switch job.progress?.stage {
        case .decoding, .saving: finishing = true
        default: finishing = job.bar == 1
        }
        gtk_widget_set_opacity(sketchOverlay, finishing ? 0.8 : 1)
    }

    private func showUnderlay(dim: Double, shaping: Bool) { show(desk.underlay, dim: dim, shaping: shaping) }

    /// What is held dimmed under a wait or behind a card: a picture where there is one, else the
    /// bare frame a render will fill, else the shelf's newest behind a card with nothing under it.
    private func show(_ under: ImageGenUnderlay?, dim: Double, shaping: Bool) {
        switch under {
        case .changing(let reference):
            showHeld(
                key: reference.id, bits: studio.bits(for: reference), opacity: dim, shaping: shaping)
        case .previous(let exhibit):
            let bits = studio.bits(for: exhibit)
            showHeld(
                key: bits == 0 ? exhibit.id + "#small" : exhibit.id,
                bits: bits == 0 ? studio.smallBits(for: exhibit) : bits, opacity: dim, shaping: shaping)
        case nil where shaping:
            gtk_stack_set_visible_child_name(op(faces), "empty")
            gtk_widget_set_visible(emptyColumn, 0)
            refreshBackdrop(dim: 0.3)
        case nil:
            showHeld(key: "working", bits: 0, shaping: false)
        }
    }

    /// A picture that is not the stage's own, or an empty frame where one will be. `shaping` lets it
    /// decide the frame's shape; under a render the shape is the render's.
    private func showHeld(key: String, bits: UInt, opacity: Double = 1, shaping: Bool = true) {
        gtk_stack_set_visible_child_name(op(faces), "picture")
        if shaping, let size = Gtk.textureSize(bits: bits) {
            setRatio(Double(size.width) / Double(size.height))
        }
        let name = bits == 0 ? key + "#none" : key
        if heldKey != name {
            Gtk.removeChildren(of: heldSlot)
            if bits != 0, let picture = Gtk.studioPicture(bits: bits) {
                Gtk.setHidden(picture, true)
                gtk_box_append(ptr(heldSlot), picture)
            } else {
                let placeholder = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
                Gtk.addClass(placeholder, "draw-working")
                gtk_widget_set_hexpand(placeholder, 1)
                gtk_widget_set_vexpand(placeholder, 1)
                gtk_box_append(ptr(heldSlot), placeholder)
            }
            heldKey = name
        }
        gtk_widget_set_opacity(heldSlot, bits == 0 ? 1 : opacity)
        gtk_stack_set_transition_type(op(art), GTK_STACK_TRANSITION_TYPE_NONE)
        gtk_stack_set_visible_child_name(op(art), "held")
    }

    /// The finished picture, in the frame the sketch was in. A picture that just landed under a
    /// sketch crossfades from it once, 240 milliseconds, ease-out; anything else — a picture put
    /// on the stage from the shelf, a desk that asked for no animation — is simply there.
    private func showPicture(_ exhibit: ImageGenExhibit, bits: UInt, isSmall: Bool = false) {
        gtk_stack_set_visible_child_name(op(faces), "picture")
        if let shape = studio.shape(of: exhibit) ?? Gtk.textureSize(bits: bits) {
            setRatio(Double(shape.width) / Double(shape.height))
        }
        let key = isSmall ? exhibit.id + "#small" : exhibit.id
        if mainKey != key {
            Gtk.removeChildren(of: mainSlot)
            if let button = makeMainPicture(exhibit, bits: bits) {
                gtk_box_append(ptr(mainSlot), button)
            }
            mainKey = key
        }
        if let fadeEnds, fadeEnds > Date(), visibleArt == "main" { return }
        let isArriving = studio.arriving == exhibit.id
        if isArriving { announceLanding(of: exhibit) }
        guard isArriving, visibleArt == "sketch", Gtk.animationsAllowed else {
            gtk_stack_set_transition_type(op(art), GTK_STACK_TRANSITION_TYPE_NONE)
            gtk_stack_set_visible_child_name(op(art), "main")
            if isArriving { finishArrival() }
            return
        }
        gtk_stack_set_transition_duration(op(art), Self.arrivalFade)
        gtk_stack_set_transition_type(op(art), GTK_STACK_TRANSITION_TYPE_CROSSFADE)
        gtk_stack_set_visible_child_name(op(art), "main")
        fadeEnds = Date().addingTimeInterval(Double(Self.arrivalFade + 200) / 1000)
        Gtk.after(Self.arrivalFade + 200) { [weak self] in
            Gtk.onMain { [weak self] in self?.finishArrival() }
        }
    }

    /// Tells a screen reader that the picture it was waiting for is there.
    private func announceLanding(of exhibit: ImageGenExhibit) {
        guard spokenLanding != exhibit.id else { return }
        spokenLanding = exhibit.id
        tailscode_accessible_announce(
            shell.root, StudioStageWords.landed(words: studio.caption(of: exhibit)), 0)
    }

    /// The picture as something to take hold of: a press opens it, a drag carries the file out, a
    /// right click offers everything it can do.
    private func makeMainPicture(
        _ exhibit: ImageGenExhibit, bits: UInt
    ) -> UnsafeMutablePointer<GtkWidget>? {
        guard let picture = Gtk.studioPicture(bits: bits) else { return nil }
        Gtk.setHidden(picture, true)
        let button = gtk_button_new()!
        Gtk.addClass(button, "draw-tile")
        Gtk.addClass(button, "studio-main")
        gtk_widget_set_hexpand(button, 1)
        gtk_widget_set_vexpand(button, 1)
        gtk_button_set_child(ptr(button), picture)
        Tip.set(button, "\(ImageGenAction.open.hint) · \(StudioWords.dragOutHint)")
        tailscode_set_accessible_label(button, ImageGenAction.open.title)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.open(exhibit) }
        }
        Gtk.makeFileDragSource(button) { [weak self] in self?.studio.localPath(of: exhibit) }
        return button
    }

    static let arrivalFade: UInt32 = 240

    /// The fade is over: the sketch is let go of, in the studio and in the widget that wore it,
    /// unless the next render has already put one of its own there.
    private func finishArrival() {
        fadeEnds = nil
        gtk_stack_set_transition_type(op(art), GTK_STACK_TRANSITION_TYPE_NONE)
        if visibleArt != "sketch" {
            gtk_picture_set_paintable(op(sketchPicture), nil)
            sketching = nil
        }
        studio.settleArrival()
    }

    /// A new sketch swaps the paintable of the picture already on the stage, and the shelf's tile
    /// that wears it; only the first frame, which has no picture to swap into, redraws the stage.
    func adoptSketches() {
        for job in desk.jobs where studio.sketch(of: job) != 0 {
            shelf.refreshPicture(job.expectedItem.id)
        }
        guard let job = stageJob else { return }
        let bits = studio.sketch(of: job)
        guard bits != 0 else { return }
        guard visibleArt == "sketch", sketching == job.id else { return refreshStage() }
        Gtk.replacePicture(of: sketchPicture, bits: bits)
    }

    /// The render the stage is following right now, when that is what it is showing.
    private var stageJob: ImageGenJob? {
        guard desk.refusal == nil, case .making(let job, _) = desk.stage else { return nil }
        return job
    }

    /// A step moved: the machine's line, the progress line, the clock and each waiting tile's own
    /// count change in place. Nothing is rebuilt: a frame changes words, never layout.
    func refreshProgress() {
        updateJobTiles()
        guard let job = stageJob else { return }
        sayWait(for: job)
        shell.setProgress(job.bar.map { [$0] })
        shell.describe(job.line())
    }

    private func sayWait(for job: ImageGenJob) {
        shell.setState(
            job.waitingLine(), detail: waitNote(for: job), tone: .live, breathing: true)
    }

    /// One second is the whole resolution a wait like this needs, and the clock stops the moment
    /// the render does — a surface that keeps a timer alive over a settled state is a surface
    /// spending frames on nothing.
    private func startTicking() {
        guard !ticking, stageJob != nil else { return }
        ticking = true
        tick()
    }

    private func tick() {
        Gtk.after(1000) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                guard let job = self.stageJob else {
                    self.ticking = false
                    return
                }
                self.sayWait(for: job)
                self.tick()
            }
        }
    }
}
