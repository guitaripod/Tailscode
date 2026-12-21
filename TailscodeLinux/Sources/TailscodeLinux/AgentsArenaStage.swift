import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The Agents arena on Linux: the fight Core steps (`ArenaRumble`) and the scene Core builds from
/// it (`ArenaScene`), drawn as render nodes the GPU renderer draws (`arena.c`). It runs on the
/// widget's own frame clock at the display's smooth rate, lets the clock go whenever nothing on the
/// stage moves and no new wall has come, and draws nothing while nobody can see it.
final class AgentsArenaStage: @unchecked Sendable {
    let layer = WallLayer()
    var widget: UnsafeMutablePointer<GtkWidget> { layer.widget }

    /// What the stage tells the roster and the headline, at most eight times a second.
    var onHUD: ((ArenaHUD) -> Void)?
    private(set) var hud = ArenaHUD.empty
    /// Frames drawn since the stage was made, for a check that it moves and a bench that it rests.
    private(set) var framesDrawn = 0
    /// Main-thread milliseconds spent stepping the fight and building its scene, and recording its
    /// nodes, since the bench last took them.
    private(set) var costs = (step: 0.0, steps: 0, record: 0.0, records: 0)

    /// The room at the top the ground keeps clear of, for the roster laid over it.
    var chromeTop = 0.0 {
        didSet { if chromeTop != oldValue { wake() } }
    }

    private var rumble = ArenaRumble()
    private var scene = ArenaScene()
    private var palette = MatrixTheme.palette(for: Preferences.themeID, dark: true)
    private var wallPalette = WallPalette(palette: MatrixTheme.palette(for: Preferences.themeID, dark: true))
    private var still = false
    private var isRunning = false
    private var lastDrawn = -1.0
    private var lastHUD = -1.0
    private var moving = true
    private var layers: [Int32] = []
    private var words: [String: (layout: OpaquePointer, used: Int)] = [:]
    private var beam: (key: [Double], texture: OpaquePointer)?
    private var baked: (key: [Double], texture: OpaquePointer)?
    private var stands: (key: [Double], textures: [OpaquePointer?])?
    private let atlas = tailscode_arena_atlas_new()!
    private var reaches: [Float] = []
    private var breaks: [UInt8] = []
    private var sceneLayers: [Int32] = []
    private var shapes: [Int32] = []
    private var inks: [Float] = []
    private lazy var lap = RepeatingMotion(followsShed: false) { [weak self] in self?.step() }

    private static let wordsCap = 96

    init() {
        layer.draw = { [weak self] snapshot, width, height in
            self?.draw(snapshot, width: width, height: height)
        }
        gtk_widget_set_hexpand(widget, 1)
        gtk_widget_set_vexpand(widget, 1)
        Gtk.addClass(widget, "agents-arena")
        tailscode_set_accessible_label(widget, Localized.text("Arena"))
        Gtk.onAreaResize(widget) { [weak self] _, _ in Gtk.onMain { [weak self] in self?.wake() } }
        RepeatingMotion.watch(widget) { [weak self] in Gtk.onMain { [weak self] in self?.relay() } }
    }

    deinit {
        for entry in words.values { g_object_unref(UnsafeMutableRawPointer(entry.layout)) }
        if let beam { g_object_unref(UnsafeMutableRawPointer(beam.texture)) }
        if let baked { g_object_unref(UnsafeMutableRawPointer(baked.texture)) }
        for texture in stands?.textures ?? [] { if let texture { g_object_unref(UnsafeMutableRawPointer(texture)) } }
        tailscode_arena_atlas_free(atlas)
    }

    static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    var stage: ArenaStage {
        ArenaStage(
            width: Double(max(1, gtk_widget_get_width(widget))), height: Double(max(1, gtk_widget_get_height(widget))),
            top: chromeTop)
    }

    /// Hands the fight the wall the tower read just now.
    func show(_ wall: AgentWall) {
        rumble.read(wall, at: Self.now, stage: stage)
        wake()
    }

    /// The theme's palette for the faces and the wall's for the rest.
    func paint(palette next: Palette) {
        palette = next
        wallPalette = WallPalette(palette: next)
        wake()
    }

    /// Holds the fight still: no moves, no effects, for a desk that asks for no animation.
    func hold(still next: Bool) {
        still = next
        wake()
    }

