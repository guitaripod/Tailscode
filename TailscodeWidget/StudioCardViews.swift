import AppIntents
import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif
import UIKit
import WidgetKit

/// The Studio's card read once for every presentation that draws it.
struct StudioCardModel {
    let card: StudioCard
    /// Nothing has been heard since it should have been here, which an app that is asleep cannot say for
    /// itself.
    let isOverdue: Bool
    let inks: CardInks
    let art: UIImage?

    init(_ state: StudioActivityAttributes.ContentState, isStale: Bool, inks: CardInks = .current) {
        card = state.card
        isOverdue = isStale && state.card.ending == nil
        self.inks = inks
        art = state.art.flatMap(StudioActivityArt.url).flatMap { UIImage(contentsOfFile: $0.path) }
    }

    /// Whether anything is still being made, as far as the card knows.
    var isAtWork: Bool { !isOverdue && card.ending == nil }

    var ink: Color {
        if let ending = card.ending { return ending.isFailure ? inks.failed : inks.finished }
        if isOverdue { return card.due == nil ? inks.thinking : inks.finished }
        return card.since == nil ? inks.thinking : inks.working
    }

    var headline: String {
        guard isOverdue else { return card.doing }
        return card.due == nil ? String(localized: "Waiting for updates…") : StudioCardWords.overdue
    }

    var symbol: String { card.isClip ? ForgeEntryPoint.symbol : ImageGenEntryPoint.symbol }
    var url: URL? { StudioCardLink.url(card) }
    var seed: UInt64 { UInt64(bitPattern: Int64(card.words.utf8.count)) &* 0x9E37_79B9_7F4A_7C15 }
    var phase: Double { (card.since ?? card.due ?? .distantPast).timeIntervalSinceReferenceDate / 7 }

    var accessibilitySummary: String {
        [card.isClip ? ForgeEntryPoint.title : ImageGenEntryPoint.title, headline, card.words, card.ending?.note]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

/// The card wherever the system shows the Lock Screen presentation: the Lock Screen and StandBy, and a
/// layout of its own on Apple Watch and in CarPlay.
struct StudioCardView: View {
    let model: StudioCardModel

    @Environment(\.activityFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .small: StudioSmallCard(model: model)
            default: StudioLockScreen(model: model)
            }
        }
        .widgetURL(model.url)
        .activityBackgroundTint(model.inks.deep)
        .activitySystemActionForegroundColor(model.inks.text)
    }
}

