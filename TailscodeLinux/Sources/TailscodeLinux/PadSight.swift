import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// What tells one thing on a surface from another: the widget, and which of its links it is.
struct PadName: Hashable, Sendable {
    let at: UInt
    var part = 0
}

/// One thing the ring can stand on.
struct PadThing {
    let name: PadName
    let widget: UnsafeMutablePointer<GtkWidget>
    let deed: TailscodePadDeed
    let link: UnsafePointer<CChar>?
    let hasMenu: Bool

    var ground: PadScene.Ground {
        switch tailscode_pad_ground(widget) {
        case TAILSCODE_PAD_GROUND_HELD: return .held
        case TAILSCODE_PAD_GROUND_HOLDS_ITSELF: return .holdsItself
        default: return .plain
        }
    }

    /// The card an agent asks on that it is on.
    var card: UnsafeMutablePointer<GtkWidget>? { tailscode_pad_asks(widget) }
    /// The button that says no to what an agent asks here.
    var refusal: UnsafeMutablePointer<GtkWidget>? { tailscode_pad_says_no(widget) }

    func isIn(_ around: UnsafeMutablePointer<GtkWidget>?) -> Bool {
        around.map { widget == $0 || gtk_widget_is_ancestor(widget, $0) != 0 } ?? false
    }
}

/// Everything that can be pressed on one surface at one moment: a window, or the menu that is open over it.
/// It holds on to every widget it names, so none of them goes while the ring may still be on it.
final class PadSight {
    let surface: UnsafeMutablePointer<GtkWidget>
    let things: [PadThing]
    let scrollers: [UnsafeMutablePointer<GtkWidget>]
    private(set) var look = PadLook<PadName>()
    private let raw: UnsafeMutablePointer<TailscodePadSight>

    /// - Parameter home: the box the page is about, where the ring begins.
    init(of surface: UnsafeMutablePointer<GtkWidget>, home: UnsafeMutablePointer<GtkWidget>? = nil) {
        self.surface = surface
        raw = tailscode_pad_look(surface)
        let targets = UnsafeBufferPointer(start: raw.pointee.targets, count: Int(raw.pointee.count))
        let areas = UnsafeBufferPointer(start: raw.pointee.areas, count: Int(raw.pointee.area_count))
        things = targets.map {
            PadThing(
                name: PadName(at: UInt(bitPattern: $0.widget), part: $0.link == nil ? 0 : Int($0.link_index) + 1), widget: $0.widget,
                deed: $0.deed, link: $0.link.map { UnsafePointer($0) }, hasMenu: $0.has_menu != 0)
        }
        scrollers = areas.map(\.widget)
        let written = tailscode_pad_writing(surface).flatMap { tailscode_pad_has_words($0) != 0 ? $0 : nil }
        look = PadLook(
            names: things.map(\.name),
            spots: targets.map {
                PadSpot(frame: SplitRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height), area: $0.area < 0 ? nil : Int($0.area))
            },
            areas: areas.map {
                var room: Set<PadDirection> = []
                if $0.up != 0 { room.insert(.up) }
                if $0.down != 0 { room.insert(.down) }
                if $0.left != 0 { room.insert(.left) }
                if $0.right != 0 { room.insert(.right) }
                return PadArea(
                    frame: SplitRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height), room: room,
                    within: $0.within < 0 ? nil : Int($0.within))
            },
            home: home.flatMap { Self.main(of: things, in: $0) },
            turns: Set(things.indices.filter { things[$0].deed == TAILSCODE_PAD_TURN || things[$0].widget == written }),
            asks: Self.asks(things))
    }

    /// What a part of the window is there for: the largest thing in it, and not a box to tick at its edge.
    static func main(of things: [PadThing], in part: UnsafeMutablePointer<GtkWidget>) -> Int? {
        func size(_ widget: UnsafeMutablePointer<GtkWidget>) -> Int32 { gtk_widget_get_width(widget) * gtk_widget_get_height(widget) }
        return things.indices.filter { things[$0].isIn(part) }.max { size(things[$0].widget) < size(things[$1].widget) }
    }

    /// The first thing on every card an agent asks on.
    private static func asks(_ things: [PadThing]) -> [Int] {
        var seen: Set<UnsafeMutablePointer<GtkWidget>> = []
        return things.indices.filter { things[$0].card.map { seen.insert($0).inserted } ?? false }
    }

    deinit { tailscode_pad_look_free(raw) }

    func thing(_ name: PadName?) -> PadThing? { index(name).map { things[$0] } }
    func index(_ name: PadName?) -> Int? { name.flatMap { name in things.firstIndex { $0.name == name } } }

    /// The part that scrolls around a thing, the innermost that still can, or the largest there is.
    func scroller(of name: PadName?, upAndDown: Bool = true) -> UnsafeMutablePointer<GtkWidget>? {
        var next = index(name).flatMap { look.spots[$0].area }
        while let at = next {
            if PadPage(scrollers[at], upAndDown).runs { return scrollers[at] }
            next = look.areas[at].within
        }
        guard upAndDown || index(name) == nil else { return nil }
        return scrollers.indices.filter { PadPage(scrollers[$0], upAndDown).runs }
            .max { look.areas[$0].frame.width * look.areas[$0].frame.height < look.areas[$1].frame.width * look.areas[$1].frame.height }
            .map { scrollers[$0] }
    }

    /// What of a thing is in sight, so a ring round something as long as a page is seen at all.
    func shown(_ index: Int, at frame: SplitRect) -> SplitRect {
        guard let area = look.spots[index].area else { return frame }
        let page = look.areas[area].frame
        let left = max(frame.x, page.x), top = max(frame.y, page.y)
        let right = min(frame.maxX, page.maxX), foot = min(frame.maxY, page.maxY)
        return right - left < 8 || foot - top < 8 ? frame : SplitRect(x: left, y: top, width: right - left, height: foot - top)
    }
}

/// One way a scrolled part of a surface goes, as numbers.
struct PadPage {
    let adjustment: UnsafeMutablePointer<GtkAdjustment>

    init(_ scroller: UnsafeMutablePointer<GtkWidget>, _ upAndDown: Bool) {
        adjustment = upAndDown ? gtk_scrolled_window_get_vadjustment(op(scroller)) : gtk_scrolled_window_get_hadjustment(op(scroller))
    }

    var at: Double {
        get { gtk_adjustment_get_value(adjustment) }
        nonmutating set { gtk_adjustment_set_value(adjustment, newValue) }
    }
    var seen: Double { gtk_adjustment_get_page_size(adjustment) }
    var least: Double { gtk_adjustment_get_lower(adjustment) }
    var most: Double { max(least, gtk_adjustment_get_upper(adjustment) - seen) }
    var runs: Bool { most - least > 1 }

    func kept(_ value: Double) -> Double { min(max(value, least), most) }
}
