import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The phone card's colours: the theme's dark palette whatever the desk is set to, because the
/// card is always dark, the way the Mac's and the iPhone's are.
struct PhoneInks: Equatable, Sendable {
    let ground: PartyInk
    let screen: PartyInk
    let label: PartyInk
    let accent: PartyInk
    let info: PartyInk
    let special: PartyInk
    let onAccent: PartyInk
    let themeID: String

    init(themeID: String) {
        let palette = MatrixTheme.palette(for: themeID, dark: true)
        let raised = PartyInk(hex: palette.canvasRaised)
        ground = raised.sunk(0.55)
        screen = raised.sunk(0.62)
        label = PartyInk(hex: palette.text)
        accent = PartyInk(hex: palette.accent)
        info = PartyInk(hex: palette.info)
        special = PartyInk(hex: palette.special)
        onAccent = Self.readable(on: accent)
        self.themeID = themeID
    }

    static var current: PhoneInks { PhoneInks(themeID: Preferences.themeID) }

    func ink(_ role: PhoneArt.Ink) -> PartyInk {
        switch role {
        case .ground: screen
        case .shade: PartyInk(red: 0.02, green: 0.02, blue: 0.03)
        case .label: label
        case .accent, .success: accent
        case .info: info
        case .special: special
        case .onAccent: onAccent
        }
    }

    /// The light of the stage: each colour at full brightness with its hue kept, a quarter of the
    /// way to white, as the Mac's and the iPhone's sidebars light theirs.
    var lights: [PartyInk] { [accent, info, special].map(Self.lit) }

    /// The tour's line: the accent brightened toward white, so even a deep accent reads on the card.
    var caption: PartyInk { accent.lifted(0.45) }

    static func lit(_ ink: PartyInk) -> PartyInk {
        let peak = max(ink.red, ink.green, ink.blue, 0.001)
        let lift = 0.25
        func raise(_ part: Double) -> Double { min(part / peak, 1) * (1 - lift) + lift }
        return PartyInk(red: raise(ink.red), green: raise(ink.green), blue: raise(ink.blue))
    }

    static func readable(on ink: PartyInk) -> PartyInk {
        0.2126 * ink.red + 0.7152 * ink.green + 0.0722 * ink.blue > 0.6 ? .black : .white
    }
}