    func start() {
        isRunning = true
        moving = true
        relay()
    }

    func stop() {
        isRunning = false
        lap.lift()
    }

    /// The fighter under a point in the widget, by the places the stage last told.
    func fighter(at x: Double, _ y: Double) -> String? {
        hud.fighters.last { target in
            x >= target.box.x && x <= target.box.x + target.box.width && y >= target.box.y
                && y <= target.box.y + target.box.height
        }?.id
    }

    /// Steps the fight once and draws it, whether or not the clock is running, for a check and for a
    /// desk that asks for no motion.
    func stepNow() {
        advance(at: Self.now)
    }

    private func wake() {
        moving = true
        relay()
        if !lap.isTurning { stepNow() }
    }

    private func relay() {
        guard isRunning, moving else {
            lap.lift()
            return
        }
        if !lap.isTurning { lap.lay(on: widget, meaning: .turning) }
    }

    private func step() {
        let time = Self.now
        let cap = Double(cadence)
        guard time - lastDrawn >= 1 / cap - 0.002 else { return }
        advance(at: time)
        if !moving { lap.lift() }
    }

    /// The time between frames the stage asks for, for the bench.
    var frameTarget: Double { 1 / Double(cadence) }

    /// Frames a second: a game's rate on the display under a GPU renderer, as the Apple clients run
    /// it at up to 120, and Low Power's twenty under the software one, which draws every node on
    /// the main thread.
    private var cadence: Int {
        guard tailscode_widget_draws_with_gpu(widget) != 0 else { return 20 }
        let refresh = tailscode_frame_refresh_ms(widget)
        return WallCadence.gameRate(refreshHz: refresh > 0 ? 1000 / refresh : 60)
    }

    private func advance(at time: Double) {
        let began = g_get_monotonic_time()
        defer { costs.step += Double(g_get_monotonic_time() - began) / 1000; costs.steps += 1 }
        lastDrawn = time
        rumble.still = still
        rumble.dark = true
        let frame = rumble.frame(at: time, stage: stage, palette: wallPalette)
        scene.build(frame, palette: palette, wall: wallPalette, scale: 1)
        moving = frame.moving
        framesDrawn += 1
        layer.redraw()
        guard time - lastHUD >= 0.125 || frame.hud.roster.count != hud.roster.count else { return }
        lastHUD = time
        let next = frame.hud
        guard next != hud else { return }
        hud = next
        onHUD?(next)
    }

    private func draw(_ snapshot: WallSnapshot, width: Double, height: Double) {
        let began = g_get_monotonic_time()
        defer { costs.record += Double(g_get_monotonic_time() - began) / 1000; costs.records += 1 }
        let raw = snapshot.raw
        let backdrop = scene.backdrop
        let top = [backdrop.top.red, backdrop.top.green, backdrop.top.blue]
        let bottom = [backdrop.bottom.red, backdrop.bottom.green, backdrop.bottom.blue]
        let light = [backdrop.light.red, backdrop.light.green, backdrop.light.blue]
        let beam = beamTexture(light: light, heat: backdrop.heat)
        let gpu = tailscode_widget_draws_with_gpu(widget) != 0
        let scale = tailscode_widget_device_scale(widget)
        if !gpu,
            let still = bakedBackdrop(width: width, height: height, colours: top + bottom + light, heat: backdrop.heat, beam: beam)
        {
            tailscode_arena_backdrop_still(raw, still, width, height)
        } else {
            let crowd = gpu ? standsTextures(width: width, height: height, light: light, heat: backdrop.heat, scale: scale) : []
            crowd.withUnsafeBufferPointer { crowd in
                tailscode_arena_backdrop(
                    raw, width, height, top, bottom, light, backdrop.heat, lastDrawn, beam, crowd.baseAddress,
                    Int32(crowd.count))
            }
        }
        scene.points.withUnsafeBufferPointer { points in
            scene.contours.withUnsafeBytes { contourBytes in
                let contours = contourBytes.bindMemory(to: Int32.self)
                let packed = gpu && pack(scale: scale, points.baseAddress, contours.baseAddress)
                var index: Int32 = 0
                for item in scene.items {
                    switch item {
                    case .fill(let fill):
                        if !packed || tailscode_arena_atlas_draw(atlas, raw, index) == 0 {
                            drawFill(fill, raw, points.baseAddress, contours.baseAddress)
                        }
                        index += 1
                    case .sprites(let start, let count):
                        drawSprites(Int(start)..<Int(start + count), raw)
                    }
                }
            }
        }
        drawWords(raw)
    }

