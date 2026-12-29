import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// One 3D model in a frame: Blender's own picture of it, which turns into the live model when a hand
/// or a pointer comes to it, and the hands that turn it.
///
/// It draws only while something moves. The picture stays under the live model, so nothing blinks
/// when one takes the other's place, and a frame is drawn at the size it has on the screen.
final class Model3DView: @unchecked Sendable {
    let root: UnsafeMutablePointer<GtkWidget>
    private(set) var file: FileReference
    private(set) var held: Model3DShelf.Held
    /// A part was pressed.
    var onTap: (@Sendable (String) -> Void)?
    /// The live model is about to stand here.
    var onWake: (@Sendable () -> Void)?
    var backend: (any CodingAgentBackend)?

    private let still: UnsafeMutablePointer<GtkWidget>
    private let live: UnsafeMutablePointer<GtkWidget>
    private let watch: UnsafeMutablePointer<GtkWidget>
    private let chip: UnsafeMutablePointer<GtkWidget>
    private var stage: Model3DStage?
    private var hand: Model3DHand {
        didSet { if hand.goal.isHome != oldValue.goal.isHome { onMoved?() } }
    }
    private var named: Set<String> = []
    private var lit: String?
    private var pointer: (x: Double, y: Double)?
    private var hasPointerMoved = false
    private var isStale = false
    private var misses = 0
    private var framesDrawn = 0
    private var wokenAt: Double?
    private var isTicking = false
    private var isWaking = false
    private var isDragging = false
    private let isLarge: Bool
    private var turn = 0
    private(set) var isPlaying = false
    private(set) var moment: Double
    var onPlaying: (@Sendable () -> Void)?
    /// It left the view it opens on, or came back to it.
    var onMoved: (@Sendable () -> Void)?
    var onResize: (@Sendable () -> Void)?
    /// It stands live and its parts are known.
    var onLive: (@Sendable () -> Void)?

    var isLive: Bool { stage != nil }
    var pulse: String { "ticking=\(isTicking) stale=\(isStale) misses=\(misses) drawn=\(framesDrawn)" }
    var isMoved: Bool { !hand.goal.isHome }
    var partNames: [String] { stage?.cargo.names ?? [] }
    var canPlay: Bool { (held.facts.seconds ?? 0) > 0 }

    /// `isLarge` is the view beside the chat, where a wheel is the model's and the picture is whole;
    /// in the transcript a wheel is the page's and the picture is cut to its card.
    init(file: FileReference, held: Model3DShelf.Held, isLarge: Bool) {
        self.isLarge = isLarge
        self.file = file
        self.held = held
        hand = Model3DHand(Model3DPlaces.start(held.facts.orbit, for: file))
        hand.isCalm = !RepeatingMotion.deskAllows
        moment = held.facts.moment ?? 0
        root = gtk_overlay_new()!
        g_object_ref_sink(UnsafeMutableRawPointer(root))
        still = gtk_picture_new()!
        live = gtk_picture_new()!
        watch = Gtk.widthWatch()
        chip = Gtk.label("", css: "model-chip", selectable: false)
        for picture in [still, live] {
            gtk_picture_set_can_shrink(op(picture), 1)
            gtk_widget_set_can_target(picture, 0)
            gtk_widget_set_can_focus(picture, 0)
        }
        Gtk.addClass(root, "model-frame")
        gtk_picture_set_content_fit(op(still), GTK_CONTENT_FIT_CONTAIN)
        gtk_picture_set_content_fit(op(live), GTK_CONTENT_FIT_FILL)
        Gtk.addClass(live, "model-live")
        Gtk.addClass(still, "model-still")
        gtk_overlay_set_child(op(root), still)
        gtk_overlay_add_overlay(op(root), live)
        gtk_overlay_add_overlay(op(root), watch)
        gtk_widget_set_halign(chip, GTK_ALIGN_START)
        gtk_widget_set_valign(chip, GTK_ALIGN_END)
        Gtk.margins(chip, 8)
        gtk_widget_set_can_target(chip, 0)
        gtk_widget_set_visible(chip, 0)
        gtk_label_set_ellipsize(op(chip), PANGO_ELLIPSIZE_MIDDLE)
        gtk_overlay_add_overlay(op(root), chip)
        gtk_widget_set_overflow(root, GTK_OVERFLOW_HIDDEN)
        gtk_widget_set_cursor_from_name(root, "grab")
        gtk_widget_set_focusable(root, 1)
        tailscode_set_accessible_label(
            root, Model3DReading.spoken(name: MediaTileReading.name(of: file), facts: held.facts))
        Gtk.onAreaResize(watch) { [weak self] _, _ in
            Gtk.onMain { [weak self] in
                self?.redraw()
                self?.onResize?()
            }
        }
        listen()
        showStill()
    }

