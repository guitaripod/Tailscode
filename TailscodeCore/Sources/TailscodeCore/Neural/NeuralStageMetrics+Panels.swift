import Foundation

/// What the sizes, the hidden panels and the side of the column do to the layout.
extension NeuralStageMetrics {
    /// The width a closed card has in its own points in a row of `width`: what its words are
    /// measured at before the row's metrics are made.
    public static func cardWidth(rowWidth width: Double, panels: NeuralPanels) -> Double {
        width / fitting(panels, width: width).scale(.card)
    }

    /// The panels as a row of `width` can hold them: nothing is magnified until it is narrower,
    /// in its own points, than `panelFloor`.
    static func fitting(_ panels: NeuralPanels, width: Double) -> NeuralPanels {
        guard panels != .standard, width > 0 else { return panels }
        let most = max(width / panelFloor, 1)
        return capped(panels) { panel in
            switch panel {
            case .card, .controls: return most
            default: return NeuralPanels.highest
            }
        }
    }

    /// The panels of a stacked row, where every one of them has the row's whole width.
    static func stacking(_ panels: NeuralPanels, width: Double) -> NeuralPanels {
        guard panels != .standard, width > 0 else { return panels }
        let most = max(width / panelFloor, 1)
        return capped(panels) { $0 == .head ? max(width / headMin, 1) : most }
    }

    static func capped(_ panels: NeuralPanels, most: (NeuralPanel) -> Double) -> NeuralPanels {
        NeuralPanels(
            scales: Dictionary(
                uniqueKeysWithValues: NeuralPanel.allCases.map { ($0, min(panels.scale($0), most($0))) }),
            hidden: panels.hidden, columnSide: panels.columnSide)
    }

    /// Whether the story, at its size, still has room beside the column. With no column there is
    /// nothing to stand beside and the story has the row.
    static func standsBeside(_ panels: NeuralPanels, width: Double) -> Bool {
        guard panels != .standard, panels.hasColumn else { return true }
        let account = width - gutter - columnWidth(rowWidth: width, panels: panels)
        return account / panels.scale(.story) >= min(accountFloor, width - gutter - splitColumnWidth(rowWidth: width))
    }

    /// The column at the size of the larger of its two panels, held to a share of the row.
    static func columnWidth(rowWidth width: Double, panels: NeuralPanels) -> Double {
        guard panels.hasColumn else { return 0 }
        let design = splitColumnWidth(rowWidth: width)
        let zoom = max(
            panels.shows(.head) ? panels.scale(.head) : 0, panels.shows(.steps) ? panels.scale(.steps) : 0)
        guard zoom != 1 else { return design }
        let most = max(design, (width * columnMostShare).rounded())
        return min(max((design * zoom).rounded(), min(columnLeast, design)), most)
    }

    static func headWidth(
        rowWidth width: Double, columnWidth column: Double, split: Bool, panels: NeuralPanels
    ) -> Double {
        guard panels.shows(.head) else { return 0 }
        let design = split ? splitColumnWidth(rowWidth: width) : headWidth(rowWidth: width)
        return min(design * panels.scale(.head), column)
    }

    /// The same layout with the column on the right of the account.
    func mirrored() -> NeuralStageMetrics {
        let shift = width - column.width
        let mirroredReadout = readout.mirrored(in: width)
        let accountShift = mirroredReadout.x - readout.x
        return with(
            card: card, stage: stage.offsetBy(dx: shift),
            stageHover: NeuralRect(
                x: mirroredReadout.maxX, y: 0, width: stage.maxX + shift - mirroredReadout.maxX,
                height: stage.height),
            column: column.offsetBy(dx: shift), filterChips: filterChips?.offsetBy(dx: shift),
            list: list.offsetBy(dx: shift), listHeader: listHeader.offsetBy(dx: shift),
            listRows: listRows.offsetBy(dx: shift), listHint: listHint?.offsetBy(dx: shift),
            readout: mirroredReadout, account: mirroredReadout, story: story.offsetBy(dx: accountShift),
            detail: detail?.offsetBy(dx: accountShift))
    }

    func with(
        card: Card, stage: NeuralRect, stageHover: NeuralRect, column: NeuralRect, filterChips: NeuralRect?,
        list: NeuralRect, listHeader: NeuralRect, listRows: NeuralRect, listHint: NeuralRect?,
        readout: NeuralRect, account: NeuralRect, story: NeuralRect, detail: NeuralRect?
    ) -> NeuralStageMetrics {
        NeuralStageMetrics(
            width: width, density: density, input: input, arrangement: arrangement, filterStyle: filterStyle,
            readoutType: readoutType, card: card, stage: stage, stageHover: stageHover, column: column,
            filterPanel: filterPanel, filterChips: filterChips, list: list, listHeader: listHeader,
            listRows: listRows, listHint: listHint, listRowHeight: listRowHeight, rowsShown: rowsShown,
            readout: readout, accountLayout: accountLayout, account: account, story: story, detail: detail,
            footer: footer, brainHeight: brainHeight, rowHeight: rowHeight,
            narrowAccountHeight: narrowAccountHeight, isPhone: isPhone, panels: panels)
    }

    /// The layout in one panel's own points: every length divided by what the panel is magnified
    /// by, so a view that lays itself out from it never knows it is being looked at closer. The
    /// client magnifies the view by `panels.scale(panel)`.
    public func seen(by panel: NeuralPanel) -> NeuralStageMetrics {
        let zoom = panels.scale(panel)
        guard zoom != 1 else { return self }
        let k = 1 / zoom
        return NeuralStageMetrics(
            width: width * k, density: density, input: input, arrangement: arrangement,
            filterStyle: filterStyle, readoutType: readoutType, card: card.scaled(by: k),
            stage: stage.scaled(by: k), stageHover: stageHover.scaled(by: k), column: column.scaled(by: k),
            filterPanel: filterPanel?.scaled(by: k), filterChips: filterChips?.scaled(by: k),
            list: list.scaled(by: k), listHeader: listHeader.scaled(by: k), listRows: listRows.scaled(by: k),
            listHint: listHint?.scaled(by: k), listRowHeight: listRowHeight * k, rowsShown: rowsShown,
            readout: readout.scaled(by: k), accountLayout: accountLayout, account: account.scaled(by: k),
            story: story.scaled(by: k), detail: detail?.scaled(by: k), footer: footer.scaled(by: k),
            brainHeight: brainHeight * k, rowHeight: rowHeight * k,
            narrowAccountHeight: narrowAccountHeight * k, isPhone: isPhone, panels: panels)
    }
}
