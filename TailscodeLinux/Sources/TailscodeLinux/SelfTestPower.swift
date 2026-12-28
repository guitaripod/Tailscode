import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// The Power page as a hand works it, with nothing on a screen: every area has its row, each
    /// control writes the setting and shows on the stage the moment it moves, a preset lights only
    /// while it is worn, the page follows a change made elsewhere, and the way back is offered only
    /// when there is one. The stylesheet it reloads carries a rule for everything Core says moves,
    /// and for nothing else.
    static func checkPowerPage() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("power: \(label)") }
            checks += 1
        }
        let asSet = Power.current.setting
        defer { PowerStore.update { $0 = asSet } }
        PowerStore.update { $0 = .standard }

        let page = adw_preferences_page_new()!
        let holder = g_object_ref_sink(UnsafeMutableRawPointer(page))
        defer { g_object_unref(holder) }
        let live = PowerPageLive(page)
        let stage = g_object_ref_sink(UnsafeMutableRawPointer(live.stage.root))
        defer { g_object_unref(stage) }
        for area in PowerArea.allCases {
            try expect((live.row(area) != nil) == ![.touch, .keys].contains(area), "\(area) has a row where this desk can show it")
        }
        try expect(live.litPreset == .standard && !live.canReset, "it opens on what the app ships, with nothing to take back")
        try expect(live.stage.isRingLit && live.stage.wornTier == .top, "the stage opens lit, at the highest level")
        try expect(live.row(.sound)?.isOpen == false && live.row(.box)?.isOpen == true, "an area turned off keeps its slider away")

        live.row(.box)?.flip(false)
        try expect(!Power.current.isOn(.box) && !live.stage.isRingLit, "the ring's switch puts the stage's ring out at once")
        try expect(live.litPreset == nil && live.canReset, "and what a hand has set of its own is no preset")
        live.row(.box)?.flip(true)
        try expect(live.stage.isRingLit && live.litPreset == .standard, "turned on again it is as it shipped")

        live.row(.lists)?.slide(1.4)
        try expect(Power.current.wear(.lists).strength == 1.4, "a strength slid is the strength worn")
        live.row(.lists)?.slide(1.02)
        try expect(Power.current.wear(.lists).strength == 1, "and one let go beside as drawn comes to rest there")

        live.stage.pick(.three)
        try expect(live.stage.shownName == Power.current.title(.three), "the level picked is called by its name beside the box")
        live.row(.names)?.flip(false)
        try expect(live.stage.shownName.isEmpty, "and by none once names are turned off")

        PowerStore.update { $0 = PowerPreset.subtle.applied(to: $0) }
        live.read()
        try expect(live.litPreset == .subtle && live.row(.window)?.isOpen == false, "a change made elsewhere stands on the page")

        let whole = PowerStylesheet.rules(for: .standard, dark: true)
        for tier in PowerTier.lit {
            let move = Power.standard.moment(from: .rest, to: tier)
            try expect(
                whole.contains("@keyframes \(PowerStylesheet.quakeClass(tier)) ") == (move?.quake != nil),
                "\(tier) shudders on GTK's own clock where Core says the box shakes, and only there")
            try expect(
                whole.contains(".\(PowerStylesheet.shiftClass(from: .rest, to: tier)) {"), "\(tier) picked moves the box")
            try expect(whole.contains(".\(PowerStylesheet.nameClass(tier)) {"), "\(tier)'s name is lit in its own light")
        }
        try expect(
            !whole.contains("translateY"), "nothing in the sheet moves the window, whose every widget would be styled again for it")
        let ring = AuraPainter()
        ring.wear(.top)
        let held = g_object_ref_sink(UnsafeMutableRawPointer(ring.widget))
        defer { g_object_unref(held) }
        gtk_widget_measure(ring.widget, GTK_ORIENTATION_HORIZONTAL, -1, nil, nil, nil, nil)
        gtk_widget_allocate(ring.widget, 1500, 110, -1, nil)
        let painted = tailscode_widget_painted_area(ring.widget)
        try expect(
            painted >= 0 && painted < 1500 * 110 * 0.05,
            "the ring at rest is drawn by the GPU, not painted at the box's size: \(Int(painted)) square points")
        var off = PowerSetting.standard
        off.isOn = false
        try expect(PowerStylesheet.rules(for: Power(off), dark: true).isEmpty, "with power off nothing is left to move or light")
        return checks
    }
}
