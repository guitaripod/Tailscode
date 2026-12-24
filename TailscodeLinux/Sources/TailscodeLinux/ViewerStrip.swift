import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The filmstrip under the viewer's page: every picture it holds as a small tile, the one being
/// shown wider in the middle, a press or a drag along it turning to any of them.
///
/// It is one paint widget that draws the tiles near the page (`ViewerFilmstrip`) from the previews
/// the store already holds, so a feed of five hundred pictures costs the dozen tiles in sight. It
/// slides to the next page rather than jumping there, unless motion is reduced.
final class ViewerStrip: @unchecked Sendable {
    /// What a tile draws: its texture, or 0 while it has none, and how to ask for one.
    struct Source {
        let texture: (Int) -> UInt
        let ask: (Int) -> Void
    }

    static let height: Int32 = 60

    let widget: UnsafeMutablePointer<GtkWidget>
    var source: Source?
    /// A tile was pressed or dragged to.
    var chosen: ((Int) -> Void)?

    private let paint = PaintLayer()
    private var count = 0
    private var index = 0
    /// The page the strip is centred on as it is drawn, which follows `index` a frame at a time.
    private var drawn = 0.0
    private var tick: guint = 0
    private var lastFrame = 0.0
    private var pressed = 0.0

    init() {
        widget = paint.widget
        gtk_widget_set_size_request(widget, -1, Self.height)
        gtk_widget_set_hexpand(widget, 1)
        gtk_widget_set_vexpand(widget, 0)
        gtk_widget_set_can_focus(widget, 0)
        tailscode_set_accessible_hidden(widget, 1)
        paint.draw = { [weak self] snapshot, width, height in self?.draw(snapshot, width, height) }
        Gtk.onPressDrag(
            widget,
            begin: { [weak self] x, _ in
                Gtk.onMain { [weak self] in
                    self?.pressed = x
                    self?.choose(at: x)
                }
            },
            update: { [weak self] dx, _ in
                Gtk.onMain { [weak self] in
                    guard let self, abs(dx) > 6 else { return }
                    self.scrub(by: dx)
                }
            }, end: { _, _ in }, cancel: {})
        _ = Gtk.onScroll(widget) { [weak self] notch in
            Gtk.onMain { [weak self] in
                guard let self, self.count > 1 else { return }
                self.chosen?(min(max(0, self.index + (notch > 0 ? 1 : -1)), self.count - 1))
            }
            return true
        }
    }

    /// Shows `count` pictures with the page at `index`. `settled` puts the strip there at once, for
    /// other pictures than the ones it held.
    func show(count: Int, index: Int, settled: Bool) {
        self.count = count
        self.index = index
        gtk_widget_set_visible(widget, count > 1 ? 1 : 0)
        if settled || !RepeatingMotion.allowed || abs(Double(index) - drawn) > Double(ViewerFilmstrip.reach) {
            drawn = Double(index)
        } else {
            slide()
        }
        paint.redraw()
    }

    func redraw() { paint.redraw() }

    private var dragStart = 0
    private func choose(at x: Double) {
        dragStart = index
        guard let hit = tile(at: x) else { return }
        dragStart = hit
        if hit != index { chosen?(hit) }
    }

    private func scrub(by dx: Double) {
        let step = Int((dx / (ViewerFilmstrip.tile + ViewerFilmstrip.gap)).rounded())
        let next = min(max(0, dragStart + step), count - 1)
        if next != index { chosen?(next) }
    }

    private func tile(at x: Double) -> Int? {
        let width = Double(gtk_widget_get_width(widget))
        return ViewerFilmstrip.window(count: count, index: index).first { at in
            let frame = frame(of: at, width: width)
            return x >= frame.x - ViewerFilmstrip.gap / 2 && x < frame.x + frame.width + ViewerFilmstrip.gap / 2
        }
    }

