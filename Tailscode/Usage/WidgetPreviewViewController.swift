#if DEBUG
    import SwiftUI
    import TailscodeCore
    import UIKit
    import WidgetKit

    /// Renders the widget families at their real point sizes so layouts can be screenshot and
    /// verified on a simulator (widgets themselves can't be added headlessly).
    /// `--widget-preview` shows the full multi-provider entry at every Home Screen size;
    /// `--widget-preview-alt` shows what that entry can't exercise — one provider, a wall, a prepaid
    /// balance, nothing stored — plus the Lock Screen accessories.
    final class WidgetPreviewViewController: UIViewController {
        /// One screen holds about two Home Screen families at their real size, so the previews are
        /// split into three passes rather than one scroll nobody can screenshot past.
        enum Mode: String {
            case home
            case states
            case lock
            case store

            static func from(arguments: [String]) -> Mode {
                if arguments.contains("--widget-preview-alt") { return .states }
                if arguments.contains("--widget-preview-lock") { return .lock }
                if arguments.contains("--widget-preview-store") { return .store }
                return .home
            }

            var title: String {
                switch self {
                case .home: return "Widget Preview · Home"
                case .states: return "Widget Preview · States"
                case .lock: return "Widget Preview · Lock"
                case .store: return "Widget Preview · Store"
                }
            }
        }

        private let mode: Mode

        /// The flat colour the store layout sits on, so a marketing script can cut each tile out of the
        /// capture by what is not this colour.
        static let keyColor = UIColor(red: 1, green: 0, blue: 1, alpha: 1)

        init(mode: Mode) {
            self.mode = mode
            super.init(nibName: nil, bundle: nil)
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            title = mode.title
            view.backgroundColor = mode == .store ? Self.keyColor : Theme.Color.assistantBubble
            let host = UIHostingController(rootView: WidgetPreviewGrid(mode: mode))
            host.view.backgroundColor = .clear
            addChild(host)
            host.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.topAnchor.constraint(equalTo: view.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
            host.didMove(toParent: self)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    }

    private struct WidgetPreviewGrid: View {
        let mode: WidgetPreviewViewController.Mode
        @Environment(\.colorScheme) private var colorScheme

        private let stored = UsageWidgetStore.read() ?? UsageWidgetStore.previewEntry()

        private func entry(
            _ snapshot: UsageWidgetEntry, grouping: WidgetGrouping = .automatic,
            detail: WidgetDetail = .automatic, accent: WidgetAccentChoice = .theme
        ) -> UsageEntry {
            UsageEntry(
                date: Date(),
                glance: snapshot.glance(grouping: grouping, detail: detail),
                accent: accent, showsReset: true)
        }

        private func trimmed(_ count: Int) -> UsageWidgetEntry {
            var copy = stored
            copy.providers = Array(stored.providers.prefix(count))
            return copy
        }

        /// A provider at its wall, which is the state every size has to be legible in and the one a
        /// live snapshot almost never shows.
        private var walled: UsageWidgetEntry {
            var copy = trimmed(1)
            copy.providers = copy.providers.map { provider in
                var out = provider
                out.gauges = provider.gauges.enumerated().map { index, gauge in
                    guard index == 0 else { return gauge }
                    var full = gauge
                    full.fraction = 1
                    full.percentText = String(localized: "Used up")
                    return full
                }
                return out
            }
            return copy
        }

        private var balanceOnly: UsageWidgetEntry {
            var copy = stored
            copy.providers = stored.providers.filter { $0.gauges.contains { $0.limitUSD == nil && $0.usedUSD != nil } }
            return copy.providers.isEmpty ? trimmed(1) : copy
        }

        private var empty: UsageWidgetEntry {
            UsageWidgetEntry(date: stored.date, providers: [])
        }

        var body: some View {
            switch mode {
            case .store: storeLayout
            case .lock: LockBoard()
            case .home, .states: scrolling
            }
        }

        /// One of each Home Screen family, healthy, on a flat key colour: the layout the store panel
        /// cuts its tiles from.
        private var storeLayout: some View {
            ZStack {
                Color(red: 1, green: 0, blue: 1)
                VStack(spacing: 14) {
                    tile(entry(stored), 338, 354) { LargeUsageView(entry: $0, palette: $1) }
                    tile(entry(stored), 338, 158) { MediumUsageView(entry: $0, palette: $1) }
                    HStack(spacing: 14) {
                        tile(entry(stored), 158, 158) { SmallUsageView(entry: $0, palette: $1) }
                        tile(entry(balanceOnly), 158, 158) { SmallUsageView(entry: $0, palette: $1) }
                    }
                }
                .padding(.top, 40)
            }
            .ignoresSafeArea()
        }

        private var scrolling: some View {
            ScrollView {
                VStack(spacing: 10) {
                    switch mode {
                    case .home:
                        label("Every provider · large")
                        tile(entry(stored), 338, 354) { LargeUsageView(entry: $0, palette: $1) }
                        label("Medium · automatic, then compact in provider colours")
                        tile(entry(stored), 338, 158) { MediumUsageView(entry: $0, palette: $1) }
                        tile(entry(stored, detail: .compact, accent: .provider), 338, 158) {
                            MediumUsageView(entry: $0, palette: $1)
                        }
                    case .states:
                        label("Small · automatic, tightest-first, at the wall, balance")
                        HStack(spacing: 12) {
                            tile(entry(stored), 158, 158) { SmallUsageView(entry: $0, palette: $1) }
                            tile(entry(stored, grouping: .hottest), 158, 158) {
                                SmallUsageView(entry: $0, palette: $1)
                            }
                        }
                        HStack(spacing: 12) {
                            tile(entry(walled), 158, 158) { SmallUsageView(entry: $0, palette: $1) }
                            tile(entry(balanceOnly), 158, 158) {
                                SmallUsageView(entry: $0, palette: $1)
                            }
                        }
                        label("At the wall · medium, and nothing stored")
                        tile(entry(walled), 338, 158) { MediumUsageView(entry: $0, palette: $1) }
                        HStack(spacing: 12) {
                            tile(entry(empty), 158, 158) { SmallUsageView(entry: $0, palette: $1) }
                            tile(entry(empty), 158, 158) { MediumUsageView(entry: $0, palette: $1) }
                        }
                    case .store:
                        EmptyView()
                    case .lock:
                        EmptyView()
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
            }
        }

        private func label(_ text: String) -> some View {
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
        }

        private func palette(_ entry: UsageEntry) -> WidgetPalette {
            WidgetPalette.resolve(
                choice: entry.accent, dark: colorScheme == .dark, mode: .fullColor)
        }

        private func tile(
            _ entry: UsageEntry, _ width: CGFloat, _ height: CGFloat,
            @ViewBuilder _ content: (UsageEntry, WidgetPalette) -> some View
        ) -> some View {
            let palette = palette(entry)
            return ZStack {
                ContainerBackdrop(glance: entry.glance, palette: palette)
                content(entry, palette).padding(16)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.12)))
        }

    }

    /// The accessories at the sizes a 6.5-inch Lock Screen gives them, in white over a dark
    /// wallpaper the way the vibrant mode draws them: a real Claude Max account, its wall, several
    /// providers, a balance and nothing stored.
    private struct LockBoard: View {
        private let now = Date()

        private func gauge(_ label: String, _ fraction: Double, resetsIn: TimeInterval) -> UsageWidgetEntry.GaugeSnapshot {
            UsageWidgetEntry.GaugeSnapshot(
                label: label, fraction: fraction, percentText: "\(Int((fraction * 100).rounded()))%",
                caption: "", resetsAt: now.addingTimeInterval(resetsIn))
        }

        private func claude(_ session: Double, _ weekly: Double) -> UsageWidgetEntry {
            UsageWidgetEntry(
                date: now,
                providers: [
                    UsageWidgetEntry.ProviderSnapshot(
                        providerName: "Claude Code", subtitle: "Max", isLive: true,
                        gauges: [
                            gauge("5-hour session", session, resetsIn: 4_440),
                            gauge("Weekly", weekly, resetsIn: 266_400),
                            gauge("Weekly · Opus", weekly * 0.5, resetsIn: 266_400),
                        ])
                ])
        }

        private var several: UsageWidgetEntry {
            var entry = claude(0.47, 0.62)
            entry.providers += UsageWidgetStore.previewEntry().providers.filter { $0.providerName != "Claude Code" }
            return entry
        }

        private var balance: UsageWidgetEntry {
            var entry = UsageWidgetStore.previewEntry()
            entry.providers = entry.providers.filter { $0.providerName == "DeepSeek" }
            return entry
        }

        private func entry(_ snapshot: UsageWidgetEntry, detail: WidgetDetail = .automatic) -> UsageEntry {
            UsageEntry(
                date: now, glance: snapshot.glance(grouping: .automatic, detail: detail, now: now),
                accent: .theme, showsReset: true, detail: detail)
        }

        var body: some View {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.16, green: 0.22, blue: 0.26), Color(red: 0.05, green: 0.07, blue: 0.1)],
                    startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                VStack(spacing: 18) {
                    caption("Inline")
                    AccessoryInlineView(entry: entry(claude(0.47, 0.62))).frame(width: 230, height: 26)
                    AccessoryInlineView(entry: entry(claude(0.2, 0.3))).frame(width: 230, height: 26)
                    caption("Circular · Claude 47/62 · 91/70 · wall · several · balance · empty")
                    HStack(spacing: 12) {
                        circular(claude(0.47, 0.62))
                        circular(claude(0.91, 0.70))
                        circular(claude(1, 0.88))
                    }
                    HStack(spacing: 12) {
                        circular(several)
                        circular(balance)
                        circular(UsageWidgetEntry(date: now, providers: []))
                    }
                    caption("Rectangular · Claude, near the wall, at the wall")
                    rectangular(entry(claude(0.47, 0.62)))
                    rectangular(entry(claude(0.91, 0.70)))
                    rectangular(entry(claude(1, 0.88)))
                    caption("Rectangular · balance, compact several")
                    HStack(spacing: 12) {
                        rectangular(entry(balance))
                        rectangular(entry(several, detail: .compact))
                    }
                }
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark)
                .padding(.top, 50)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }

        private func caption(_ text: String) -> some View {
            Text(text).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
        }

        private func circular(_ snapshot: UsageWidgetEntry) -> some View {
            AccessoryCircularView(entry: entry(snapshot)).frame(width: 76, height: 76)
        }

        private func rectangular(_ entry: UsageEntry) -> some View {
            AccessoryRectangularView(entry: entry)
                .frame(width: 172, height: 76)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.12)))
        }
    }
#endif
