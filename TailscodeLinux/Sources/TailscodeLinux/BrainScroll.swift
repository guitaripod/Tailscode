import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension Gtk {
    /// One thing a scroll controller heard, as the toolkit reported it.
    struct ScrollEvent: Sendable {
        enum Kind: Int32, Sendable {
            case began = 0
            case moved = 1
            case ended = 2
            case glide = 3
        }

        var kind: Kind
        /// How far, down the content: pixels for a touchpad (`precise`), notches of a wheel
        /// otherwise, which a wheel with fine steps sends in fractions. For a glide, the speed
        /// the lifted gesture left, in pixels a second.
        var dy: Double
        var precise = false
        /// The pointer is over a scrolled window of the toolkit's own inside the widget, one
        /// with something to scroll.
        var overScroller = false

        static func notch(_ dy: Double) -> ScrollEvent { ScrollEvent(kind: .moved, dy: dy) }
    }

    /// Hears every vertical scroll event on `widget` as it is, fractions of a notch and a
    /// touchpad's pixels included. `capture` hears it on its way down, before anything has taken
    /// it; otherwise after the widgets inside have had it. The answer to an event that moves is
    /// whether it stops here.
    static func onScrollStream(
        _ widget: UnsafeMutablePointer<GtkWidget>, capture: Bool, kinetic: Bool = false, probe: Bool = false,
        _ handler: @escaping @Sendable (ScrollEvent) -> Bool
    ) {
        _ = releaseInstalled
        let box = Unmanaged.passRetained(ScrollStreamBox(handler)).toOpaque()
        let callback: @convention(c) (Int32, Double, Int32, UnsafeMutableRawPointer?) -> gboolean = {
            kind, dy, flags, raw in
            guard let raw, let kind = ScrollEvent.Kind(rawValue: kind) else { return 0 }
            let event = ScrollEvent(kind: kind, dy: dy, precise: flags & 1 != 0, overScroller: flags & 2 != 0)
            return Unmanaged<ScrollStreamBox>.fromOpaque(raw).takeUnretainedValue().handler(event) ? 1 : 0
        }
        tailscode_connect_scroll_stream(widget, capture ? 1 : 0, kinetic ? 1 : 0, probe ? 1 : 0, callback, box)
    }

    final class ScrollStreamBox: @unchecked Sendable {
        let handler: @Sendable (ScrollEvent) -> Bool
        init(_ handler: @escaping @Sendable (ScrollEvent) -> Bool) { self.handler = handler }
    }
}

extension BrainHost {
    /// The transcript's window heard a scroll event, before anything under the pointer took it:
    /// the turn it belongs to is kept here for every Megatron of the pane (`ScrollTurn`).
    func pageHeard(_ event: Gtk.ScrollEvent) {
        let now = BrainClock.now
        switch event.kind {
        case .began: scrollTurn.began(at: now)
        case .moved: scrollTurn.arrived(at: now)
        case .ended: scrollTurn.ended(at: now)
        case .glide: break
        }
    }
}

extension BrainView {
    /// A scroll event passes over this row on its way to what is under the pointer. Over an open
    /// Megatron the turn is told so. A turn the page owns stays the page's: the list and the
    /// account decline it themselves, and a scrolled window of the toolkit's own, which would
    /// take it, is passed over by moving the page from here and stopping the event.
    func scrollPassing(_ event: Gtk.ScrollEvent) -> Bool {
        guard event.kind == .moved, row.open, stage != nil, let host else { return false }
        host.scrollTurn.passedInside()
        guard host.scrollTurn.standing == .page, event.overScroller, let movePage = host.scrollPage else {
            return false
        }
        movePage(event.dy, event.precise)
        return true
    }

    /// A scroll event came back up through this row with nothing inside having taken it. A turn
    /// that began inside the Megatron ends here, at the edge of whatever was scrolled, instead of
    /// moving the chat; any other goes on to the page.
    func scrollSurfaced(_ event: Gtk.ScrollEvent) -> Bool {
        guard event.kind == .moved, row.open, stage != nil, let host else { return false }
        return host.scrollTurn.stopsInside()
    }

    /// Whether a scroller of this Megatron takes an event that would move it by `delta` (positive
    /// toward its start) where it stands. A view no pane holds decides every event on its own.
    func scrollClaims(_ delta: Double, in place: ScrollHandoff.Metrics) -> Bool {
        guard let host else { return ScrollHandoff.notch(delta, in: place) == .inner }
        return host.scrollTurn.claims(delta, in: place)
    }

    /// One event as the window delivers it, from the page's window down to the list or the
    /// account and back up, for the harness and the checks: whether the page was left still.
    @discardableResult
    func playScroll(_ event: Gtk.ScrollEvent, overAccount: Bool) -> Bool {
        host?.pageHeard(event)
        if scrollPassing(event) { return true }
        let taken = overAccount ? account?.scrolled(event) : list?.scrolled(event)
        if taken == true { return true }
        return scrollSurfaced(event)
    }
}