    /// Paints every shape of the frame into the atlas, for the renderer to upload as one picture.
    private func pack(scale: Double, _ points: UnsafePointer<Float>?, _ contours: UnsafePointer<Int32>?) -> Bool {
        guard let points, let contours else { return false }
        reaches.removeAll(keepingCapacity: true)
        breaks.removeAll(keepingCapacity: true)
        shapes.removeAll(keepingCapacity: true)
        inks.removeAll(keepingCapacity: true)
        var follows = false
        for item in scene.items {
            guard case .fill(let fill) = item else {
                follows = false
                continue
            }
            breaks.append(follows ? 0 : 1)
            follows = true
            reaches.append(contentsOf: [fill.minX, fill.minY, fill.maxX, fill.maxY])
            shapes.append(contentsOf: [fill.layerStart, fill.layerCount])
            inks.append(contentsOf: [fill.red, fill.green, fill.blue, fill.alpha])
        }
        guard !shapes.isEmpty else { return false }
        sceneLayers.removeAll(keepingCapacity: true)
        for layer in scene.layers {
            sceneLayers.append(contentsOf: [
                layer.contourStart, layer.contourCount, layer.rule == .evenOdd ? 1 : 0, layer.operation == .cut ? 1 : 0,
            ])
        }
        reaches.withUnsafeBufferPointer { reaches in
            breaks.withUnsafeBufferPointer { breaks in
                tailscode_arena_atlas_begin(atlas, reaches.baseAddress, breaks.baseAddress, Int32(shapes.count / 2), scale)
            }
        }
        sceneLayers.withUnsafeBufferPointer { layers in
            shapes.withUnsafeBufferPointer { shapes in
                inks.withUnsafeBufferPointer { inks in
                    tailscode_arena_atlas_paint(atlas, points, contours, layers.baseAddress, shapes.baseAddress, inks.baseAddress)
                }
            }
        }
        tailscode_arena_atlas_finish(atlas)
        return true
    }

    private func collectLayers(_ fill: ArenaFill) {
        layers.removeAll(keepingCapacity: true)
        for index in Int(fill.layerStart)..<Int(fill.layerStart + fill.layerCount) {
            let layer = scene.layers[index]
            layers.append(layer.contourStart)
            layers.append(layer.contourCount)
            layers.append(layer.rule == .evenOdd ? 1 : 0)
            layers.append(layer.operation == .cut ? 1 : 0)
        }
    }

    private func drawFill(
        _ fill: ArenaFill, _ raw: OpaquePointer, _ points: UnsafePointer<Float>?, _ contours: UnsafePointer<Int32>?
    ) {
        guard let points, let contours else { return }
        collectLayers(fill)
        let rgba: [Float] = [fill.red, fill.green, fill.blue, fill.alpha]
        let bounds: [Float] = [fill.minX, fill.minY, fill.maxX, fill.maxY]
        layers.withUnsafeBufferPointer { buffer in
            tailscode_arena_fill(raw, points, contours, buffer.baseAddress, fill.layerCount, rgba, bounds)
        }
    }

    private func drawSprites(_ range: Range<Int>, _ raw: OpaquePointer) {
        for index in range {
            let sprite = scene.sprites[index]
            let x = Double(sprite.x), y = Double(sprite.y), radius = Double(sprite.radius)
            let red = Double(sprite.red), green = Double(sprite.green), blue = Double(sprite.blue)
            let alpha = Double(sprite.alpha)
            switch sprite.kind {
            case .glow: tailscode_arena_glow(raw, x, y, radius, red, green, blue, alpha)
            case .dot: tailscode_snap_disc(raw, x, y, radius, red, green, blue, alpha)
            case .ring: tailscode_snap_ring(raw, x, y, radius, Double(sprite.width), red, green, blue, alpha)
            }
        }
    }

