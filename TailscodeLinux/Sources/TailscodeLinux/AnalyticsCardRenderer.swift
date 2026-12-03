import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Paints `AnalyticsShare.Card` through cairo and Pango. Where a line goes and what it says are
/// Core's: this walks the card's panels, fills and clips each one, stacks its blocks at the
/// heights Core gives them, and decides only how a bar, a number and a track are drawn.
enum AnalyticsCardRenderer {
    typealias Card = AnalyticsShare.Card
    typealias Block = AnalyticsShare.Block

    static let family = "Inter, Cantarell, sans-serif"

    static func png(
        _ share: AnalyticsShare, selection: ShareSelection, scale: Double = 2, dark: Bool? = nil
    ) -> Data? {
        render(share, selection: selection, scale: scale, dark: dark)?.png
    }

    static func render(
        _ share: AnalyticsShare, selection: ShareSelection, scale: Double = 2, dark: Bool? = nil
    ) -> PosterSurface? {
        paint(share.card(selection, dark: dark ?? MatrixTheme.palette.isDark), scale: scale)
    }

    static func paint(_ card: Card, scale: Double) -> PosterSurface? {
        let poster = PosterSurface(
            width: Int((card.canvasWidth * scale).rounded()),
            height: Int((card.height * scale).rounded()), scale: scale)
        guard poster.isUsable, let cr = cairo_create(poster.surface) else { return nil }
        defer { cairo_destroy(cr) }
        cairo_scale(cr, scale, scale)
        let painter = Painter(cr: cr, card: card)
        painter.canvas()
        for panel in card.panels { painter.panel(panel) }
        painter.footer()
        return poster
    }
}

private struct Painter {
    typealias Card = AnalyticsShare.Card
    typealias Block = AnalyticsShare.Block

    let cr: OpaquePointer
    let card: Card
    var palette: AnalyticsShare.Palette { card.palette }

    private func rgb(_ hex: String) -> (red: Double, green: Double, blue: Double) {
        Contrast.channels(hex) ?? (0.5, 0.5, 0.5)
    }

    private func setColor(_ hex: String, alpha: Double = 1) {
        let color = rgb(hex)
        cairo_set_source_rgba(cr, color.red, color.green, color.blue, alpha)
    }

    func canvas() {
        cairo_save(cr)
        setColor(palette.canvas)
        cairo_paint(cr)
        if palette.canvasEnd != palette.canvas {
            let top = rgb(palette.canvas)
            let foot = rgb(palette.canvasEnd)
            if let fall = cairo_pattern_create_linear(0, 0, card.canvasWidth * 0.25, card.height) {
                cairo_pattern_add_color_stop_rgb(fall, 0, top.red, top.green, top.blue)
                cairo_pattern_add_color_stop_rgb(fall, 1, foot.red, foot.green, foot.blue)
                cairo_set_source(cr, fall)
                cairo_paint(cr)
                cairo_pattern_destroy(fall)
            }
        }
        cairo_restore(cr)
    }

    func panel(_ panel: Card.Panel) {
        let rect = panel.rect
        cairo_save(cr)
        if panel.surface == .raised {
            BrainPainter.round(cr, rect.x, rect.y, rect.width, rect.height, panel.corner)
            setColor(palette.raised)
            cairo_fill_preserve(cr)
            setColor(palette.rule, alpha: 0.6)
            cairo_set_line_width(cr, 1)
            cairo_stroke(cr)
            BrainPainter.round(cr, rect.x, rect.y, rect.width, rect.height, panel.corner)
            cairo_clip(cr)
        } else {
            cairo_new_path(cr)
            cairo_rectangle(cr, rect.x, rect.y, rect.width, rect.height)
            cairo_clip(cr)
        }
        let content = panel.content
        var y = content.y
        for block in panel.blocks {
            self.block(block, x: content.x, y: y, metrics: panel.metrics)
            y += Card.height(block, in: panel.metrics)
        }
        cairo_restore(cr)
    }

