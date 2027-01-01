import AppIntents
import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif
import UIKit
import WidgetKit

/// The downloads' card read once for every presentation that draws it.
struct DownloadCardModel {
    let card: DownloadCard
    /// Nothing has been heard since the last of it should have been here.
    let isUnsure: Bool
    let inks: CardInks

    init(_ card: DownloadCard, isStale: Bool, inks: CardInks = .current) {
        self.card = card
        isUnsure = isStale && card.isActive
        self.inks = inks
    }

    var lead: DownloadCard.Item? { card.lead }
    var isSingle: Bool { card.items.count == 1 && card.more == 0 }

    func ink(_ item: DownloadCard.Item) -> Color {
        switch item.phase {
        case .running, .finishing: return isUnsure ? inks.thinking : inks.working
        case .waiting, .paused: return inks.thinking
        case .done: return inks.finished
        case .failed: return inks.failed
        }
    }

    func line(_ item: DownloadCard.Item) -> String {
        isUnsure && item.phase == .running ? String(localized: "Waiting for updates…") : DownloadCard.line(item)
    }

    /// The bar's own clock, for one that moves by itself.
    func span(_ item: DownloadCard.Item) -> ClosedRange<Date>? { isUnsure ? nil : item.span }

    func symbol(_ item: DownloadCard.Item) -> String { DownloadWords.symbol(item.media) }

    func spoken(_ item: DownloadCard.Item) -> String {
        [item.name, DownloadWords.percent(item.fraction), line(item)].joined(separator: ", ")
    }

    var seed: UInt64 { UInt64(card.items.reduce(0) { $0 + $1.name.utf8.count }) &* 0x9E37_79B9_7F4A_7C15 }
    var phase: Double { (lead?.at ?? .distantPast).timeIntervalSinceReferenceDate / 7 }
}

/// The card wherever the system shows the Lock Screen presentation: the Lock Screen and StandBy, and a
/// layout of its own on Apple Watch and in CarPlay.
struct DownloadCardView: View {
    let model: DownloadCardModel

    @Environment(\.activityFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .small: DownloadSmallCard(model: model)
            default: DownloadLockScreen(model: model)
            }
        }
        .widgetURL(DownloadCardLink.url())
        .activityBackgroundTint(model.inks.deep)
        .activitySystemActionForegroundColor(model.inks.text)
    }
}

/// One download with room for everything about it, or up to three of them a line each.
struct DownloadLockScreen: View {
    let model: DownloadCardModel

    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    var body: some View {
        Group {
            if model.isSingle, let item = model.lead { single(item) } else { several }
        }
        .padding(LockScreenCard.margin)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if showsBackground {
                CardGround(
                    inks: model.inks, ink: model.lead.map(model.ink) ?? model.inks.working, phase: model.phase,
                    seed: model.seed, live: model.card.isActive && !model.isUnsure)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func single(_ item: DownloadCard.Item) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                DownloadBadge(model: model, item: item, side: 46)
                DownloadTitle(model: model, item: item)
                DownloadEnd(model: model, item: item, size: 22, canDim: true)
            }
            if !item.phase.isOver {
                HStack(spacing: 12) {
                    DownloadBar(model: model, item: item, height: 6)
                    DownloadControl(model: model, item: item)
                }
            }
        }
    }

    private var several: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(model.lead.map(model.ink) ?? model.inks.working)
                Text(DownloadCard.count(model.card.items.count + model.card.more))
                    .foregroundStyle(model.inks.text)
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.semibold))
            ForEach(model.card.items) { DownloadRow(model: model, item: $0) }
        }
    }
}

/// A download on a line of its own, over its bar.
struct DownloadRow: View {
    let model: DownloadCardModel
    let item: DownloadCard.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(item.name)
                    .foregroundStyle(model.inks.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if model.span(item) != nil {
                    DownloadClock(model: model, item: item, size: 12)
                } else {
                    Text(Self.word(item))
                        .foregroundStyle(model.ink(item))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .font(.caption.weight(.medium))
            DownloadBar(model: model, item: item, height: 4)
        }
        .spoken(model.spoken(item))
    }