/// The picture as far as it is known, what is being made and how long it still takes, over a bar the system
/// moves by itself.
struct StudioLockScreen: View {
    let model: StudioCardModel

    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    StudioCardArt(model: model, side: 60)
                    VStack(alignment: .leading, spacing: 3) {
                        StudioCardLine(model: model)
                            .font(.caption.weight(.semibold))
                        Text(model.card.words)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(model.inks.text)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .spoken(model.accessibilitySummary)
                if model.isAtWork {
                    StudioCardClock(model: model, size: 22, canDim: true)
                } else if model.card.ending != nil {
                    StudioCardSeal(model: model, size: 22)
                }
            }
            StudioCardFoot(model: model)
        }
        .padding(LockScreenCard.margin)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if showsBackground {
                CardGround(
                    inks: model.inks, ink: model.ink, phase: model.phase, seed: model.seed,
                    live: model.isAtWork)
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// What the machine is doing with it, and which machine.
struct StudioCardLine: View {
    let model: StudioCardModel

    var body: some View {
        HStack(spacing: 4) {
            Text(model.headline)
                .foregroundStyle(model.ink)
                .contentTransition(.opacity)
                .layoutPriority(1)
            if let place = model.card.place, !model.isOverdue {
                Text(verbatim: "·").foregroundStyle(model.inks.dim)
                Text(place).foregroundStyle(model.inks.dim)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// The bar, how many come after this one, and the way to stop them all.
struct StudioCardFoot: View {
    let model: StudioCardModel

    var body: some View {
        if let ending = model.card.ending {
            Text(ending.note)
                .font(.caption.weight(.medium))
                .foregroundStyle(model.inks.dim)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
        } else {
            work
        }
    }

    private var work: some View {
        HStack(spacing: 12) {
            StudioCardBar(model: model)
            if model.card.more > 0 {
                Text(StudioCardWords.more(model.card.more))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(model.inks.dim)
                    .lineLimit(1)
                    .fixedSize()
            }
            if model.isAtWork { StudioCardStop(model: model) }
        }
        .frame(minHeight: 28)
    }
}

/// The machine's sketch so far, else what the picture starts from, else the Studio's own mark.
struct StudioCardArt: View {
    let model: StudioCardModel
    let side: CGFloat

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: side * 0.22, style: .continuous) }

    var body: some View {
        Group {
            if let art = model.art {
                Image(uiImage: art)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: model.symbol)
                    .font(.system(size: side * 0.42, weight: .semibold))
                    .foregroundStyle(model.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(model.ink.opacity(0.16))
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(shape.strokeBorder(model.ink.opacity(0.4), lineWidth: 0.75))
        .accessibilityHidden(true)
    }
}

/// How it ended, where the clock stood.
struct StudioCardSeal: View {
    let model: StudioCardModel
    let size: CGFloat

    var body: some View {
        Image(
            systemName: model.card.ending?.isFailure == true
                ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
        )
        .font(.system(size: size, weight: .semibold))
        .foregroundStyle(model.ink)
        .accessibilityHidden(true)
    }
}

/// How long it has been at it, counted by the system while the app is asleep. It never counts down: a guess
/// that proves short would stand at nought over something still being made. It stands in a column as wide as
/// what it comes to read, for the reason `RunningClock` gives.
struct StudioCardClock: View {
    let model: StudioCardModel
    /// The height of its type, in points.
    let size: CGFloat
    /// Whether it can be seen on a display that is always on. Where such a display is drawn once a minute
    /// the system writes "< 1 min" in place of the seconds, and that needs more room than they do.
    var canDim = false

    var body: some View {
        if let reading {
            reading
                .font(.system(size: size, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(model.inks.text)
                .lineLimit(1)
                .multilineTextAlignment(.trailing)
                .frame(width: max(ticking, canDim ? dimmed : 0), alignment: .trailing)
        }
    }

    private var reading: Text? {
        if !model.isAtWork { return nil }
        return model.card.since.map { Text(min($0, Date()), style: .timer) }
    }

    /// The room for minutes and seconds.
    private var ticking: CGFloat {
        let ran = model.card.span.map { $0.upperBound.timeIntervalSince($0.lowerBound) } ?? 0
        let since = model.card.since.map { Date().timeIntervalSince($0) } ?? 0
        return RunningClock.width(ran: max(ran, since), size: size)
    }

    /// The room for less than a minute in the reader's own words.
    private var dimmed: CGFloat {
        let minute = Duration.seconds(60).formatted(.units(allowed: [.minutes], width: .abbreviated))
        let type = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        return (NSAttributedString(string: "< \(minute)", attributes: [.font: type]).size().width + 2).rounded(.up)
    }
}

/// How far along it is: moved by the system where there are times to draw it from, else as far as the
/// machine last said. Its last piece stays empty, because a full bar reads as done and only an ending is.
struct StudioCardBar: View {
    let model: StudioCardModel

    var body: some View {
        HStack(spacing: 3) {
            bar
            Capsule()
                .fill(model.inks.text.opacity(0.16))
                .frame(width: 12, height: 4)
        }
        .accessibilityHidden(true)
    }

    private var bar: some View {
        Group {
            if model.isOverdue, model.card.due != nil {
                ProgressView(value: 1)
            } else if let span = model.card.span {
                ProgressView(timerInterval: span, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                ProgressView(value: model.card.reached ?? 0)
            }
        }
        .progressViewStyle(.linear)
        .tint(model.ink)
    }
}

struct StudioCardStop: View {
    let model: StudioCardModel

    var body: some View {
        Button(intent: StopStudioIntent()) {
            Label(
                model.card.more > 0 ? StudioCardWords.stopAll : StudioCardWords.stop,
                systemImage: "stop.fill"
            )
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(model.inks.text.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(model.inks.text)
        .fixedSize()
    }
}

/// The card on Apple Watch and in CarPlay.
struct StudioSmallCard: View {
    let model: StudioCardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                StudioCardArt(model: model, side: 24)
                Text(model.headline)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(model.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                if model.card.ending == nil {
                    StudioCardClock(model: model, size: 12, canDim: true)
                } else {
                    StudioCardSeal(model: model, size: 13)
                }
            }
            Text(model.card.words)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(model.inks.text)
                .lineLimit(1)
            if let ending = model.card.ending {
                Text(ending.note)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(model.inks.dim)
                    .lineLimit(1)
            } else {
                StudioCardBar(model: model)
            }
        }
        .padding(8)
        .environment(\.colorScheme, .dark)
        .spoken(model.accessibilitySummary)
    }
}

/// The expanded island's centre: the words, and what is being done with them.
struct StudioIslandTitle: View {
    let model: StudioCardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            StudioCardLine(model: model)
                .font(.caption2.weight(.semibold))
            Text(model.card.words)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .spoken(model.accessibilitySummary)
        .padding(.top, 4)
        .environment(\.colorScheme, .dark)
    }
}

/// The expanded island's trailing side: how long it has been, or how it ended.
struct StudioIslandEnd: View {
    let model: StudioCardModel

    var body: some View {
        if model.card.ending == nil {
            StudioCardClock(model: model, size: 19)
        } else {
            StudioCardSeal(model: model, size: 20)
        }
    }
}

/// The compact island's trailing side: how long it has been, and nothing where iOS 27 draws the island narrow.
struct StudioIslandTrailing: View {
    let model: StudioCardModel

    var body: some View {
        if #available(iOS 27.0, *) {
            NarrowAwareStudioTrailing(model: model)
        } else {
            StudioIslandClock(model: model)
        }
    }
}

@available(iOS 27.0, *)
private struct NarrowAwareStudioTrailing: View {
    let model: StudioCardModel

    @Environment(\.isDynamicIslandLimitedInWidth) private var limited

    var body: some View {
        if limited { EmptyView() } else { StudioIslandClock(model: model) }
    }
}

struct StudioIslandClock: View {
    let model: StudioCardModel

    var body: some View {
        if model.card.ending != nil {
            StudioCardSeal(model: model, size: 16)
        } else if model.isOverdue || model.card.since == nil {
            StudioIslandRing(model: model)
        } else {
            StudioCardClock(model: model, size: 12)
        }
    }
}

/// The smallest it gets: a ring that fills as the picture comes, round the Studio's mark.
struct StudioIslandRing: View {
    let model: StudioCardModel

    var body: some View {
        if model.card.ending != nil {
            StudioCardSeal(model: model, size: 18)
                .spoken(model.accessibilitySummary)
        } else {
            ring
        }
    }

    private var ring: some View {
        Group {
            if !model.isOverdue, let span = model.card.ringSpan {
                ProgressView(timerInterval: span, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    mark
                }
            } else {
                ProgressView(value: model.isOverdue && model.card.due != nil ? 1 : model.card.reached ?? 0) {
                    EmptyView()
                } currentValueLabel: {
                    mark
                }
            }
        }
        .progressViewStyle(.circular)
        .tint(model.ink)
        .frame(width: 22, height: 22)
        .spoken(model.accessibilitySummary)
    }

    private var mark: some View {
        Image(systemName: model.card.isClip ? "film.fill" : "photo.fill")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(model.ink)
    }
}