    func footer() {
        guard let footer = card.footer else { return }
        let rect = footer.rect
        let face = font(footer.size, weight: .regular)
        let rightWidth = estimatedWidth(footer.right, size: footer.size)
        let dim = rgb(palette.textDim)
        let leftWidth = max(40, rect.width - rightWidth - 32)
        _ = tailscode_poster_text_leaded(
            cr, footer.left, face, rect.x, rect.y, leftWidth, 0, Int32(footer.leftLines),
            footer.size * 1.28, 0, dim.red, dim.green, dim.blue, 1)
        _ = tailscode_poster_text_leaded(
            cr, footer.right, face, rect.x + rect.width - rightWidth, rect.y, 0, 0, 1, 0, 0,
            dim.red, dim.green, dim.blue, 1)
    }

    enum Weight: String {
        case regular = ""
        case medium = "Medium "
        case semibold = "Semi-Bold "
        case bold = "Bold "
    }

    private func font(_ size: Double, weight: Weight) -> String {
        "\(AnalyticsCardRenderer.family) \(weight.rawValue)\(size)px"
    }

    @discardableResult
    private func text(
        _ string: String, x: Double, y: Double, width: Double = 0, size: Double,
        weight: Weight = .regular, ink: String, alignment: Int32 = 0, lines: Int = 1,
        tracking: Double = 0, tabular: Bool = false
    ) -> Double {
        let color = rgb(ink)
        if tabular {
            return tabularText(
                string, x: x, y: y, width: width, size: size, weight: weight, ink: color,
                alignment: alignment)
        }
        return tailscode_poster_text_leaded(
            cr, string, font(size, weight: weight), x, y, width, alignment, Int32(lines),
            size * 1.28, tracking, color.red, color.green, color.blue, 1)
    }

    /// A number set in tabular figures, its layout made for this call: the card's preview is
    /// drawn off the GTK thread, and the shim's instrumented measurement path keeps one layout
    /// cache for the whole process, which two threads may not share.
    @discardableResult
    private func tabularText(
        _ string: String, x: Double, y: Double, width: Double, size: Double, weight: Weight,
        ink: (red: Double, green: Double, blue: Double), alignment: Int32
    ) -> Double {
        guard let layout = pango_cairo_create_layout(cr),
            let description = pango_font_description_from_string(font(size, weight: weight))
        else { return 0 }
        defer { g_object_unref(UnsafeMutableRawPointer(layout)) }
        pango_layout_set_font_description(layout, description)
        pango_font_description_free(description)
        if width >= 1 {
            pango_layout_set_width(layout, Int32(width * Double(PANGO_SCALE)))
            pango_layout_set_wrap(layout, PANGO_WRAP_WORD_CHAR)
            pango_layout_set_ellipsize(layout, PANGO_ELLIPSIZE_END)
            pango_layout_set_height(layout, -1)
        }
        pango_layout_set_alignment(
            layout,
            alignment == 1 ? PANGO_ALIGN_CENTER : (alignment == 2 ? PANGO_ALIGN_RIGHT : PANGO_ALIGN_LEFT))
        pango_layout_set_text(layout, string, -1)
        if let attributes = pango_attr_list_new(),
            let features = pango_attr_font_features_new("tnum")
        {
            pango_attr_list_insert(attributes, features)
            pango_layout_set_attributes(layout, attributes)
            pango_attr_list_unref(attributes)
        }
        var measuredHeight: Int32 = 0
        pango_layout_get_pixel_size(layout, nil, &measuredHeight)
        cairo_set_source_rgba(cr, ink.red, ink.green, ink.blue, 1)
        cairo_move_to(cr, x, y)
        pango_cairo_show_layout(cr, layout)
        return Double(measuredHeight)
    }

    /// How wide a run of text is drawn, at the estimate Core lays it out with: the same glyph
    /// width on every desk, and no toolkit call from the thread the picture is painted on.
    private func estimatedWidth(_ string: String, size: Double) -> Double {
        Double(string.count) * size * Card.glyphWidth
    }

