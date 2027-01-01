import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif
import WidgetKit

extension Color {
    /// A colour from the six-digit hex a palette is written in, through the same channel reader the
    /// contrast arithmetic uses — so a widget and the app it belongs to draw the identical slot.
    init?(hex: String) {
        guard let channels = Contrast.channels(hex) else { return nil }
        self.init(
            .sRGB, red: Double(channels.red), green: Double(channels.green),
            blue: Double(channels.blue), opacity: 1)
    }

    /// A usage spectrum sample.
    init(spectrum rgb: PresenceRGB) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1)
    }
}

/// The agents' own colours where no theme is chosen — the same values every palette publishes
/// before correction, so "System" looks like Tailscode rather than like nothing.
private enum WidgetBrand {
    static func color(_ slug: String?, dark: Bool) -> Color? {
        switch slug {
        case "claude": return Color(hex: ModelTint.authoredHex(.fable, isDark: dark))
        case "opencode": return Color(hex: "#35c2b4")
        case "grok": return Color(hex: ModelTint.authoredHex(.grok, isDark: dark))
        case "deepseek": return Color(hex: ModelTint.authoredHex(.deepseek, isDark: dark))
        case "openrouter": return Color(hex: "#ff5d55")
        case "ollama-cloud": return Color(hex: dark ? "#f0f0f0" : "#1a1a1a")
        default: return nil
        }
    }
}

/// Where every pixel of colour in a widget comes from, resolved once per render.
///
/// Three things decide it and nothing else: which theme the app is wearing (read from the mirror in
/// the app group, because an extension cannot see the app's own defaults), which colour source the
/// person picked for this widget, and the rendering mode the system handed down. The last one wins
/// outright — a tinted or Lock Screen widget is drawn in one ink by the platform, and a palette that
/// insisted on itself there would simply vanish.
struct WidgetPalette {
    let palette: Palette?
    let dark: Bool
    let mode: WidgetRenderingMode
    let choice: WidgetAccentChoice

    static func resolve(choice: WidgetAccentChoice, dark: Bool, mode: WidgetRenderingMode)
        -> WidgetPalette
    {
        let stored = ThemeSelection.mirrored(suiteName: UsageWidgetStore.suiteName)
        let face = stored.appearance.pinnedDark ?? dark
        let palette: Palette? =
            (choice == .theme && stored.themeID != ThemeSelection.systemID)
            ? ThemeSelection.palette(themeID: stored.themeID, dark: face) : nil
        return WidgetPalette(palette: palette, dark: face, mode: mode, choice: choice)
    }

    var isFullColor: Bool { mode == .fullColor }
    /// A card needs a stronger fill under accenting, where a material would be flattened away.
    var cardFill: Double { mode == .accented ? 0.16 : 0.07 }
    var cardStroke: Double { mode == .accented ? 0.32 : 0.10 }
    var track: Color { Color.primary.opacity(mode == .fullColor ? 0.13 : 0.22) }

    /// The colour a row is drawn in: its meaning first, its brand second. A wall is the failure
    /// colour whatever else was chosen, because a person reading red is reading "stop", and a widget
    /// that spent that colour on a provider's branding would have nothing left to say it with.
    func color(_ tone: WidgetGlance.Tone, slug: String?) -> Color {
        guard isFullColor, choice != .monochrome else { return .primary }
        switch tone {
        case .danger: return slot(\.danger, fallback: .red)
        case .warn: return slot(\.warn, fallback: .orange)
        case .balance:
            return speaksInBrand ? (brand(slug) ?? slot(\.info, fallback: .blue))
                : slot(\.info, fallback: .blue)
        case .ok:
            return speaksInBrand ? (brand(slug) ?? slot(\.accent, fallback: .teal))
                : slot(\.accent, fallback: .teal)
        case .quiet: return .secondary
        }
    }

    /// Whether rows that are simply fine are drawn in their provider's own colour. Asked for by
    /// choosing it, and the default where no theme is on: "System" has no palette to speak in, and a
    /// widget that fell back to the platform's tint made every provider the same colour.
    private var speaksInBrand: Bool { choice == .provider || palette == nil }

