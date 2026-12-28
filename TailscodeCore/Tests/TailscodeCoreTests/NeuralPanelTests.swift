import Foundation
import Testing

@testable import TailscodeCore

/// The panels of a desk's Ironwit: the design is untouched until somebody asks for something else,
/// and every setup a person can make leaves each panel inside the row and off its neighbours.
@Suite("Neural panels")
struct NeuralPanelTests {
    typealias M = NeuralStageMetrics

    private let widths: [Double] = [380, 460, 560, 700, 860, 1000, 1300, 1700, 2400]
    private let sizes: [Double] = [0.6, 0.8, 1, 1.3, 1.8, 2.5, 5]

    private func make(_ width: Double, _ panels: NeuralPanels, viewport: Double? = 900) -> M {
        M.make(width: width, density: .comfortable, viewportHeight: viewport, panels: panels)
    }

    private func every(_ size: Double, hidden: Set<NeuralPanel> = [], side: NeuralPanelSetup.ColumnSide = .left)
        -> NeuralPanels
    {
        NeuralPanels(
            scales: Dictionary(uniqueKeysWithValues: NeuralPanel.allCases.map { ($0, size) }), hidden: hidden,
            columnSide: side)
    }

    private var hiddenSets: [Set<NeuralPanel>] {
        let hideable = NeuralPanel.allCases.filter(\.canHide)
        return (0..<(1 << hideable.count)).map { mask in
            Set(hideable.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element))
        }
    }

    @Test("a setup nobody made lays the row out as the design, to the point")
    func standardIsTheDesign() {
        for width in widths {
            let design = M.make(width: width, density: .comfortable, viewportHeight: 900)
            #expect(make(width, NeuralPanelSetup.standard.resolved(zoom: 1) { _ in 1 }) == design)
            for panel in NeuralPanel.allCases { #expect(design.seen(by: panel) == design) }
        }
    }

    @Test("every setup keeps each panel inside the row, apart from the others and of a finite size")
    func everySetupHolds() {
        for width in widths {
            for size in sizes {
                for hidden in hiddenSets {
                    for side in NeuralPanelSetup.ColumnSide.allCases {
                        for viewport in [nil, 420, 900] as [Double?] {
                            let m = make(width, every(size, hidden: hidden, side: side), viewport: viewport)
                            check(m, "\(width) at \(size) without \(hidden.map(\.rawValue)) on the \(side), \(viewport ?? 0)")
                        }
                    }
                }
            }
        }
    }

    @Test("one panel alone at its largest or smallest leaves the rest whole")
    func onePanelAtATime() {
        for width in widths {
            for panel in NeuralPanel.allCases {
                for size in sizes {
                    for side in NeuralPanelSetup.ColumnSide.allCases {
                        let m = make(width, NeuralPanels(scales: [panel: size], columnSide: side))
                        check(m, "\(width) with \(panel.rawValue) at \(size) on the \(side)")
                    }
                }
            }
        }
    }

    private func check(_ m: M, _ what: String) {
        let row = NeuralRect(x: 0, y: 0, width: m.width, height: m.rowHeight)
        func inside(_ r: NeuralRect, _ name: String) {
            #expect(r.width.isFinite && r.height.isFinite && r.width >= 0 && r.height >= 0, "\(name): \(what)")
            #expect(
                r.x >= -0.01 && r.maxX <= row.maxX + 0.01 && r.y >= -0.01 && r.maxY <= row.maxY + 0.01,
                "\(name) \(r) leaves \(row): \(what)")
        }
        for (rect, name) in [(m.stage, "head"), (m.list, "list"), (m.footer, "footer"), (m.column, "column")] {
            inside(rect, name)
        }
        if let chips = m.filterChips { inside(chips, "chips") }
        #expect(m.panels.shows(.head) == (m.stage.width > 0), "the head: \(what)")
        #expect(m.panels.shows(.steps) == (m.listRows.height > 0), "the steps: \(what)")
        #expect(m.panels.shows(.controls) == (m.footer.height > 0), "the footer: \(what)")
        #expect(m.card.height > 0 && m.card.picture.maxX <= m.width && m.card.text.maxX <= m.width + 0.01, "the card: \(what)")
        #expect(m.seen(by: .card).width >= min(m.width, M.panelFloor) - 0.01, "the card's own width: \(what)")
        guard m.arrangement == .split else { return }
        inside(m.readout, "account")
        inside(m.story, "story")
        #expect(m.readout.width > 200, "the account keeps a width: \(what)")
        #expect(m.column.maxX <= m.readout.x + 0.01 || m.readout.maxX <= m.column.x + 0.01, "side by side: \(what)")
        #expect(m.isMirrored == (m.panels.hasColumn && m.column.x > m.readout.x), "the side: \(what)")
        if let detail = m.detail {
            #expect(m.panels.shows(.detail) && detail.x >= m.story.maxX, "the detail: \(what)")
            #expect(detail.width / m.panels.scale(.detail) >= M.detailMin - 0.01, "the detail's least: \(what)")
            #expect(m.story.width / m.panels.scale(.story) >= M.storyMin - 0.01, "the story's least: \(what)")
        }
        if !m.panels.hasColumn { #expect(m.readout.x == 0 && m.readout.width == m.width, "the story alone: \(what)") }
    }

    @Test("a panel's own points are the row's divided by its size, and the row count is the row's")
    func seenByAPanel() {
        let m = make(1700, NeuralPanels(scales: [.steps: 1.5, .story: 1.25]))
        let steps = m.seen(by: .steps)
        #expect(abs(steps.listRowHeight - M.make(width: 1700, density: .comfortable).listRowHeight) < 1e-9)
        #expect(steps.rowsShown == m.rowsShown)
        #expect(abs(steps.list.width * 1.5 - m.list.width) < 1e-9)
        #expect(abs(m.seen(by: .story).story.width * 1.25 - m.story.width) < 1e-9)
        #expect(m.seen(by: .head) == m)
    }

    @Test("a larger step list takes more of the row and gives up rows, never the pane")
    func largerSteps() {
        let design = make(1700, .standard)
        let large = make(1700, NeuralPanels(scales: [.steps: 1.8]))
        #expect(large.column.width > design.column.width)
        #expect(large.column.width <= 1700 * M.columnMostShare + 1)
        #expect(large.rowsShown < design.rowsShown)
        #expect(large.stage.width <= design.stage.width)
        #expect(large.stage.x > 0)
    }

    @Test("the leader ends on the hairline on either side, on roads of 45 degrees")
    func leaderOnEitherSide() throws {
        let nodes = [NeuralPoint(180, 200), NeuralPoint(320, 260), NeuralPoint(460, 220), NeuralPoint(300, 420)]
        for side in NeuralPanelSetup.ColumnSide.allCases {
            let m = make(1300, NeuralPanels(columnSide: side))
            for node in nodes {
                let line = try #require(NeuralLeader.line(forNodeAt: node, in: m, around: nodes))
                let end = m.point(forDesign: try #require(line.route.last))
                #expect(abs(end.x - m.hairlineX) < 1.5, "\(side) \(node)")
                #expect(m.hairlineX == (side == .left ? m.readout.x : m.readout.maxX))
                #expect(line.route.first == node)
                for (a, b) in zip(line.route, line.route.dropFirst()) {
                    let (dx, dy) = (abs(a.x - b.x), abs(a.y - b.y))
                    #expect(dx < 1e-6 || dy < 1e-6 || abs(dx - dy) < 1e-6)
                }
            }
        }
        #expect(NeuralLeader.line(forNodeAt: nodes[0], in: make(1300, NeuralPanels(hidden: [.head])), around: nodes) == nil)
    }

    @Test("a size is the panel's own, else the whole's, else the chat's, and the zoom is on each")
    func cascade() {
        let chat: (TypeArea) -> Double = { $0 == .answer ? 1.4 : $0 == .mono ? 0.9 : 1.1 }
        let nothing = NeuralPanelSetup.standard
        #expect(nothing.scale(of: .story, chat: chat) == 1.4)
        #expect(nothing.scale(of: .detail, chat: chat) == 0.9)
        #expect(nothing.scale(of: .steps, chat: chat) == 1.1)
        #expect(nothing.scale(of: .head, chat: chat) == 1)
        let whole = nothing.sizingWhole(to: 1.2)
        for panel in NeuralPanel.allCases { #expect(whole.scale(of: panel, chat: chat) == 1.2) }
        let one = whole.sizing(.steps, to: 1)
        #expect(one.scale(of: .steps, chat: chat) == 1)
        #expect(one.source(of: .steps) == .own)
        #expect(one.source(of: .story) == .whole)
        #expect(nothing.source(of: .story) == .chat)
        #expect(one.sizing(.steps, to: nil) == whole)
        #expect(abs(one.resolved(zoom: 1.5, chat: chat).scale(.story) - 1.8) < 1e-9)
    }

    @Test("the card and the story cannot be taken away, by any road")
    func whatStays() {
        #expect(NeuralPanelSetup(hidden: Set(NeuralPanel.allCases)).hidden == [.head, .steps, .detail, .controls])
        #expect(NeuralPanelSetup.standard.showing(.story, false) == .standard)
        #expect(NeuralPanels(hidden: [.card, .story]).hidden.isEmpty)
    }

    @Test("a size no window could show is brought to one that it can")
    func wildSizes() {
        let panels = NeuralPanels(scales: [.card: .nan, .head: -3, .steps: .infinity, .story: 900])
        #expect(panels.scale(.card) == 1 && panels.scale(.steps) == 1)
        #expect(panels.scale(.head) == NeuralPanels.lowest && panels.scale(.story) == NeuralPanels.highest)
    }
}

/// The store, which is the process's own defaults: one test at a time.
@Suite("Neural panel store", .serialized)
struct NeuralPanelStoreTests {
    private func preserving(_ body: () throws -> Void) rethrows {
        let before = NeuralPanelStore.current()
        defer { NeuralPanelStore.set(before) }
        NeuralPanelStore.reset()
        try body()
    }

    private var stored: [String] {
        UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasPrefix(NeuralPanelStore.keyPrefix) }
    }

    @Test("what was set is what a new launch reads, and a reset leaves nothing behind")
    func roundTrip() throws {
        try preserving {
            let setup = NeuralPanelSetup(
                whole: 1.2, sizes: [.steps: 1.5, .story: 1], hidden: [.head, .controls], columnSide: .right)
            NeuralPanelStore.set(setup)
            NeuralPanelStore.forget()
            #expect(NeuralPanelStore.current() == setup)
            #expect(stored.count == 5)
            NeuralPanelStore.update { $0.sizing(.steps, to: nil).showing(.head, true) }
            NeuralPanelStore.forget()
            #expect(NeuralPanelStore.current().size(of: .steps) == nil)
            #expect(NeuralPanelStore.current().hidden == [.controls])
            NeuralPanelStore.reset()
            #expect(stored.isEmpty)
            NeuralPanelStore.forget()
            #expect(NeuralPanelStore.current().isStandard)
        }
    }

    @Test("names and sizes another version wrote are read for what they can mean")
    func strangers() {
        preserving {
            UserDefaults.standard.set("head,hologram,story", forKey: NeuralPanelStore.hiddenKey)
            UserDefaults.standard.set("ceiling", forKey: NeuralPanelStore.sideKey)
            UserDefaults.standard.set(-4, forKey: NeuralPanelStore.sizeKey(.steps))
            NeuralPanelStore.forget()
            let read = NeuralPanelStore.current()
            #expect(read.hidden == [.head] && read.columnSide == .left && read.size(of: .steps) == nil)
            for key in stored { UserDefaults.standard.removeObject(forKey: key) }
            NeuralPanelStore.forget()
        }
    }
}

@Suite("The room a hidden head leaves")
struct NeuralHeadlessTests {
    @Test func theStepsTakeIt() {
        for viewport in [nil, 700, 900, 1300] as [Double?] {
            let made = NeuralStageMetrics.make(
                width: 1420, density: .comfortable, viewportHeight: viewport, panels: NeuralPanels(hidden: [.head]))
            #expect(made.brainHeight - made.list.maxY < made.listRowHeight, "\(String(describing: viewport))")
            #expect(made.rowHeight <= max(viewport ?? .infinity, made.listRowHeight))
        }
    }
}

@Suite("The picture of Ironwit's panels")
struct NeuralPanelMapTests {
    private func map(_ setup: NeuralPanelSetup, width: Double = 640) -> NeuralPanelMap {
        NeuralPanelMap.make(setup: setup, drawnWidth: width) { _ in 1 }
    }

    @Test func everyPanelThatIsThereHasATileInsideThePicture() {
        for size in [0.6, 1, 1.6, 2.5] {
            for side in NeuralPanelSetup.ColumnSide.allCases {
                let made = map(NeuralPanelSetup(whole: size, columnSide: side))
                #expect(Set(made.tiles.map(\.panel)).isSuperset(of: [.card, .head, .steps, .story, .controls]))
                for tile in made.tiles {
                    #expect(tile.frame.x >= -0.5 && tile.frame.maxX <= made.width + 0.5)
                    #expect(tile.frame.y >= -0.5 && tile.frame.maxY <= made.height + 0.5)
                    for bar in tile.bars + tile.zones {
                        #expect(bar.x >= tile.frame.x - 0.5 && bar.maxX <= tile.frame.maxX + 0.5)
                        #expect(bar.y >= tile.frame.y - 0.5 && bar.maxY <= tile.frame.maxY + 0.5)
                    }
                }
            }
        }
    }

    @Test func aHiddenPanelLeavesThePicture() {
        for panel in NeuralPanel.allCases where panel.canHide {
            #expect(!map(NeuralPanelSetup(hidden: [panel])).tiles.contains { $0.panel == panel })
        }
    }

    @Test func theNameGrowsWithItsPanelAlone() {
        let plain = map(.standard)
        let large = map(NeuralPanelSetup(sizes: [.story: 1.5]))
        func size(_ map: NeuralPanelMap, _ panel: NeuralPanel) -> Double {
            map.tiles.first { $0.panel == panel }?.titleSize ?? 0
        }
        #expect(size(large, .story) > size(plain, .story))
        #expect(size(large, .steps) == size(plain, .steps))
    }
}