    private func block(_ block: Block, x: Double, y: Double, metrics: Card.Metrics) {
        let s = metrics.scale
        let width = metrics.contentWidth
        let size = Card.fontSize(block, in: metrics)
        let lines = Card.lines(block, in: metrics)
        switch block {
        case .brand(let string):
            text(string, x: x, y: y, width: width, size: size, weight: .bold, ink: palette.accent, tracking: 4 * s)
        case .kicker(let string):
            text(string, x: x, y: y, width: width, size: size, weight: .semibold, ink: palette.text)
        case .hero(let string):
            text(
                string, x: x, y: y, width: width + size, size: size, weight: .bold, ink: palette.text,
                tabular: true)
        case .body(let string):
            text(string, x: x, y: y, width: width, size: size, ink: palette.text, lines: lines)
        case .dim(let string):
            text(string, x: x, y: y, width: width, size: size, ink: palette.textDim, lines: lines)
        case .trend(let string, let tone):
            let ink: String
            switch tone {
            case .up: ink = palette.warn
            case .down: ink = palette.accent
            case .flat: ink = palette.textDim
            }
            text(string, x: x, y: y, width: width, size: size, weight: .semibold, ink: ink)
        case .daily(let chart):
            daily(chart, x: x, y: y, metrics: metrics)
        case .weekday(let bars):
            self.bars(bars, x: x, y: y, metrics: metrics)
        case .hours(let bars):
            self.bars(bars, x: x, y: y, metrics: metrics)
        case .section(let string):
            text(
                string.uppercased(), x: x, y: y, width: width, size: size, weight: .bold,
                ink: palette.textDim, tracking: 2 * s)
        case .meter(let meter):
            self.meter(meter, x: x, y: y, metrics: metrics)
        case .record(let record):
            self.record(record, x: x, y: y, metrics: metrics)
        case .insight(let string):
            text(
                Card.insightPrefix + string, x: x, y: y, width: width, size: size, ink: palette.text,
                lines: lines)
        case .rule:
            setColor(palette.rule)
            cairo_new_path(cr)
            cairo_rectangle(cr, x, y, width, 1)
            cairo_fill(cr)
        case .foot(let string):
            text(string, x: x, y: y, width: width, size: size, ink: palette.textDim, lines: lines)
        case .spacer:
            break
        case .stats(let stats):
            self.stats(stats, x: x, y: y, metrics: metrics)
        }
    }

    private func daily(_ chart: AnalyticsShare.DailyChart, x: Double, y: Double, metrics: Card.Metrics) {
        let s = metrics.scale
        let (barWidth, gap) = Card.barGeometry(count: chart.bars.count, in: metrics)
        let chartHeight = metrics.dailyHeight
        for (index, bar) in chart.bars.enumerated() {
            let left = x + Double(index) * (barWidth + gap)
            var height = bar.isEmpty ? chartHeight * 0.04 : chartHeight * bar.share
            height = max(bar.isEmpty ? 2 : 4 * s, height)
            let accented = bar.isPeak || bar.isToday
            BrainPainter.round(cr, left, y + chartHeight - height, barWidth, height, barWidth * 0.35)
            setColor(bar.isEmpty ? palette.rule : (accented ? palette.accent : palette.info), alpha: !bar.isEmpty && !accented ? 0.85 : 1)
            cairo_fill(cr)
        }
        let axisY = y + chartHeight + 6 * s
        let axisSize = Card.axisSize * s
        text(chart.leading, x: x, y: axisY, width: metrics.contentWidth / 2, size: axisSize, weight: .medium, ink: palette.textDim)
        text(
            chart.trailing, x: x + metrics.contentWidth / 2, y: axisY, width: metrics.contentWidth / 2,
            size: axisSize, weight: .medium, ink: palette.textDim, alignment: 2)
    }

    /// The week's seven columns and the day's twenty-four, drawn the one way: a mark per bar from
    /// the chart's own height, the peak in the accent, and the caption under it. A strip of a
    /// whole day gives its four hour marks room to be read, held inside the tile's own edges.
    private func bars(_ bars: [AnalyticsShare.DayBar], x: Double, y: Double, metrics: Card.Metrics) {
        let s = metrics.scale
        guard !bars.isEmpty else { return }
        let column = metrics.contentWidth / Double(bars.count)
        let barWidth = min(column * 0.45, 28 * s)
        let chartHeight = metrics.weekdayHeight
        let labelRoom = bars.count > 7 ? max(column, 38 * s) : column
        for (index, bar) in bars.enumerated() {
            let middle = x + column * (Double(index) + 0.5)
            let height = bar.isEmpty ? 3 : max(4 * s, chartHeight * bar.share)
            let peak = !bar.isEmpty && (bar.isPeak || bar.share >= 0.999)
            BrainPainter.round(cr, middle - barWidth / 2, y + chartHeight - height, barWidth, height, 3 * s)
            setColor(bar.isEmpty ? palette.rule : (peak ? palette.accent : palette.info), alpha: !bar.isEmpty && !peak ? 0.85 : 1)
            cairo_fill(cr)
            let labelX: Double
            let alignment: Int32
            if index == 0 {
                labelX = middle - column / 2
                alignment = 0
            } else if index == bars.count - 1 {
                labelX = middle + column / 2 - labelRoom
                alignment = 2
            } else {
                labelX = middle - labelRoom / 2
                alignment = 1
            }
            text(
                bar.label, x: labelX, y: y + chartHeight + 6 * s, width: labelRoom,
                size: Card.axisSize * s, weight: .medium, ink: palette.textDim,
                alignment: alignment)
        }
    }