    /// A provider's identity mark, which stays its own colour at every level of fullness — the dot
    /// beside a name is saying who, not how much. It keeps the brand even where the rows are drawn
    /// in one theme colour, because telling two providers apart is the only job it has.
    func identity(_ slug: String?) -> Color {
        guard isFullColor, choice != .monochrome else { return .primary }
        return brand(slug) ?? slot(\.accent, fallback: .teal)
    }

    /// The wash behind the whole widget: the leading provider's colour, barely there.
    func backdrop(_ slug: String?) -> Color {
        guard isFullColor else { return .clear }
        return brand(slug) ?? slot(\.accent, fallback: .teal)
    }

    var canvas: Color {
        guard let palette, isFullColor, let color = Color(hex: palette.canvas) else {
            return Color(.systemBackground)
        }
        return color
    }

    /// A provider's own colour, corrected by the theme where one is on so it stays readable on that
    /// theme's canvas, and the published brand where the platform's colours are in force.
    private func brand(_ slug: String?) -> Color? {
        guard let palette else { return WidgetBrand.color(slug, dark: dark) }
        switch slug {
        case "claude": return Color(hex: palette.brandClaude)
        case "opencode": return Color(hex: palette.brandOpencode)
        case "grok": return Color(hex: palette.brandGrok)
        case "deepseek": return Color(hex: palette.brandDeepseek)
        case "openrouter": return Color(hex: palette.brandOpenrouter)
        case "ollama-cloud": return Color(hex: palette.brandOllama)
        default: return nil
        }
    }

    private func slot(_ key: KeyPath<Palette, String>, fallback: Color) -> Color {
        guard let palette, let color = Color(hex: palette[keyPath: key]) else { return fallback }
        return color
    }
}

/// A `GeometryReader` that builds its content only for a size it can be placed in.
///
/// A widget's view is not drawn only where it is seen. The system also measures and archives it
/// under proposals no screen makes, a width or a height without bound among them, and a reader
/// handed such a size hands it on: a child laid out against an infinite width has an origin that
/// is not a number, and SwiftUI ends the process on it (`view origin is invalid`). The extension
/// then dies three times for every update and nothing on the phone shows it. A size without bound
/// has nothing to draw in anyway, so the reader stays empty for one.
struct FiniteGeometry<Content: View>: View {
    @ViewBuilder let content: (CGSize) -> Content

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width.isFinite, proxy.size.height.isFinite {
                content(proxy.size)
            }
        }
    }
}

/// The bar a window's fullness fills. A window with almost nothing spent still shows a sliver, so a
/// row never reads as a missing bar; a wall fills it outright.
///
/// With a pace it also carries the range's marks: a tick where an even burn would be by now, and —
/// only when it is news, because a widget is a glance — the hatched tail where the fill lands. The
/// tick reaches past the bar so it reads over the fill.
struct GaugeBar: View {
    let fraction: Double
    let color: Color
    var track: Color = Color.primary.opacity(0.13)
    var pace: PaceRow?
    var tail: Color?
    var tickInk: Color = .primary

    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    private static let tickOverhang: CGFloat = 3
    private static let tickWidth: CGFloat = 2

    private var filled: CGFloat { CGFloat(min(1, max(0.035, fraction))) }

    private var tailEnd: CGFloat? {
        guard let pace, pace.tailIsNews, let end = pace.tailEnd, CGFloat(end) > filled else {
            return nil
        }
        return CGFloat(min(1, end))
    }

    /// Full colour on the Home Screen paints the spectrum; a tinted or lock-screen rendering keeps
    /// the one colour the system recolours anyway.
    private var spectral: Bool { renderingMode == .fullColor }

    private var meterBoard: QuotaBoardPreferences {
        QuotaBoardStore.mirrored(suiteName: UsageWidgetStore.suiteName)
    }