    private func drawWords(_ raw: OpaquePointer) {
        for line in scene.texts where !line.text.isEmpty && line.size >= 1 {
            let size = Double(line.size)
            let step = Self.step(for: size)
            guard let layout = layout(line.text, heavy: line.heavy, size: step) else { continue }
            let rgba = [Double(line.red), Double(line.green), Double(line.blue), Double(line.alpha)]
            tailscode_arena_words(raw, layout, Double(line.x), Double(line.y), Double(line.tilt), size, size / step, rgba)
        }
    }

    /// The ladder's step at or above `size`, a quarter again each rung from ten pixels, which the
    /// words are set at and then scaled to their size, so a line that swells as it lands is set a
    /// handful of times and not once a frame.
    static func step(for size: Double) -> Double {
        var step = 10.0
        while step < size, step < 512 { step = (step * 1.25).rounded() }
        return step
    }

    /// A line of words set once at a step and kept, the least recently drawn going first past the cap.
    private func layout(_ text: String, heavy: Bool, size: Double) -> OpaquePointer? {
        let key = "\(heavy ? "h" : "b")\(size)|\(text)"
        if let entry = words[key] {
            words[key] = (entry.layout, framesDrawn)
            return entry.layout
        }
        guard let made = tailscode_arena_words_new(widget, text, size, heavy ? 1 : 0) else { return nil }
        if words.count >= Self.wordsCap, let oldest = words.min(by: { $0.value.used < $1.value.used })?.key {
            if let gone = words.removeValue(forKey: oldest) { g_object_unref(UnsafeMutableRawPointer(gone.layout)) }
        }
        words[key] = (made, framesDrawn)
        return made
    }

    /// The spotlights' beam for the mood's light and heat, painted again only when either moves.
    private func beamTexture(light: [Double], heat: Double) -> OpaquePointer? {
        let key = light.map { ($0 * 64).rounded() } + [(heat * 20).rounded()]
        if let beam, beam.key == key { return beam.texture }
        if let beam { g_object_unref(UnsafeMutableRawPointer(beam.texture)) }
        beam = nil
        guard let made = tailscode_arena_beam_new(light, heat) else { return nil }
        beam = (key, made)
        return made
    }

    /// The crowd in the stands in three shares that pulse apart, painted again only when the size,
    /// the scale, the light or the heat move.
    private func standsTextures(width: Double, height: Double, light: [Double], heat: Double, scale: Double)
        -> [OpaquePointer?]
    {
        let key = [width.rounded(), height.rounded(), scale, heat] + light.map { ($0 * 255).rounded() }
        if let stands, stands.key == key { return stands.textures }
        for texture in stands?.textures ?? [] { if let texture { g_object_unref(UnsafeMutableRawPointer(texture)) } }
        let groups = Int32(Self.crowdShares)
        let made = (0..<groups).map { tailscode_arena_stands_new(width, height, light, heat, $0, groups, scale) }
        stands = (key, made)
        return made
    }

    private static let crowdShares = 3

    /// The bytes the frame's atlas holds, for a check that it stays bounded.
    var atlasBytes: Int { Int(tailscode_arena_atlas_bytes(atlas)) }

    /// The backdrop baked for the software renderer, made again only when the size, the mood's
    /// colours or the heat move.
    private func bakedBackdrop(
        width: Double, height: Double, colours: [Double], heat: Double, beam: OpaquePointer?
    ) -> OpaquePointer? {
        let key = [width.rounded(), height.rounded(), heat] + colours.map { ($0 * 255).rounded() }
        if let baked, baked.key == key { return baked.texture }
        if let baked { g_object_unref(UnsafeMutableRawPointer(baked.texture)) }
        baked = nil
        let top = Array(colours[0..<3]), bottom = Array(colours[3..<6]), light = Array(colours[6..<9])
        guard let made = tailscode_arena_backdrop_bake(widget, width, height, top, bottom, light, heat, beam) else { return nil }
        baked = (key, made)
        return made
    }

    /// The costs since the last call, as means in milliseconds, for the bench.
    func takeCosts() -> (step: Double, record: Double) {
        defer { costs = (0, 0, 0, 0) }
        return (costs.step / Double(max(1, costs.steps)), costs.record / Double(max(1, costs.records)))
    }

    /// Words held for the stage, for a check that the cache stays bounded.
    var wordsHeld: Int { words.count }
}
