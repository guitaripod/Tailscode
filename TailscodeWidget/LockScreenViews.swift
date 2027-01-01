import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif
import WidgetKit

/// What every Lock Screen accessory leads with: the window that decides the next send, and the next
/// window its own provider meters, which a ring draws inside the first so two limits read at once.
struct LockReading {
    let hero: WidgetGlance.Row
    let sibling: WidgetGlance.Row?

    init?(_ glance: WidgetGlance) {
        guard let hero = glance.hero else { return nil }
        self.hero = hero
        sibling = glance.providers
            .first { $0.name == hero.providerName }?
            .rows
            .first { $0.id != hero.id && $0.kind == .window && $0.fraction != nil }
    }

    var isWalled: Bool { (hero.fraction ?? 0) >= QuotaSurface.exhaustedFloor }

    /// The percentage alone, which is what a ring's middle has room for.
    var number: String {
        guard hero.kind == .window, let fraction = hero.fraction else { return hero.value }
        return "\(Int((min(1, max(0, fraction)) * 100).rounded()))"
    }

    func countdown(asOf date: Date) -> String? {
        guard let resetsAt = hero.resetsAt, resetsAt > date else { return nil }
        return QuotaSurface.countdown(to: resetsAt, now: date)
    }
}

/// A window drawn as a ring in the Lock Screen's one ink: the track faint, the fill solid, the tick
/// where an even burn would be by now, and a second, thinner ring for the provider's next window.
struct LockRing: View {
    let fraction: Double
    var inner: Double?
    var tick: Double?
    var tickApproximate = false
    var lineWidth: CGFloat = 5.5

    private var innerWidth: CGFloat { max(2.5, lineWidth * 0.55) }
    private var innerInset: CGFloat { lineWidth + innerWidth / 2 + 2.5 }

    var body: some View {
        ZStack {
            arc(fraction, width: lineWidth, inset: 0)
            if let inner {
                arc(inner, width: innerWidth, inset: innerInset)
            }
            if let tick {
                FiniteGeometry { size in
                    tickMark(at: tick, in: size)
                }
            }
        }
        .padding(lineWidth / 2)
    }

    private func arc(_ value: Double, width: CGFloat, inset: CGFloat) -> some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.22), lineWidth: width)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0.02, value))))
                .stroke(Color.primary, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
        .padding(inset)
    }

    /// A short radial stroke across the outer ring, reaching past both edges so it still reads where
    /// it crosses the fill.
    private func tickMark(at tick: Double, in size: CGSize) -> some View {
        let radius = min(size.width, size.height) / 2
        return Capsule()
            .fill(Color.primary.opacity(tickApproximate ? 0.55 : 1))
            .frame(width: 2, height: lineWidth + 5)
            .offset(y: -radius)
            .rotationEffect(.degrees(360 * min(1, max(0, tick))))
            .frame(width: size.width, height: size.height)
    }
}

/// The small square: the hero window's ring with the provider's next window inside it, its number
/// in the middle, and the window's name under it. At a wall the middle stops being a number and
/// becomes the wait.
struct AccessoryCircularView: View {
    let entry: UsageEntry