    deinit {
        let bits = UInt(bitPattern: root)
        Gtk.onMain {
            if let raw = UnsafeMutableRawPointer(bitPattern: bits) { g_object_unref(raw) }
        }
    }

    /// A card's view goes with the row it was built into, unless its pane holds it as the live one.
    func live(asLongAs row: UnsafeMutablePointer<GtkWidget>) {
        g_object_set_data_full(
            ptr(row), "tailscode-model", Unmanaged.passRetained(self).toOpaque(),
            { raw in raw.map { Unmanaged<Model3DView>.fromOpaque($0).release() } })
    }

    /// Blender's picture, from the disk and off GTK's thread.
    private func showStill() {
        guard let url = held.still else { return }
        let key = Model3DShelf.key(file)
        if let known = OpaquePointer(bitPattern: PictureStore.shared.texture(forKey: key)) {
            gtk_picture_set_paintable(op(still), known)
            if !isLarge { return }
        }
        let isLarge = isLarge
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let data = try? Data(contentsOf: url) else { return }
            if isLarge {
                let bits = data.withUnsafeBytes { UInt(bitPattern: tailscode_model_picture($0.baseAddress, $0.count)) }
                Gtk.onMain { [weak self] in
                    guard let picture = OpaquePointer(bitPattern: bits) else { return }
                    if let self, Model3DShelf.key(self.file) == key { gtk_picture_set_paintable(op(self.still), picture) }
                    g_object_unref(UnsafeMutableRawPointer(picture))
                }
            } else if let preview = PictureDecode.preview(of: data) {
                Gtk.onMain { [weak self] in
                    PictureStore.shared.store(preview, forKey: key)
                    guard let self, Model3DShelf.key(self.file) == key,
                        let picture = OpaquePointer(bitPattern: PictureStore.shared.texture(forKey: key))
                    else { return }
                    gtk_picture_set_paintable(op(self.still), picture)
                }
            }
        }
    }

    private final class Ear: @unchecked Sendable {
        weak var view: Model3DView?
        init(_ view: Model3DView) { self.view = view }
    }

    private func listen() {
        _ = Gtk.releaseInstalled
        tailscode_model_hands(
            root, isLarge ? 1 : 0,
            { what, a, b, raw in
                guard let raw else { return }
                Unmanaged<Ear>.fromOpaque(raw).takeUnretainedValue().view?.heard(Int(what), a, b)
            }, Unmanaged.passRetained(Ear(self)).toOpaque())
        Gtk.onKey(root) { [weak self] key, state in self?.pressed(key, state) ?? false }
    }

    /// The shorter side of the frame, which a drag is a share of.
    private var span: Double {
        Double(max(1, min(gtk_widget_get_width(root), gtk_widget_get_height(root))))
    }

    private func heard(_ what: Int, _ a: Double, _ b: Double) {
        switch what {
        case TAILSCODE_MODEL_HOVERS:
            pointer = (a, b)
            hasPointerMoved = true
            wakeSoon()
            tick()
        case TAILSCODE_MODEL_LEAVES:
            pointer = nil
            turn += 1
            light(nil)
        case TAILSCODE_MODEL_TURNS:
            wake()
            isDragging = true
            light(nil)
            hand.turn(across: a / span, down: b / span, at: Self.now)
            redraw()
        case TAILSCODE_MODEL_SLIDES:
            wake()
            isDragging = true
            light(nil)
            let height = Double(max(1, gtk_widget_get_height(root)))
            hand.slide(across: a / height, down: b / height)
            redraw()
        case TAILSCODE_MODEL_ZOOMS:
            wake()
            hand.zoom(by: a)
            keepPlace()
            redraw()
        case TAILSCODE_MODEL_LETS_GO:
            isDragging = false
            hand.letGo(at: Self.now)
            keepPlace()
            redraw()
        case TAILSCODE_MODEL_TAPS:
            gtk_widget_grab_focus(root)
            guard stage != nil else { return wake() }
            if let name = part(at: (a, b)) { onTap?(name) }
        case TAILSCODE_MODEL_GOES_HOME:
            goHome()
        default:
            break
        }
    }

    private func pressed(_ key: UInt32, _ state: UInt32) -> Bool {
        guard state & (KeyChord.controlMask | KeyChord.altMask) == 0 else { return false }
        let step = 0.08
        switch key {
        case 0xFF51: hand.nudge(across: step, down: 0)
        case 0xFF53: hand.nudge(across: -step, down: 0)
        case 0xFF52: hand.nudge(across: 0, down: step)
        case 0xFF54: hand.nudge(across: 0, down: -step)
        case 0x2B, 0x3D: hand.zoom(by: 1.2)
        case 0x2D: hand.zoom(by: 1 / 1.2)
        case 0xFF50: hand.goHome()
        default: return false
        }
        wake()
        keepPlace()
        redraw()
        return true
    }

    private func keepPlace() { Model3DPlaces.keep(hand.goal, for: file) }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    func goHome() {
        hand.goHome()
        keepPlace()
        redraw()
    }

    /// A pointer that rests on a model a moment brings it to life; one on its way past does not.
    private func wakeSoon() {
        guard stage == nil, !isWaking else { return }
        turn += 1
        let turn = turn
        Gtk.after(180) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.turn == turn, self.pointer != nil else { return }
                self.wake()
            }
        }
    }

    /// The live model takes the picture's place, seen from the same spot.
    func wake() {
        guard stage == nil, !isWaking else { return }
        isWaking = true
        onWake?()
        let (file, facts, moment) = (file, held.facts, moment)
        let backend = backend
        wokenAt = Self.now
        let begun = Self.now
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let url = try await Model3DShelf.shared.model(for: file, backend: backend)
                let fetched = Self.now
                let cargo = try Model3DCargo(url, moment: moment)
                let pictures = Model3DPictures(of: cargo)
                let words = "fetched in \(Self.milliseconds(fetched - begun)), read in \(Self.milliseconds(Self.now - fetched))"
                AppLog.write(.ui, "3D model \(MediaTileReading.name(of: file)) \(words)")
                Gtk.onMain { [weak self] in
                    guard let self, Model3DShelf.key(self.file) == Model3DShelf.key(file) else { return pictures.finish() }
                    self.isWaking = false
                    self.stand(cargo, wearing: pictures, facts: facts)
                }
            } catch {
                AppLog.write(.ui, "3D model \(MediaTileReading.name(of: file)) did not come to life: \(error)")
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    self.isWaking = false
                    self.say(Model3DReading.words(Model3DFailure(error), name: MediaTileReading.name(of: file)), for: 4000)
                }
            }
        }
    }

    private static func milliseconds(_ seconds: Double) -> String { "\(Int((seconds * 1000).rounded())) ms" }

    private func stand(_ cargo: Model3DCargo, wearing pictures: Model3DPictures, facts: Model3DShelf.Facts) {
        guard let stage = Model3DStage(cargo, wearing: pictures, facts: facts, moment: moment) else { return }
        self.stage = stage
        onLive?()
        hasPointerMoved = pointer != nil
        isStale = true
        if !Self.hasShownHint {
            Self.hasShownHint = true
            say(Model3DReading.turnHint, for: 3500)
        }
        tick()
    }

    nonisolated(unsafe) private static var hasShownHint = false

    /// Turns it from outside, as a finger that went `across` and `down` that share of the frame would.
    func turn(across: Double, down: Double) {
        hand.nudge(across: across, down: down)
        redraw()
    }

    /// Back to the picture, with nothing left on the graphics card.
    func sleep() {
        guard stage != nil || isWaking else { return }
        stage = nil
        isPlaying = false
        lit = nil
        gtk_widget_set_visible(chip, 0)
        Gtk.removeClass(live, "shown")
        Gtk.removeClass(still, "under")
        gtk_picture_set_paintable(op(live), nil)
    }

    /// The model after this one stands where this one stood, seen from the same side.
    func become(_ file: FileReference, held: Model3DShelf.Held) {
        self.file = file
        self.held = held
        moment = held.facts.moment ?? 0
        hand.take(held.facts.orbit)
        keepPlace()
        let isStanding = stage != nil
        isWaking = false
        isPlaying = false
        showStill()
        tailscode_set_accessible_label(
            root, Model3DReading.spoken(name: MediaTileReading.name(of: file), facts: held.facts))
        guard isStanding else { return }
        stage = nil
        wake()
    }

    /// The names in the message being written, whose parts stay lit.
    func name(_ names: Set<String>) {
        guard names != named else { return }
        named = names
        redraw()
    }

    func play(_ isOn: Bool) {
        guard canPlay, isOn != isPlaying else { return }
        wake()
        isPlaying = isOn
        onPlaying?()
        tick()
    }

    private func part(at point: (x: Double, y: Double)) -> String? {
        let width = Double(max(1, gtk_widget_get_width(root)))
        let height = Double(max(1, gtk_widget_get_height(root)))
        return stage?.cargo.parts.hit(hand.orbit.ray(across: point.x / width, down: point.y / height, shape: width / height))
    }

    private func light(_ name: String?) {
        guard name != lit else { return }
        lit = name
        gtk_widget_set_cursor_from_name(root, name == nil ? "grab" : "pointer")
        if let name {
            gtk_label_set_text(op(chip), name)
            Gtk.addClass(chip, "part")
        }
        gtk_widget_set_visible(chip, name == nil ? 0 : 1)
        redraw()
    }

    /// Words over the foot of the frame for a while.
    func say(_ words: String, for milliseconds: UInt32) {
        turn += 1
        let turn = turn
        Gtk.removeClass(chip, "part")
        gtk_label_set_text(op(chip), words)
        gtk_widget_set_visible(chip, 1)
        Gtk.after(milliseconds) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.turn == turn, self.lit == nil else { return }
                gtk_widget_set_visible(self.chip, 0)
            }
        }
    }

    func redraw() {
        isStale = true
        tick()
    }

    private func tick() {
        guard stage != nil, !isTicking else { return }
        isTicking = true
        tailscode_model_tick(
            root,
            { seconds, raw in
                guard let raw, let view = Unmanaged<Ear>.fromOpaque(raw).takeUnretainedValue().view else { return 0 }
                return view.step(seconds) ? 1 : 0
            }, Unmanaged.passRetained(Ear(self)).toOpaque())
    }

    /// One frame's worth of moving. Answers whether there is more to come.
    private func step(_ seconds: Double) -> Bool {
        guard let stage else {
            isTicking = false
            return false
        }
        if hand.isMoving {
            _ = hand.step(seconds)
            isStale = true
        }
        if isPlaying, let length = held.facts.seconds {
            moment = (moment + seconds).truncatingRemainder(dividingBy: length)
            stage.place(at: moment)
            isStale = true
        }
        if hasPointerMoved, !isDragging, !isPlaying, let pointer {
            hasPointerMoved = false
            light(part(at: pointer))
        }
        if isStale {
            isStale = !draw(stage)
            misses = isStale ? misses + 1 : 0
            if misses > Self.patience { giveUp() }
        }
        isTicking = isStale || isPlaying || hand.isMoving
        return isTicking
    }

    /// Frames in a row that may come back empty before the picture is all there is.
    private static let patience = 240

    private func giveUp() {
        AppLog.write(.ui, "3D model \(MediaTileReading.name(of: file)) could not be drawn")
        sleep()
        isStale = false
        misses = 0
    }

    private func draw(_ stage: Model3DStage) -> Bool {
        let scale = max(1, gtk_widget_get_scale_factor(root))
        let (width, height) = (gtk_widget_get_width(root) * scale, gtk_widget_get_height(root) * scale)
        guard width > 0, height > 0 else { return true }
        let accent = PresenceRGB(hex: MatrixTheme.palette.accent) ?? PresenceRGB(red: 0.4, green: 0.8, blue: 0.5)
        guard
            let picture = stage.draw(
                hand.orbit, width: width, height: height, lit: lit, named: named,
                accent: (Float(accent.red), Float(accent.green), Float(accent.blue)))
        else { return false }
        framesDrawn += 1
        gtk_picture_set_paintable(op(live), picture)
        g_object_unref(UnsafeMutableRawPointer(picture))
        if let woken = wokenAt {
            wokenAt = nil
            AppLog.write(
                .ui,
                "3D model \(MediaTileReading.name(of: file)) live at \(width)x\(height) after \(Self.milliseconds(Self.now - woken))")
        }
        Gtk.addClass(live, "shown")
        Gtk.addClass(still, "under")
        return true
    }
}