    private static func word(_ item: DownloadCard.Item) -> String {
        switch item.phase {
        case .running: return DownloadWords.percent(item.fraction)
        case .paused: return String(localized: "Paused") + " · " + DownloadWords.percent(item.fraction)
        case .waiting: return String(localized: "Waiting") + " · " + DownloadWords.percent(item.fraction)
        case .finishing: return DownloadWords.finishing(item.landing)
        case .done: return DownloadWords.landed(item.landing)
        case .failed: return String(localized: "Download stopped")
        }
    }
}

/// The kind of file it is, or how it ended.
struct DownloadBadge: View {
    let model: DownloadCardModel
    let item: DownloadCard.Item?
    let side: CGFloat

    var body: some View {
        if let item {
            let shape = RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
            Image(systemName: model.symbol(item))
                .font(.system(size: side * 0.42, weight: .semibold))
                .foregroundStyle(model.ink(item))
                .frame(width: side, height: side)
                .background(model.ink(item).opacity(0.16), in: shape)
                .overlay(shape.strokeBorder(model.ink(item).opacity(0.4), lineWidth: 0.75))
                .accessibilityHidden(true)
        }
    }
}

struct DownloadTitle: View {
    let model: DownloadCardModel
    let item: DownloadCard.Item?

    var body: some View {
        if let item {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(model.inks.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(model.line(item))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(item.phase == .running ? model.inks.dim : model.ink(item))
                    .lineLimit(item.phase == .failed ? 2 : 1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .spoken(model.spoken(item))
            .environment(\.colorScheme, .dark)
        }
    }
}

/// How long it still takes, how far it got, or how it ended.
struct DownloadEnd: View {
    let model: DownloadCardModel
    let item: DownloadCard.Item?
    let size: CGFloat
    var canDim = false

    var body: some View {
        if let item {
            switch item.phase {
            case .done, .failed:
                Image(systemName: item.phase == .done ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(model.ink(item))
                    .accessibilityHidden(true)
            case .running where model.span(item) != nil:
                DownloadClock(model: model, item: item, size: size, canDim: canDim)
            case .finishing: EmptyView()
            default:
                Text(DownloadWords.percent(item.fraction))
                    .font(.system(size: size, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(model.inks.text)
                    .fixedSize()
                    .accessibilityHidden(true)
            }
        }
    }
}

/// The time left, counted down by the system while the app is asleep and put right by the server. It
/// stands in a column as wide as what it comes to read, for the reason `RunningClock` gives.
struct DownloadClock: View {
    let model: DownloadCardModel
    let item: DownloadCard.Item
    let size: CGFloat
    /// Whether it can be seen on a display that is always on, where the system writes "< 1 min" in place
    /// of the seconds.
    var canDim = false

    var body: some View {
        if let end = model.span(item)?.upperBound {
            Text(timerInterval: min(item.at, end)...end, countsDown: true)
                .font(.system(size: size, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(model.inks.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.trailing)
                .frame(width: max(RunningClock.width(ran: end.timeIntervalSince(item.at), size: size), canDim ? dimmed : 0), alignment: .trailing)
                .accessibilityHidden(true)
        }
    }

    private var dimmed: CGFloat {
        let minute = Duration.seconds(60).formatted(.units(allowed: [.minutes], width: .abbreviated))
        let type = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        return (NSAttributedString(string: "< \(minute)", attributes: [.font: type]).size().width + 2).rounded(.up)
    }
}

struct DownloadBar: View {
    let model: DownloadCardModel
    let item: DownloadCard.Item
    let height: CGFloat

    var body: some View {
        Group {
            if let span = model.span(item) {
                ProgressView(timerInterval: span, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                ProgressView(value: item.fraction)
            }
        }
        .progressViewStyle(.linear)
        .tint(model.ink(item))
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Pauses it where it stands, or opens the app to go on.
struct DownloadControl: View {
    let model: DownloadCardModel
    let item: DownloadCard.Item

    var body: some View {
        switch item.phase {
        case .running, .waiting:
            Button(intent: PauseDownloadIntent(download: item.id)) { label("Pause", "pause.fill") }
                .buttonStyle(.plain)
        case .paused:
            if let url = DownloadCardLink.url(resuming: item.id) {
                Link(destination: url) { label("Resume", "play.fill") }
            }
        case .finishing, .done, .failed: EmptyView()
        }
    }

    private func label(_ title: LocalizedStringKey, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(model.inks.text.opacity(0.14)))
            .foregroundStyle(model.inks.text)
            .fixedSize()
    }
}

struct DownloadIslandFoot: View {
    let model: DownloadCardModel

    var body: some View {
        if let item = model.lead {
            VStack(alignment: .leading, spacing: 8) {
                DownloadTitle(model: model, item: item)
                if !item.phase.isOver {
                    HStack(spacing: 12) {
                        DownloadBar(model: model, item: item, height: 6)
                        DownloadControl(model: model, item: item)
                    }
                }
                if !model.isSingle {
                    Text(DownloadCard.count(model.card.items.count + model.card.more))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(model.inks.dim)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.colorScheme, .dark)
        }
    }
}

/// The compact island's trailing side: the time left, and nothing where iOS 27 draws the island narrow.
struct DownloadIslandTrailing: View {
    let model: DownloadCardModel

    var body: some View {
        if #available(iOS 27.0, *) {
            NarrowAwareDownloadTrailing(model: model)
        } else {
            DownloadEnd(model: model, item: model.lead, size: 13)
        }
    }
}

@available(iOS 27.0, *)
private struct NarrowAwareDownloadTrailing: View {
    let model: DownloadCardModel

    @Environment(\.isDynamicIslandLimitedInWidth) private var limited

    var body: some View {
        if limited { EmptyView() } else { DownloadEnd(model: model, item: model.lead, size: 13) }
    }
}

/// The smallest it gets: a ring that fills as the file comes, round an arrow.
struct DownloadRing: View {
    let model: DownloadCardModel
    let side: CGFloat

    var body: some View {
        if let item = model.lead {
            Group {
                if let span = model.span(item) {
                    ProgressView(timerInterval: span, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        mark(item)
                    }
                } else {
                    ProgressView(value: item.fraction) {
                        EmptyView()
                    } currentValueLabel: {
                        mark(item)
                    }
                }
            }
            .progressViewStyle(.circular)
            .tint(model.ink(item))
            .frame(width: side, height: side)
            .spoken(model.spoken(item))
        }
    }

    private func mark(_ item: DownloadCard.Item) -> some View {
        Image(systemName: Self.symbol(item.phase))
            .font(.system(size: side * 0.4, weight: .bold))
            .foregroundStyle(model.ink(item))
    }

    private static func symbol(_ phase: DownloadCard.Phase) -> String {
        switch phase {
        case .running, .waiting, .finishing: return "arrow.down"
        case .paused: return "pause.fill"
        case .done: return "checkmark"
        case .failed: return "exclamationmark"
        }
    }
}

/// The card on Apple Watch and in CarPlay.
struct DownloadSmallCard: View {
    let model: DownloadCardModel

    var body: some View {
        if let item = model.lead {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    DownloadBadge(model: model, item: item, side: 24)
                    Text(item.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(model.inks.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 2)
                    DownloadEnd(model: model, item: item, size: 12, canDim: true)
                }
                Text(model.line(item))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(model.inks.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !item.phase.isOver { DownloadBar(model: model, item: item, height: 4) }
            }
            .padding(8)
            .environment(\.colorScheme, .dark)
            .spoken(model.spoken(item))
        }
    }
}
