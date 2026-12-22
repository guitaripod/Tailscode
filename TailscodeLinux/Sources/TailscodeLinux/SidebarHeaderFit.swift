import CGtkShim

/// What the bar over the chat list has room for.
///
/// The name goes first, then the iPhone and video, which are rows in the gear menu as well. New
/// chat, pictures and settings are never given up: a bar that holds more than it is wide pushes its
/// last button out of the window.
struct SidebarHeaderFit: Equatable {
    let title: Bool
    let video: Bool
    let device: Bool

    /// One button, as the stylesheet draws it, and what stands between two.
    static let door: Int32 = 34
    static let gap: Int32 = 6
    private static let edges: Int32 = 12

    /// `trailing` is what stands at the far end, and `reserved` what sometimes joins it: room for
    /// that is kept from the name alone, so the name never comes and goes with an unread chat.
    static func plan(
        width: Int32, title: Int32, trailing: Int32, reserved: Int32, pictures: Bool
    ) -> SidebarHeaderFit {
        let kept: Int32 = pictures ? 2 : 1
        func needs(_ doors: Int32) -> Int32 { doors * (door + gap) + trailing + edges }
        let all = needs(kept + 2)
        return SidebarHeaderFit(
            title: width >= all + reserved + title + gap, video: width >= needs(kept + 1),
            device: width >= all)
    }
}

extension MainWindow {
    /// The bar as it stands: what is at its far end, measured, against the width the list has.
    func fitSidebarHeader(width: Int32) {
        guard sidebarTitleWidth > 0, let sidebarTitle, let sidebarGear else { return }
        let gear = ChatPane.naturalWidth(sidebarGear)
        let readAll = readAllButton.map(ChatPane.naturalWidthWhileHidden) ?? 0
        let reading = readAllButton.map { gtk_widget_get_visible($0) != 0 } ?? false
        let pictures = imageDoor.map { gtk_widget_get_visible($0.ring.widget) != 0 } ?? false
        let extra = readAll + SidebarHeaderFit.gap
        let fit = SidebarHeaderFit.plan(
            width: width, title: sidebarTitleWidth, trailing: gear + (reading ? extra : 0),
            reserved: reading ? 0 : extra, pictures: pictures)
        for (widget, shown) in [
            (sidebarTitle, fit.title), (videoRing?.widget, fit.video), (deviceDoor, fit.device),
        ] {
            guard let widget, (gtk_widget_get_visible(widget) != 0) != shown else { continue }
            gtk_widget_set_visible(widget, shown ? 1 : 0)
        }
    }
}