    var body: some View {
        if let reading = LockReading(entry.glance) {
            ZStack {
                AccessoryWidgetBackground()
                LockRing(
                    fraction: reading.hero.fraction ?? 1,
                    inner: reading.sibling?.fraction,
                    tick: reading.hero.pace?.tick,
                    tickApproximate: reading.hero.pace?.tickApproximate ?? false,
                    lineWidth: 5)
                .opacity(reading.hero.kind == .balance ? 0.5 : 1)
                .padding(2)
                middle(reading)
                    .padding(.horizontal, reading.sibling == nil ? 11 : 18)
            }
            .widgetURL(usageURL())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(reading.hero.spoken)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "gauge.with.dots.needle.33percent")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel(WidgetGlance.emptyTitle)
        }
    }

    @ViewBuilder
    private func middle(_ reading: LockReading) -> some View {
        if reading.isWalled {
            VStack(spacing: 0) {
                Image(systemName: "hourglass").font(.system(size: 11, weight: .bold))
                Text(reading.countdown(asOf: entry.date) ?? reading.hero.value)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        } else {
            VStack(spacing: -1) {
                Text(reading.number)
                    .font(.system(size: reading.hero.kind == .balance ? 14 : 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                Text(reading.hero.kind == .balance ? reading.hero.providerShort : reading.hero.shortLabel)
                    .font(.system(size: 8, weight: .semibold))
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The wide accessory: the hero's ring on the left, and beside it whose window it is, how full, the
/// provider's next window beside the number, and when the hero opens again. The
/// compact detail trades that for one row per window, for an account that wants every provider.
struct AccessoryRectangularView: View {
    let entry: UsageEntry

    var body: some View {
        let glance = entry.glance
        if glance.isEmpty {
            Label(WidgetGlance.emptyTitle, systemImage: "gauge.with.dots.needle.33percent")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } else if entry.detail == .compact {
            AccessoryRowsView(entry: entry).widgetURL(usageURL())
        } else if let reading = LockReading(glance) {
            hero(reading)
                .widgetURL(usageURL())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    ([reading.hero.spoken] + [reading.sibling?.spoken].compactMap { $0 })
                        .joined(separator: ". "))
        }
    }

    private func hero(_ reading: LockReading) -> some View {
        HStack(spacing: 8) {
            ZStack {
                LockRing(
                    fraction: reading.hero.fraction ?? 1,
                    inner: reading.sibling?.fraction,
                    tick: reading.hero.pace?.tick,
                    tickApproximate: reading.hero.pace?.tickApproximate ?? false,
                    lineWidth: 5)
                .opacity(reading.hero.kind == .balance ? 0.5 : 1)
                Group {
                    if reading.isWalled {
                        Image(systemName: "hourglass")
                    } else {
                        Text(reading.hero.providerShort.prefix(1))
                    }
                }
                .font(.system(size: 15, weight: .bold, design: .rounded))
            }
            .frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 0) {
                Text(title(reading))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(reading.isWalled ? String(localized: "Used up") : reading.hero.value)
                        .font(.system(size: reading.isWalled ? 20 : 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if reading.hero.isCritical, !reading.isWalled {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .bold))
                    }
                    if let sibling = reading.sibling {
                        ViewThatFits(in: .horizontal) {
                            Text(verbatim: "\(sibling.shortLabel) \(sibling.value)")
                            Label(sibling.value, systemImage: "circle.circle").labelStyle(TightLabelStyle())
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                }
                footer(reading)
            }
            Spacer(minLength: 0)
        }
    }

    private func title(_ reading: LockReading) -> String {
        if reading.hero.kind == .balance { return reading.hero.providerShort }
        return "\(reading.hero.providerShort) · \(reading.hero.shortLabel)"
    }

    /// The line under the number: the wall when it lands before the reset, otherwise the reset.
    private func footer(_ reading: LockReading) -> some View {
        footerLine(reading)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private func footerLine(_ reading: LockReading) -> some View {
        Group {
            if let wall = reading.hero.wallChip {
                Label(wall, systemImage: "exclamationmark.triangle.fill").lineLimit(1)
            } else if let countdown = reading.countdown(asOf: entry.date) {
                Label(countdown, systemImage: "arrow.clockwise").lineLimit(1).monospacedDigit()
            } else if !reading.hero.caption.isEmpty {
                Text(reading.hero.caption).lineLimit(1)
            }
        }
        .labelStyle(TightLabelStyle())
    }
}

private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// One row per window, tightest first: the rectangular accessory for an account that would rather
/// see every provider than one in depth.
struct AccessoryRowsView: View {
    let entry: UsageEntry

    var body: some View {
        ViewThatFits(in: .vertical) {
            rows(entry.glance.rows(for: .rectangular))
            rows(Array(entry.glance.rows.prefix(2)))
            rows(Array(entry.glance.rows.prefix(1)))
        }
    }

    private func rows(_ rows: [WidgetGlance.Row]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(rows) { row in
                HStack(spacing: 5) {
                    Text(label(row))
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if row.isCritical {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 8))
                    }
                    Spacer(minLength: 2)
                    if let fraction = row.fraction {
                        GaugeBar(
                            fraction: fraction, color: .primary,
                            track: Color.primary.opacity(0.25), pace: row.pace, tail: .primary
                        )
                        .frame(width: 44, height: 5)
                    }
                    Text(row.value)
                        .font(.system(size: 12, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .frame(minWidth: 30, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.spoken)
            }
        }
    }

    private func label(_ row: WidgetGlance.Row) -> String {
        entry.glance.providers.count > 1 ? row.providerShort : row.shortLabel
    }
}

/// The single line above the clock: a needle that moves with the hero window, then who, how full and
/// how long until it opens again.
struct AccessoryInlineView: View {
    let entry: UsageEntry

    var body: some View {
        let glance = entry.glance
        ViewThatFits(in: .horizontal) {
            Label(glance.inlineText, systemImage: symbol(glance))
            if let hero = glance.hero {
                Label(shorter(hero), systemImage: symbol(glance))
                Label("\(hero.providerShort) \(hero.value)", systemImage: symbol(glance))
            }
        }
        .widgetURL(usageURL())
    }

    /// The line without the wall's clock time: who, how full, and the wait to the reset.
    private func shorter(_ hero: WidgetGlance.Row) -> String {
        guard let resetsAt = hero.resetsAt, resetsAt > entry.date else {
            return "\(hero.providerShort) \(hero.value)"
        }
        return "\(hero.providerShort) \(hero.value) · \(QuotaSurface.countdown(to: resetsAt, now: entry.date))"
    }

    private func symbol(_ glance: WidgetGlance) -> String {
        guard let hero = glance.hero else { return "gauge.with.dots.needle.0percent" }
        if glance.heroIsWalled { return "hourglass" }
        if hero.tone == .danger { return "exclamationmark.triangle.fill" }
        guard let fraction = hero.fraction, hero.kind == .window else { return "creditcard" }
        switch fraction {
        case ..<0.2: return "gauge.with.dots.needle.0percent"
        case ..<0.42: return "gauge.with.dots.needle.33percent"
        case ..<0.58: return "gauge.with.dots.needle.50percent"
        case ..<0.85: return "gauge.with.dots.needle.67percent"
        default: return "gauge.with.dots.needle.100percent"
        }
    }
}
