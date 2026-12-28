import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// Ironwit's panels held to their setup on real widgets: each stands in the rectangle Core gives it
/// at the size it was given, one that was taken away is gone and comes back where it was, the
/// column changes sides, and all of it happens to a row that is already open.
extension SelfTest {
    private static let panelSetups: [(name: String, panels: NeuralPanels)] = [
        ("standard", .standard),
        ("large", NeuralPanels(scales: Dictionary(uniqueKeysWithValues: NeuralPanel.allCases.map { ($0, 1.5) }))),
        ("large story", NeuralPanels(scales: [.story: 1.6, .detail: 1.3])),
        ("large steps", NeuralPanels(scales: [.steps: 1.5, .controls: 1.4])),
        ("no head", NeuralPanels(hidden: [.head])),
        ("no steps", NeuralPanels(hidden: [.steps])),
        ("no detail", NeuralPanels(hidden: [.detail])),
        ("no controls", NeuralPanels(hidden: [.controls])),
        ("story alone", NeuralPanels(scales: [.story: 1.3], hidden: [.head, .steps, .detail, .controls])),
        ("right", NeuralPanels(columnSide: .right)),
        ("large right", NeuralPanels(scales: [.head: 1.3, .steps: 1.3, .story: 1.2], columnSide: .right)),
    ]

    static func checkBrainPanels(_ expect: (Bool, String) throws -> Void) throws {
        let was = BrainPanels.override
        defer { BrainPanels.override = was }
        let (brains, builder) = try brainRows()
        var open = brains[1]
        open.open = true
        let policy: () -> NeuralOpenPolicy? = { builder.brainPolicy }
        for width in [1420, 760] {
            BrainPanels.override = .standard
            let bed = try BrainBed(row: open, width: width, key: "st-panels-\(width)", policy: policy)
            _ = brainPump(2) { bed.view.stage != nil && bed.view.account != nil }
            for (name, panels) in panelSetups + [panelSetups[0]] {
                BrainPanels.override = panels
                bed.view.panelsChanged()
                _ = brainPump(0.25)
                try panelsStand(bed, "\(name) at \(width)", expect)
            }
            bed.close()
        }
        try checkPanelKeys(open, policy: policy, expect)
    }

    private static func panelsStand(
        _ bed: BrainBed, _ name: String, _ expect: (Bool, String) throws -> Void
    ) throws {
        let view = bed.view
        let m = view.currentMetrics
        let panels = m.panels
        func near(_ part: UnsafeMutablePointer<GtkWidget>?, _ rect: NeuralRect) -> Bool {
            guard let part else { return false }
            let at = bed.rect(of: part)
            return abs(at.x - rect.x) <= 2 && abs(at.y - rect.y) <= 2 && abs(at.w - rect.width) <= 2.5
                && abs(at.h - rect.height) <= 2.5
        }
        /// The strip keeps its own height and stands in the middle of the room it is given.
        func centred(_ part: UnsafeMutablePointer<GtkWidget>?, _ rect: NeuralRect) -> Bool {
            guard let part else { return false }
            let at = bed.rect(of: part)
            return abs(at.x - rect.x) <= 2 && abs(at.w - rect.width) <= 2.5 && at.h <= rect.height + 1.5
                && abs(at.y + at.h / 2 - rect.y - rect.height / 2) <= 2
        }
        func at(_ part: UnsafeMutablePointer<GtkWidget>?) -> String {
            guard let part else { return "none" }
            let box = bed.rect(of: part)
            return "\(Int(box.x)),\(Int(box.y)) \(Int(box.w))x\(Int(box.h))"
        }
        try expect(view.phase == .open, "panels: \(name): the turn stays open")
        try expect(
            abs(Double(gtk_widget_get_height(bed.widget)) - m.openHeight) <= 1.5,
            "panels: \(name): the row is \(Int(m.openHeight)) tall (\(gtk_widget_get_height(bed.widget)))")
        try expect(
            panels.shows(.head) ? near(view.stage?.visibleLayers.first, m.stage) : view.stage == nil,
            "panels: \(name): the head is there or gone (\(at(view.stage?.visibleLayers.first)) for \(m.stage))")
        try expect(
            panels.shows(.steps) ? near(view.filters?.canvas, m.filterChips ?? .zero) : view.filters == nil && view.list == nil,
            "panels: \(name): the steps are there or gone (\(at(view.filters?.canvas)) for \(String(describing: m.filterChips)))")
        if panels.shows(.steps), m.arrangement == .split, let list = view.list {
            let at = bed.rect(of: list.canvas)
            try expect(
                abs(at.x - m.list.x) <= 2 && abs(at.w - list.canvasWidth * panels.scale(.steps)) <= 2.5,
                "panels: \(name): the list is at its size and in its column (\(Int(at.x)), \(Int(at.w)))")
        }
        try expect(
            panels.shows(.controls) ? centred(view.footer?.widget, m.footer.offsetBy(dy: m.narrowExtra)) : view.footer == nil,
            "panels: \(name): the controls are there or gone (\(at(view.footer?.widget)) for \(m.footer))")
        let story = m.arrangement == .split
            ? m.readout : NeuralRect(x: 0, y: m.list.y, width: m.width, height: m.narrowAccountHeight)
        try expect(near(view.account?.root, story), "panels: \(name): the story stands where Core puts it (\(at(view.account?.root)) for \(story))")
    }

    /// With no head and no buttons Esc still closes the turn, and a replay still runs and stops.
    private static func checkPanelKeys(
        _ open: BrainRow, policy: @escaping () -> NeuralOpenPolicy?, _ expect: (Bool, String) throws -> Void
    ) throws {
        BrainPanels.override = NeuralPanels(hidden: [.head, .controls])
        let bed = try BrainBed(row: open, width: 1420, key: "st-panels-keys", policy: policy)
        defer { bed.close() }
        _ = brainPump(2) { bed.view.account != nil }
        try expect(bed.view.phase == .open && bed.view.stage == nil, "panels: a turn opens without a head")
        bed.view.toggleReplay()
        try expect(bed.view.model.isReplaying, "panels: a turn without a head replays")
        bed.view.toggleReplay()
        try expect(!bed.view.model.isReplaying, "panels: and stops")
        if let zone = bed.view.model.steps.first?.zone {
            bed.view.dive(into: zone)
            try expect(bed.view.model.browseState.list.isFiltered, "panels: a zone narrows the steps where there is no head")
        }
        let turn = bed.view.turnID
        for _ in 0..<8 where bed.host.choices[turn] != false { _ = bed.view.escapePressed() }
        try expect(bed.host.choices[turn] == false, "panels: Esc closes a turn that has neither head nor buttons")
    }
}