    private var spectrum: UsageSpectrum {
        let board = meterBoard
        return UsageSpectrum(
            canvas: scheme == .dark ? "#1c1c1e" : "#ffffff", calm: board.calmColors,
            theme: board.meterTheme)
    }

    private var style: UsageBarStyle {
        UsageBarStyle(
            fill: fraction, tone: pace?.tone ?? .quiet, tailTone: pace?.tailTone ?? .quiet)
    }

    private var head: Color { Color(spectrum: spectrum.color(at: Double(filled))) }

    private func walk(from start: Double, to end: Double, opacity: Double = 1) -> LinearGradient {
        LinearGradient(
            stops: spectrum.stops(from: start, to: end).map {
                Gradient.Stop(
                    color: Color(spectrum: $0.rgb).opacity(opacity), location: $0.position)
            }, startPoint: .leading, endPoint: .trailing)
    }

    @ViewBuilder private var fillInk: some View {
        if spectral {
            Rectangle().fill(walk(from: 0, to: Double(filled)))
        } else {
            Rectangle().fill(color)
        }
    }

    @ViewBuilder private func tailInk(to end: Double) -> some View {
        if spectral {
            Rectangle().fill(walk(from: Double(filled), to: end, opacity: style.tailAlpha))
        } else {
            Rectangle().fill((tail ?? color).opacity(0.6))
        }
    }

    @ViewBuilder private var gloss: some View {
        if spectral {
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(style.gloss), location: 0),
                    .init(color: .white.opacity(0), location: 0.55),
                    .init(color: .black.opacity(scheme == .dark ? 0.12 : 0.06), location: 1),
                ], startPoint: .top, endPoint: .bottom)
        }
    }

    var body: some View {
        FiniteGeometry { size in
            let width = size.width
            ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                    Capsule().fill(track)
                    if spectral { Capsule().fill(head.opacity(style.trackTint)) }
                    if let end = tailEnd {
                        tailInk(to: Double(end))
                            .mask(HatchFill(color: .white))
                            .frame(width: width * (end - filled))
                            .offset(x: width * filled)
                    }
                    fillInk
                        .overlay(gloss)
                        .clipShape(Capsule())
                        .frame(width: width * filled)
                }
                .clipShape(Capsule())
                if let tick = pace?.tick {
                    Rectangle()
                        .fill(tickInk.opacity(pace?.tickApproximate == true ? 0.55 : 1))
                        .frame(
                            width: Self.tickWidth,
                            height: size.height + Self.tickOverhang * 2
                        )
                        .offset(x: min(max(width * CGFloat(tick), 1), width - 1) - Self.tickWidth / 2)
                }
            }
        }
    }
}

/// Diagonal stripes, drawn rather than tiled so they stay crisp at any size.
struct HatchFill: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard size.width.isFinite, size.height.isFinite else { return }
            var path = Path()
            let step = 5.5 * 2.0.squareRoot()
            var x = -size.height
            while x < size.width + size.height {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += step
            }
            context.stroke(path, with: .color(color), lineWidth: 2.5)
        }
        .accessibilityHidden(true)
    }
}

/// The tightest window as one number big enough to read across a room: the ring, what it meters, and
/// the clock that ends it. A balance has no ceiling, so it has no ring — a filled circle beside
/// money would be claiming a fullness nobody measured.
struct HeroValue: View {
    let row: WidgetGlance.Row
    let palette: WidgetPalette
    let size: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        if row.fraction == nil {
            HStack(spacing: 5) {
                Image(systemName: "creditcard.fill")
                    .font(.system(size: size * 0.2))
                Text(row.value)
                    .font(.system(size: size * 0.28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            }
            .foregroundStyle(palette.color(row.tone, slug: row.slug))
            .frame(minHeight: size, alignment: .leading)
            .accessibilityHidden(true)
        } else {
            HeroRing(row: row, palette: palette, size: size, lineWidth: lineWidth)
        }
    }
}

struct HeroRing: View {
    let row: WidgetGlance.Row
    let palette: WidgetPalette
    let size: CGFloat
    let lineWidth: CGFloat