    /// A tile's place with the page `drawn` of the way between two: the wide one shrinks as the next
    /// grows, so the strip's length never changes.
    private func frame(of at: Int, width: Double) -> PictureFlight.Rect {
        let near = max(0, 1 - abs(Double(at) - drawn))
        let wide = ViewerFilmstrip.tile + (ViewerFilmstrip.chosen - ViewerFilmstrip.tile) * near
        let step = ViewerFilmstrip.tile + ViewerFilmstrip.gap
        let away = Double(at) - drawn
        let middle = width / 2 + away * step
            + min(1, max(-1, away)) * (ViewerFilmstrip.chosen - ViewerFilmstrip.tile) / 2
        return PictureFlight.Rect(
            x: middle - wide / 2, y: (Double(Self.height) - ViewerFilmstrip.tile) / 2, width: wide,
            height: ViewerFilmstrip.tile)
    }

    private func draw(_ snapshot: PaintSnapshot, _ width: Double, _ height: Double) {
        guard count > 1, let source else { return }
        let accent = PresenceRGB(hex: MatrixTheme.palette.accent) ?? PresenceRGB(red: 1, green: 1, blue: 1)
        for at in ViewerFilmstrip.window(count: count, index: Int(drawn.rounded())) {
            let place = frame(of: at, width: width)
            guard place.x + place.width > 0, place.x < width else { continue }
            if at == index {
                fill(snapshot, place, inset: -2, red: accent.red, green: accent.green, blue: accent.blue, alpha: 1)
            }
            fill(snapshot, place, inset: 0, red: 0.16, green: 0.16, blue: 0.18, alpha: 1)
            let bits = source.texture(at)
            guard bits != 0, let texture = OpaquePointer(bitPattern: Int(bitPattern: bits)) else {
                source.ask(at)
                continue
            }
            let aspect = Double(tailscode_texture_width(texture)) / Double(max(1, tailscode_texture_height(texture)))
            let whole = PictureFlight.fill(aspect: aspect, frame: place)
            let opacity = at == index ? 1 : 0.62
            gtk_snapshot_push_opacity(snapshot.raw, opacity)
            tailscode_snap_push_rounded_clip(
                snapshot.raw, place.x, place.y, place.width, place.height, ViewerFilmstrip.radius)
            tailscode_snap_texture(snapshot.raw, texture, whole.x, whole.y, whole.width, whole.height)
            gtk_snapshot_pop(snapshot.raw)
            gtk_snapshot_pop(snapshot.raw)
        }
    }

    private func fill(
        _ snapshot: PaintSnapshot, _ place: PictureFlight.Rect, inset: Double, red: Double, green: Double,
        blue: Double, alpha: Double
    ) {
        let x = place.x + inset, y = place.y + inset
        let width = place.width - 2 * inset, height = place.height - 2 * inset
        var ink = GdkRGBA(red: Float(red), green: Float(green), blue: Float(blue), alpha: Float(alpha))
        var all = graphene_rect_t(
            origin: graphene_point_t(x: Float(x), y: Float(y)),
            size: graphene_size_t(width: Float(width), height: Float(height)))
        tailscode_snap_push_rounded_clip(snapshot.raw, x, y, width, height, ViewerFilmstrip.radius - inset)
        gtk_snapshot_append_color(snapshot.raw, &ink, &all)
        gtk_snapshot_pop(snapshot.raw)
    }

    /// Follows the page a frame at a time and stops once it is there.
    private func slide() {
        guard tick == 0 else { return }
        lastFrame = Self.now
        tick = tailscode_add_owned_tick(
            widget,
            { raw in
                guard let raw else { return 0 }
                return Unmanaged<Link>.fromOpaque(raw).takeUnretainedValue().strip?.step() == true ? 1 : 0
            }, Unmanaged.passRetained(Link(self)).toOpaque())
    }

    private func step() -> Bool {
        let now = Self.now
        let elapsed = min(0.05, now - lastFrame)
        lastFrame = now
        let left = Double(index) - drawn
        drawn += left * (1 - exp(-elapsed * 16))
        if abs(Double(index) - drawn) < 0.004 { drawn = Double(index) }
        paint.redraw()
        guard drawn != Double(index) else {
            tick = 0
            return false
        }
        return true
    }

    private final class Link {
        weak var strip: ViewerStrip?
        init(_ strip: ViewerStrip) { self.strip = strip }
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }
}