/// Paints `PhoneArt`'s screens and the stage they hang on with cairo, the Linux card's half of
/// what the Mac draws on MidgarKit's stage.
enum PhonePaint {
    /// One phone as a picture `height` logical pixels tall at the display's `scale`.
    static func phone(_ stop: PhoneOffer.Stop, inks: PhoneInks, height: Double, scale: Int) -> OpaquePointer? {
        let factor = height * Double(scale) / PhoneArt.height
        let pixelsWide = Int32((PhoneArt.width * factor).rounded(.up))
        let pixelsHigh = Int32((PhoneArt.height * factor).rounded(.up))
        guard let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pixelsWide, pixelsHigh),
            let cr = cairo_create(surface)
        else { return nil }
        defer { cairo_destroy(cr) }
        cairo_scale(cr, factor, factor)
        for mark in PhoneArt.marks(for: stop) { draw(mark, on: cr, inks: inks) }
        cairo_surface_flush(surface)
        cairo_surface_set_device_scale(surface, Double(scale), Double(scale))
        return surface
    }

    /// The stage at hand time `time`: the light, the dust rising through it and the hand of
    /// phones, `band` pixels tall at the card's top with the light fading out below it.
    static func stage(
        _ cr: OpaquePointer, width: Double, height: Double, band: Double, time: Double, inks: PhoneInks,
        phones: [OpaquePointer], phoneHeight: Double, alpha: Double
    ) {
        cairo_push_group(cr)
        light(cr, width: width, band: band, time: time, inks: inks)
        dust(cr, width: width, band: band, time: time, inks: inks)
        hand(cr, width: width, band: band, phase: PhoneFan.phase(at: time), phones: phones, phoneHeight: phoneHeight)
        cairo_pop_group_to_source(cr)
        cairo_paint_with_alpha(cr, alpha)
    }

    /// The listing as a code on a white plate with a quiet zone, so a camera reads it on a dark card.
    static func code(_ cr: OpaquePointer, side: Double) {
        PartyInk.white.set(cr)
        agentsRoundedRect(cr, x: 0, y: 0, width: side, height: side, radius: 12)
        cairo_fill(cr)
        guard let code = try? QRCode.encode(PhoneOffer.listing, level: .medium) else { return }
        let quiet = 8.0
        let module = ((side - 2 * quiet) / Double(code.size)).rounded(.down)
        let origin = ((side - module * Double(code.size)) / 2).rounded()
        PartyInk.black.set(cr)
        for y in 0..<code.size {
            for x in 0..<code.size where code[x, y] {
                cairo_rectangle(cr, origin + Double(x) * module, origin + Double(y) * module, module, module)
            }
        }
        cairo_fill(cr)
    }

    /// Ribbons of the theme's light drifting slowly across the top of the card, fading out below
    /// the stage so the words under it sit on the card's own ground.
    private static func light(_ cr: OpaquePointer, width: Double, band: Double, time: Double, inks: PhoneInks) {
        cairo_save(cr)
        cairo_push_group(cr)
        cairo_set_operator(cr, CAIRO_OPERATOR_ADD)
        for (index, ink) in inks.lights.enumerated() {
            let turn = Double(index)
            let x = width * (0.18 + 0.32 * turn) + sin(time * 0.13 + turn * 2.1) * width * 0.14
            let y = band * (0.3 + 0.1 * turn) + cos(time * 0.11 + turn * 1.3) * band * 0.14
            cairo_save(cr)
            cairo_translate(cr, x, y)
            cairo_rotate(cr, -0.35 + 0.18 * sin(time * 0.07 + turn))
            cairo_scale(cr, width * 0.62, band * 0.34)
            let glow = cairo_pattern_create_radial(0, 0, 0, 0, 0, 1)
            cairo_pattern_add_color_stop_rgba(glow, 0, ink.red, ink.green, ink.blue, 0.62)
            cairo_pattern_add_color_stop_rgba(glow, 0.55, ink.red, ink.green, ink.blue, 0.22)
            cairo_pattern_add_color_stop_rgba(glow, 1, ink.red, ink.green, ink.blue, 0)
            cairo_set_source(cr, glow)
            cairo_arc(cr, 0, 0, 1, 0, 2 * .pi)
            cairo_fill(cr)
            cairo_pattern_destroy(glow)
            cairo_restore(cr)
        }
        cairo_pop_group_to_source(cr)
        let fade = cairo_pattern_create_linear(0, 0, 0, band * 1.45)
        cairo_pattern_add_color_stop_rgba(fade, 0, 0, 0, 0, 1)
        cairo_pattern_add_color_stop_rgba(fade, 0.62, 0, 0, 0, 0.8)
        cairo_pattern_add_color_stop_rgba(fade, 1, 0, 0, 0, 0)
        cairo_mask(cr, fade)
        cairo_pattern_destroy(fade)
        cairo_restore(cr)
    }

    /// Motes rising through the light, each on a course of its own that never repeats in step
    /// with another's.
    private static func dust(_ cr: OpaquePointer, width: Double, band: Double, time: Double, inks: PhoneInks) {
        let rise = band * 1.4
        let mote = PartyInk.white.mixed(with: inks.lights[0], 0.25)
        for index in 0..<motes {
            let seed = { (salt: Double) -> Double in
                let value = sin(Double(index) * 12.9898 + salt * 78.233) * 43758.5453
                return value - value.rounded(.down)
            }
            let speed = 6 + 10 * seed(1)
            let travelled = (time * speed + seed(2) * rise).truncatingRemainder(dividingBy: rise)
            let y = rise - travelled
            let x = width * seed(3) + sin(time * 0.4 + Double(index)) * 5
            let edge = min(max(y / (band * 0.2), 0), 1) * min(max((rise - y) / (band * 0.3), 0), 1)
            let twinkle = 0.55 + 0.45 * sin(time * (1.1 + seed(4)) + Double(index))
            let alpha = (0.22 + 0.5 * seed(5)) * twinkle * edge
            guard alpha > 0.01 else { continue }
            mote.set(cr, alpha: alpha)
            cairo_arc(cr, x, y, 0.5 + 1.1 * seed(6), 0, 2 * .pi)
            cairo_fill(cr)
        }
    }

    /// The hand of phones, `PhoneFan`'s poses laid out for the stage's width.
    private static func hand(
        _ cr: OpaquePointer, width: Double, band: Double, phase: Double, phones: [OpaquePointer],
        phoneHeight: Double
    ) {
        guard !phones.isEmpty else { return }
        let phoneWidth = phoneHeight * PhoneArt.width / PhoneArt.height
        let shown = min(phones.count, 5)
        let reach = Double(shown - 1) / 2
        let spread = min(0.62 * phoneWidth, (width * 0.9 - phoneWidth * 0.4) / max(reach, 1))
        let middle = band * 0.53
        shadow(cr, x: width / 2, y: middle + phoneHeight * 0.5, width: phoneWidth * 1.5)
        for pose in PhoneFan.poses(count: phones.count, phase: phase) {
            let away = abs(pose.seat)
            cairo_save(cr)
            cairo_translate(cr, width / 2 + pose.seat * spread, middle + band * 0.02 * away * away)
            cairo_rotate(cr, pose.roll)
            cairo_scale(cr, pose.scale, pose.scale)
            cairo_set_source_surface(cr, phones[pose.card], -phoneWidth / 2, -phoneHeight / 2)
            cairo_paint_with_alpha(cr, pose.opacity)
            if pose.dim > 0 {
                cairo_set_source_rgba(cr, 0, 0, 0, pose.dim * pose.opacity)
                cairo_mask_surface(cr, phones[pose.card], -phoneWidth / 2, -phoneHeight / 2)
            }
            cairo_restore(cr)
        }
    }

    private static func shadow(_ cr: OpaquePointer, x: Double, y: Double, width: Double) {
        cairo_save(cr)
        cairo_translate(cr, x, y)
        cairo_scale(cr, width / 2, width / 9)
        let soft = cairo_pattern_create_radial(0, 0, 0, 0, 0, 1)
        cairo_pattern_add_color_stop_rgba(soft, 0, 0, 0, 0, 0.45)
        cairo_pattern_add_color_stop_rgba(soft, 1, 0, 0, 0, 0)
        cairo_set_source(cr, soft)
        cairo_arc(cr, 0, 0, 1, 0, 2 * .pi)
        cairo_fill(cr)
        cairo_pattern_destroy(soft)
        cairo_restore(cr)
    }

    private static let motes = 48

    private static func draw(_ mark: PhoneArt.Mark, on cr: OpaquePointer, inks: PhoneInks) {
        switch mark {
        case .fill(let box, let radius, let ink, let alpha):
            inks.ink(ink).set(cr, alpha: alpha)
            agentsRoundedRect(cr, x: box.x, y: box.top, width: box.width, height: box.height, radius: radius)
            cairo_fill(cr)
        case .outline(let box, let radius, let ink, let alpha, let width):
            inks.ink(ink).set(cr, alpha: alpha)
            cairo_set_line_width(cr, width)
            agentsRoundedRect(
                cr, x: box.x + width / 2, y: box.top + width / 2, width: box.width - width,
                height: box.height - width, radius: max(radius - width / 2, 0))
            cairo_stroke(cr)
        case .stroke(let spots, let ink, let alpha, let width):
            guard let first = spots.first else { return }
            inks.ink(ink).set(cr, alpha: alpha)
            cairo_set_line_width(cr, width)
            cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
            cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND)
            cairo_move_to(cr, first.x, first.y)
            for spot in spots.dropFirst() { cairo_line_to(cr, spot.x, spot.y) }
            cairo_stroke(cr)
        case .shape(let spots, let ink, let alpha):
            guard let first = spots.first else { return }
            inks.ink(ink).set(cr, alpha: alpha)
            cairo_move_to(cr, first.x, first.y)
            for spot in spots.dropFirst() { cairo_line_to(cr, spot.x, spot.y) }
            cairo_close_path(cr)
            cairo_fill(cr)
        case .wash(let ink, let strength, let depth):
            let tint = inks.ink(ink)
            let fall = cairo_pattern_create_linear(0, 0, 0, depth)
            cairo_pattern_add_color_stop_rgba(fall, 0, tint.red, tint.green, tint.blue, strength)
            cairo_pattern_add_color_stop_rgba(fall, 1, tint.red, tint.green, tint.blue, 0)
            onScreen(cr) { cairo_set_source(cr, fall) }
            cairo_pattern_destroy(fall)
        case .glow(let spot, let radius, let ink, let alpha):
            let tint = inks.ink(ink)
            let glow = cairo_pattern_create_radial(spot.x, spot.y, 0, spot.x, spot.y, radius)
            cairo_pattern_add_color_stop_rgba(glow, 0, tint.red, tint.green, tint.blue, alpha)
            cairo_pattern_add_color_stop_rgba(glow, 1, tint.red, tint.green, tint.blue, 0)
            onScreen(cr) { cairo_set_source(cr, glow) }
            cairo_pattern_destroy(glow)
        case .clock(let text, let size, let box):
            clock(text, size: size, in: box, on: cr, ink: inks.label)
        }
    }

    /// Fills the screen inside the bezel's rounded corners with whatever `source` sets.
    private static func onScreen(_ cr: OpaquePointer, _ source: () -> Void) {
        let screen = PhoneArt.screen
        cairo_save(cr)
        agentsRoundedRect(cr, x: screen.x, y: screen.top, width: screen.width, height: screen.height, radius: 52)
        cairo_clip(cr)
        source()
        cairo_paint(cr)
        cairo_restore(cr)
    }

    private static func clock(
        _ text: String, size: Double, in box: PhoneArt.Box, on cr: OpaquePointer, ink: PartyInk
    ) {
        guard let layout = pango_cairo_create_layout(cr) else { return }
        defer { g_object_unref(UnsafeMutableRawPointer(layout)) }
        let font = pango_font_description_from_string("Sans")
        pango_font_description_set_weight(font, PANGO_WEIGHT_LIGHT)
        pango_font_description_set_absolute_size(font, size * Double(PANGO_SCALE))
        pango_layout_set_font_description(layout, font)
        pango_font_description_free(font)
        pango_layout_set_text(layout, text, -1)
        var width: Int32 = 0
        var height: Int32 = 0
        pango_layout_get_pixel_size(layout, &width, &height)
        ink.set(cr, alpha: 0.95)
        cairo_move_to(cr, box.x + (box.width - Double(width)) / 2, box.top + (box.height - Double(height)) / 2)
        pango_cairo_show_layout(cr, layout)
    }
}