    private var color: Color { palette.color(row.tone, slug: row.slug) }
    private var trimmed: CGFloat { CGFloat(min(1, max(0.02, row.fraction ?? 1))) }
    private var isWall: Bool { (row.fraction ?? 0) >= QuotaSurface.exhaustedFloor }

    var body: some View {
        ZStack {
            Circle().stroke(palette.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: trimmed)
                .stroke(stroke, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if isWall {
                Image(systemName: "exclamationmark")
                    .font(.system(size: size * 0.38, weight: .heavy))
                    .foregroundStyle(color)
            } else {
                Text(row.value)
                    .font(.system(size: size * (row.kind == .balance ? 0.20 : 0.27), weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .padding(.horizontal, lineWidth)
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var stroke: AnyShapeStyle {
        guard palette.isFullColor else { return AnyShapeStyle(color) }
        return AnyShapeStyle(
            AngularGradient(
                gradient: Gradient(colors: [color.opacity(0.7), color]),
                center: .center, startAngle: .degrees(-90), endAngle: .degrees(270)))
    }
}

/// One window as a line: what it is, how full, and the number. The bar carries the fullness and the
/// number carries the fact, so neither has to be read to get the other.
struct QuotaRowView: View {
    let row: WidgetGlance.Row
    let palette: WidgetPalette
    var showsProvider = false
    var showsCaption = false
    var barHeight: CGFloat = 6
    var spacing: CGFloat = 3

    private var color: Color { palette.color(row.tone, slug: row.slug) }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            HStack(spacing: 5) {
                Circle().fill(palette.identity(row.slug)).frame(width: 5, height: 5)
                Text(label)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                if row.isCritical { SeverityGlyph(size: 8) }
                Text(row.value)
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(color)
            }
            if let fraction = row.fraction {
                GaugeBar(
                    fraction: fraction, color: color, track: palette.track, pace: row.pace,
                    tail: palette.color(.warn, slug: row.slug))
                    .frame(height: barHeight)
            }
            if showsCaption, !row.caption.isEmpty {
                Text(row.caption)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.spoken)
    }

    private var label: String {
        guard showsProvider else { return row.shortLabel }
        return "\(row.providerShort) · \(row.shortLabel)"
    }
}

/// The same row where the columns can be shared across a table: label, bar and number line up down
/// the widget instead of each row measuring its own.
struct QuotaRowGrid: View {
    let rows: [WidgetGlance.Row]
    let palette: WidgetPalette
    var showsProvider = false
    var showsCaptions = false
    var abbreviated = true
    var barHeight: CGFloat = 6

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
            ForEach(rows) { row in
                let color = palette.color(row.tone, slug: row.slug)
                GridRow {
                    label(row)
                        .gridColumnAlignment(.leading)
                    Group {
                        if let fraction = row.fraction {
                            GaugeBar(
                                fraction: fraction, color: color, track: palette.track,
                                pace: row.pace, tail: palette.color(.warn, slug: row.slug))
                                .frame(height: barHeight)
                        } else if !abbreviated {
                            /// A balance has no bar, so the column its bar would have taken says
                            /// what the money is made of — but only where the column is wide
                            /// enough to finish the sentence.
                            Text(row.caption)
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Color.clear.frame(height: barHeight)
                        }
                    }
                    HStack(spacing: 2) {
                        if row.isCritical { SeverityGlyph(size: 8) }
                        Text(row.value)
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(color)
                    }
                    .gridColumnAlignment(.trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.spoken)
                if showsCaptions, !row.caption.isEmpty, row.fraction != nil {
                    GridRow {
                        Text(row.caption)
                            .font(.system(size: 9, design: .rounded))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .gridCellColumns(3)
                    }
                    .accessibilityHidden(true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The window's own name, and — where several providers share the widget — who it belongs to
    /// as a colour first and a word second. The label takes the width it needs and the bar the
    /// width that is left, so a name is never cut to make room for a bar. A label on its own is
    /// left at ordinary priority: raising it would let the label column claim the room a wide
    /// tile's bar column is meant to fill.
    @ViewBuilder
    private func label(_ row: WidgetGlance.Row) -> some View {
        let window = abbreviated ? row.shortLabel : row.label
        if showsProvider {
            HStack(spacing: 4) {
                Circle().fill(palette.identity(row.slug)).frame(width: 5, height: 5)
                Text(window)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                Text(row.providerShort)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
        } else {
            Text(window)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
        }
    }
}

/// The clock on the window that decides the next send. Under an hour it ticks by itself, because a
/// countdown that is about to matter is worth the system drawing it; past that it is a fact in words
/// and re-rendering it every minute would spend a refresh on nothing.
struct ResetClock: View {
    let row: WidgetGlance.Row
    let asOf: Date
    var font: Font = .caption2

    var body: some View {
        if let resetsAt = row.resetsAt, resetsAt > asOf {
            HStack(spacing: 3) {
                Image(systemName: "arrow.clockwise")
                if resetsAt.timeIntervalSince(asOf) < 3_600 {
                    Text(
                        timerInterval: asOf...resetsAt, pauseTime: nil, countsDown: true,
                        showsHours: false
                    )
                    .monospacedDigit()
                } else {
                    Text(QuotaSurface.countdown(to: resetsAt, now: asOf)).monospacedDigit()
                }
            }
            .font(font)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .accessibilityLabel(Text(Localized.text("resets in %@", QuotaSurface.countdown(to: resetsAt, now: asOf))))
        }
    }
}

/// What the small widget says under the window's name: the clock the window will run out at while
/// it will run out before it resets, and the reset clock otherwise.
struct WallOrReset: View {
    let row: WidgetGlance.Row
    let asOf: Date
    let palette: WidgetPalette
    var font: Font = .caption2

    var body: some View {
        if let chip = row.wallChip {
            HStack(spacing: 3) {
                Image(systemName: "clock")
                Text(chip).monospacedDigit()
            }
            .font(font.weight(.semibold))
            .foregroundStyle(palette.color(.warn, slug: row.slug))
            .lineLimit(1)
            .accessibilityLabel(Text(chip))
        } else {
            ResetClock(row: row, asOf: asOf, font: font)
        }
    }
}

/// Where the numbers came from, in the one word every client uses for it. Stale says so first,
/// because a percentage nobody could refresh presented as current is the one lie a widget can tell.
struct FreshnessPill: View {
    let freshness: WidgetGlance.Freshness
    let palette: WidgetPalette
    let slug: String?

    private var tint: Color { freshness.isStale ? .secondary : palette.identity(slug) }

    var body: some View {
        HStack(spacing: 3) {
            Text(freshness.badge)
                .font(.system(size: 8.5, weight: .heavy))
                .lineLimit(1)
            if !freshness.isStale {
                Circle().fill(palette.isFullColor ? Color.green : Color.primary)
                    .frame(width: 5, height: 5)
            }
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 5)
        .padding(.vertical, 1.5)
        .background(Capsule().fill(tint.opacity(0.14)))
        .accessibilityLabel(freshness.note.isEmpty ? freshness.badge : freshness.note)
    }
}

struct SeverityGlyph: View {
    var size: CGFloat = 9

    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: size))
            .foregroundStyle(.red)
            .accessibilityHidden(true)
    }
}

struct EmptyUsageView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(WidgetGlance.emptyTitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(WidgetGlance.emptyDetail)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The wash the whole widget sits on: the leading provider's colour at the corner it reads from.
struct ContainerBackdrop: View {
    let glance: WidgetGlance
    let palette: WidgetPalette

    var body: some View {
        ZStack {
            palette.canvas
            if let provider = glance.providers.first {
                let accent = palette.backdrop(provider.slug)
                LinearGradient(
                    colors: [accent.opacity(0.22), accent.opacity(0.04)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}