    private func meter(_ meter: AnalyticsShare.MeterBar, x: Double, y: Double, metrics: Card.Metrics) {
        let s = metrics.scale
        let width = metrics.contentWidth
        let labelSize = Card.meterSize * s
        let moneyWidth = meter.money.map { estimatedWidth($0, size: labelSize) } ?? 0
        let labelRoom = max(width * 0.3, width - moneyWidth - 20 * s)
        text(meter.label, x: x, y: y, width: labelRoom, size: labelSize, weight: .semibold, ink: palette.text)
        if !meter.detail.isEmpty {
            let ink = min(estimatedWidth(meter.label, size: labelSize), labelRoom)
            let detailX = x + ink + 14 * s
            let detailRoom = x + width - moneyWidth - 16 * s - detailX
            if detailRoom > 60 * s {
                text(
                    meter.detail, x: detailX, y: y + 5 * s, width: detailRoom, size: Card.meterDetailSize * s,
                    ink: palette.textDim)
            }
        }
        if let money = meter.money, !money.isEmpty {
            text(
                money, x: x, y: y, width: width, size: labelSize, weight: .semibold, ink: palette.text,
                alignment: 2, tabular: true)
        }
        let trackY = y + Card.meterTrackOffset * s
        let trackHeight = Card.meterTrackHeight * s
        BrainPainter.round(cr, x, trackY, width, trackHeight, trackHeight / 2)
        setColor(palette.rule)
        cairo_fill(cr)
        let share = min(1, max(0, meter.share))
        if share > 0 {
            BrainPainter.round(cr, x, trackY, max(trackHeight, width * share), trackHeight, trackHeight / 2)
            setColor(meter.hot ? palette.accent : palette.info)
            cairo_fill(cr)
        }
    }

    private func record(_ record: AnalyticsShare.RecordLine, x: Double, y: Double, metrics: Card.Metrics) {
        let s = metrics.scale
        let width = metrics.contentWidth
        text(record.glyph, x: x, y: y, width: 36 * s, size: Card.recordSize * s, weight: .semibold, ink: palette.special)
        text(
            record.caption, x: x + 40 * s, y: y, width: width - 40 * s, size: Card.recordTitleSize * s,
            weight: .medium, ink: palette.textDim)
        text(
            record.value, x: x + 40 * s, y: y + 20 * s, width: width - 40 * s, size: Card.recordSize * s,
            weight: .semibold, ink: palette.text, tabular: true)
    }

    private func stats(_ stats: [AnalyticsShare.Stat], x: Double, y: Double, metrics: Card.Metrics) {
        let s = metrics.scale
        let columns = Card.statColumns
        let gap = 20 * s
        let cell = (metrics.contentWidth - gap * Double(columns - 1)) / Double(columns)
        let valueSize = Card.statValueSize * s
        let labelSize = Card.statLabelSize * s
        for (index, stat) in stats.enumerated() {
            let column = Double(index % columns)
            let row = Double(index / columns)
            let left = x + column * (cell + gap)
            let top = y + row * Card.statRowHeight(s)
            text(stat.value, x: left, y: top, width: cell, size: valueSize, weight: .bold, ink: palette.text, tabular: true)
            text(
                stat.label, x: left, y: top + valueSize * 1.15, width: cell, size: labelSize,
                ink: palette.textDim)
        }
    }
}
