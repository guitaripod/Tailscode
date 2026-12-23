import AppKit
import TailscodeCore

extension SelfTest {
    /// The Power page as a hand works it, with nothing on a screen: every area has its row, each
    /// control writes the setting and shows on the page the moment it moves, a preset lights only while
    /// it is worn, the way back is offered only when there is one, and the stage stands where a window
    /// of that size has room for it.
    static func checkPowerPage() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("power page case failed: \(label)") }
            checks += 1
        }
        let asSet = Power.current.setting
        defer { PowerStore.update { $0 = asSet } }
        PowerStore.update { $0 = .standard }
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        let pane = PowerPane(into: column) { column.addArrangedSubview(NSView()) }
        for area in PowerArea.allCases {
            try expect((pane.row(area) != nil) == (area != .keys), "\(area) has a row where a Mac can show it")
        }
        try expect(pane.litPreset == .standard && !pane.canReset, "as it ships the page says so and offers no way back")

        pane.drive("lists:off")
        try expect(
            !Power.current.isOn(.lists) && pane.row(.lists)?.isOpen == false && pane.litPreset == nil && pane.canReset,
            "an area turned off folds, is kept, and the page stops calling itself standard")
        pane.drive("lists:on")
        pane.drive("chat:1.6")
        try expect(
            abs(Power.current.wear(.chat).strength - 1.6) < 0.001 && Power.current.wear(.lists).strength == 1,
            "a strength is one area's own")
        pane.drive("chat:1.02")
        try expect(Power.current.wear(.chat).strength == 1, "and comes to rest where its style was drawn")
        pane.drive("pick:max")
        try expect(pane.stage.tier == .four, "a level picked on the stage is the stage's")
        PowerStore.update { $0 = PowerPreset.most.applied(to: $0) }
        try await Task.sleep(for: .seconds(0.3))
        try expect(pane.litPreset == .most, "the page follows a change made somewhere else")
        checks += try await checkPowerPlacing(pane, column)
        return checks
    }

    /// The page in windows of four shapes, each reached from the last in one step as a tile is: the stage
    /// over the controls, beside them, among them, and over them again, never wider than its window.
    private static func checkPowerPlacing(_ pane: PowerPane, _ column: NSStackView) async throws -> Int {
        let page = PowerPaneView(
            pane, controls: SettingsColumnsView(sections: SettingsColumnsView.sections(of: column, folding: nil)))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 680), styleMask: [.titled, .resizable], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 740, height: 680))
        window.contentView = holder
        holder.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: holder.topAnchor), page.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            page.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
        ])
        var checks = 0
        for (width, height, scrolls) in [(740.0, 680.0, false), (1000, 520, false), (640, 460, true), (1500, 900, false)] {
            window.setContentSize(NSSize(width: width, height: height))
            for _ in 0..<3 {
                holder.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(60))
            }
            let stage = pane.stage.convert(pane.stage.bounds, to: page)
            let isScrolled = pane.stage.enclosingScrollView != nil
            guard isScrolled == scrolls, stage.width > 300, stage.minX >= 0, stage.maxX <= width,
                holder.frame.width == width
            else {
                throw SelfTestFailure(
                    "power page case failed: at \(Int(width)) by \(Int(height)) the stage stands at \(stage), scrolled \(isScrolled)")
            }
            checks += 1
        }
        window.close()
        return checks
    }
}
