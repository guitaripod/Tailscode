import Foundation

/// An Ironwit in miniature: where every panel stands and how large its type is, for the page that
/// sets them. The rectangles are `NeuralStageMetrics`'s own for a wide window, brought down to the
/// width the picture is drawn at, so what the page shows is what an open Ironwit does.
///
/// A panel that was taken away has no tile, and its neighbours have already taken its room.
public struct NeuralPanelMap: Equatable, Sendable {
    /// One panel of the picture, in the points it is drawn at.
    public struct Tile: Equatable, Sendable {
        public let panel: NeuralPanel
        public let frame: NeuralRect
        /// The band the panel's name and size are written in.
        public let title: NeuralRect
        /// The size the panel's name is set in, which grows with the panel.
        public let titleSize: Double
        /// The lines, rows or buttons the panel is full of, as plain bars.
        public let bars: [NeuralRect]
        /// The zones of the head, by `NeuralZone`'s own order; empty for every other panel.
        public let zones: [NeuralRect]
    }

    public let width: Double
    public let height: Double
    public let tiles: [Tile]

    /// The window the picture is of: a full desktop window, wide enough for three columns.
    public static let windowWidth = 1440.0
    public static let windowHeight = 900.0
    static let cardGap = 28.0
    static let inset = 8.0
    static let nameSize = 11.0
    static let nameLeast = 8.0
    static let nameMost = 22.0

    public static func make(
        setup: NeuralPanelSetup, drawnWidth: Double, density: ChatDensity = .comfortable,
        chat: (TypeArea) -> Double
    ) -> NeuralPanelMap {
        let panels = setup.resolved(zoom: 1, chat: chat)
        let metrics = NeuralStageMetrics.make(
            width: windowWidth, density: density, viewportHeight: windowHeight, panels: panels)
        let k = max(drawnWidth, 1) / windowWidth
        let below = metrics.cardHeight + cardGap
        var places: [(NeuralPanel, NeuralRect)] = [
            (.card, NeuralRect(x: 0, y: 0, width: metrics.width, height: metrics.cardHeight))
        ]
        if panels.shows(.head) { places.append((.head, metrics.stage)) }
        if let chips = metrics.filterChips {
            places.append(
                (.steps, NeuralRect(x: chips.x, y: chips.y, width: chips.width, height: metrics.list.maxY - chips.y)))
        }
        places.append((.story, metrics.detail == nil ? metrics.account : metrics.story))
        if let detail = metrics.detail { places.append((.detail, detail)) }
        if panels.shows(.controls) { places.append((.controls, metrics.footer)) }
        let tiles = places.map { panel, rect in
            tile(
                panel, in: (panel == .card ? rect : rect.offsetBy(dy: below)).scaled(by: k),
                size: panels.scale(panel), k: k)
        }
        return NeuralPanelMap(width: metrics.width * k, height: (below + metrics.rowHeight) * k, tiles: tiles)
    }

    private static func tile(_ panel: NeuralPanel, in frame: NeuralRect, size: Double, k: Double) -> Tile {
        let titleSize = min(max(nameSize * size, nameLeast), nameMost, max(frame.height * 0.6, 1))
        let isStrip = panel == .card || panel == .controls
        let band = isStrip ? frame.height : min(titleSize * 1.5, frame.height)
        let top = isStrip ? 0 : min(inset, frame.height * 0.1)
        let title = NeuralRect(
            x: frame.x + inset, y: frame.y + top, width: max(frame.width - 2 * inset, 0), height: band)
        let body = NeuralRect(
            x: title.x, y: title.maxY + inset / 2, width: title.width,
            height: max(frame.maxY - title.maxY - inset * 1.5, 0))
        return Tile(
            panel: panel, frame: frame, title: title, titleSize: titleSize,
            bars: bars(of: panel, frame: frame, body: body, unit: size * k), zones: zones(of: panel, body: body))
    }

    /// What fills a panel, at the panel's own size: rows for the steps, lines for the words, a run
    /// of buttons at the end of the strips.
    private static func bars(of panel: NeuralPanel, frame: NeuralRect, body: NeuralRect, unit: Double) -> [NeuralRect] {
        switch panel {
        case .head: return []
        case .card, .controls: return buttons(in: frame, unit: unit)
        case .steps:
            return lines(
                in: body, pitch: NeuralStageMetrics.listRowHeight(input: .pointer) * unit, thickness: 9 * unit,
                measure: body.width, widths: [0.82, 0.64, 0.9, 0.55, 0.74, 0.68])
        case .story:
            return lines(
                in: body, pitch: 24 * unit, thickness: 8 * unit,
                measure: min(NeuralStageMetrics.proseMeasure * unit, body.width), widths: [1, 0.94, 0.98, 0.6, 0, 0.97, 0.9, 0.45, 0])
        case .detail:
            return lines(
                in: body, pitch: 21 * unit, thickness: 7 * unit, measure: body.width,
                widths: [0.5, 0.72, 0.4, 0.64, 0.8, 0.33, 0.58])
        }
    }

    private static func lines(
        in body: NeuralRect, pitch: Double, thickness: Double, measure: Double, widths: [Double]
    ) -> [NeuralRect] {
        guard pitch > 0.5, body.width > 0 else { return [] }
        let count = Int((body.height / pitch).rounded(.down))
        return (0..<max(count, 0)).compactMap { index in
            let share = widths[index % widths.count]
            guard share > 0 else { return nil }
            return NeuralRect(
                x: body.x, y: body.y + (Double(index) + 0.5) * pitch - thickness / 2, width: measure * share,
                height: thickness)
        }
    }

    private static func buttons(in frame: NeuralRect, unit: Double) -> [NeuralRect] {
        let height = min(16 * unit, frame.height * 0.6)
        let gap = 10 * unit
        var right = frame.maxX - inset
        var made: [NeuralRect] = []
        for width in [40, 56, 48].map({ $0 * unit }) where right - width > frame.x + frame.width * 0.6 {
            made.append(NeuralRect(x: right - width, y: frame.y + (frame.height - height) / 2, width: width, height: height))
            right -= width + gap
        }
        return made
    }

    /// The zones where the head has them, in the largest picture that fits under the name.
    private static func zones(of panel: NeuralPanel, body: NeuralRect) -> [NeuralRect] {
        guard panel == .head, body.width > 0, body.height > 0 else { return [] }
        let box = NeuralGlyphGeometry.viewBox
        let k = min(body.width / box.width, body.height / box.height)
        let left = body.x + (body.width - box.width * k) / 2
        let top = body.y + (body.height - box.height * k) / 2
        let side = 52 * k
        return NeuralZone.allCases.map { zone in
            NeuralRect(
                x: left + (zone.center.x - box.x) * k - side / 2, y: top + (zone.center.y - box.y) * k - side / 2,
                width: side, height: side)
        }
    }

    /// The picture in words, for someone who does not see it.
    public static func spoken(setup: NeuralPanelSetup, chat: (TypeArea) -> Double) -> String {
        NeuralPanel.allCases.filter(setup.shows).map { panel in
            "\(panel.title) \(TypeScale.reading(Int((setup.scale(of: panel, chat: chat) * 100).rounded())))"
        }.joined(separator: ", ")
    }
}
