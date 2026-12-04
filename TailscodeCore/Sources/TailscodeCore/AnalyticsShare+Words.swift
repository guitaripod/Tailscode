import Foundation

/// The month as words: the filename a card is saved under, and the plain and Markdown text a
/// paste carries, written from the same numbers the card draws.
extension AnalyticsShare {
    static func filename(
        window: UsageWindow, work: String, now: Date, calendar: Calendar
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: now)
        let safeWork = work
            .replacingOccurrences(of: "~", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: "€", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "-")
        return "tailscode-\(window.rawValue)-\(day)-\(safeWork).png"
    }

    static func plainText(_ analytics: UsageAnalytics, money: ShareMoney) -> String {
        var lines: [String] = [
            analytics.window.surfaceTitle,
            money == .hidden ? analytics.workHeadline : analytics.headline,
            analytics.windowLabel,
        ]
        if let perDay = money == .hidden ? analytics.workPerDayLine : analytics.perDayLine {
            lines.append(perDay)
        }
        lines.append(analytics.activityLine)
        if money == .shown, let hosted = analytics.hostedLine { lines.append(hosted) }
        if money == .shown, let delta = analytics.deltaLine { lines.append(delta) }
        if let peak = analytics.peakDay, peak.share > 0 {
            lines.append(
                Localized.text("Peak %@ · %@", peak.title, Card.dayValue(peak, money: money)))
        }
        if let clock = analytics.clockLine { lines.append(clock) }
        if analytics.isLocalLed {
            appendLocalLines(&lines, analytics.localWork, money: money)
        }
        appendMeterLines(
            &lines, title: Localized.text("Providers"), meters: analytics.providers, limit: 5,
            money: money)
        appendMeterLines(
            &lines, title: Localized.text("Models"), meters: analytics.models, limit: 5,
            money: money)
        if !analytics.isLocalLed {
            appendLocalLines(&lines, analytics.localWork, money: money)
        }
        appendMeterLines(
            &lines, title: Localized.text("Projects"), meters: analytics.projects, limit: 5,
            money: money)
        appendMeterLines(
            &lines, title: Localized.text("Tools"), meters: analytics.tools, limit: 5, money: money)
        let records = money == .hidden ? analytics.records.filter { !$0.isMoney } : analytics.records
        if !records.isEmpty {
            lines.append("")
            lines.append(Localized.text("Records"))
            for record in records {
                var row = "\(record.title): \(record.value)"
                if let detail = record.detail, !detail.isEmpty { row += " — \(detail)" }
                lines.append(row)
            }
        }
        let insights =
            money == .hidden
            ? analytics.findings.filter { !$0.isMoney }.prefix(3).map(\.text)
            : analytics.insights
        if !insights.isEmpty {
            lines.append("")
            lines.append(Localized.text("What stands out"))
            for insight in insights { lines.append("• \(insight)") }
        }
        lines.append("")
        if let modelsLine = Card.footLine(analytics.modelsLine, money: money) {
            lines.append("")
            lines.append(modelsLine)
        }
        if let coverageNote = money == .hidden
            ? analytics.workCoverageNote : analytics.coverageNote
        {
            lines.append("")
            lines.append(coverageNote)
        }
        lines.append(money == .hidden ? analytics.workSource : analytics.source)
        if money == .shown {
            lines.append(Localized.text("API-equivalent estimate · not a bill"))
        }
        if !analytics.missingServers.isEmpty {
            lines.append(
                Localized.text(
                    "Not counted: %@", analytics.missingServers.joined(separator: ", ")))
        }
        lines.append("")
        lines.append("— Tailscode")
        return lines.joined(separator: "\n")
    }

    static func markdown(_ analytics: UsageAnalytics, money: ShareMoney) -> String {
        var lines: [String] = [
            "# \(analytics.window.surfaceTitle)",
            "",
            "**\(money == .hidden ? analytics.workHeadline : analytics.headline)** · \(analytics.windowLabel)",
        ]
        if let perDay = money == .hidden ? analytics.workPerDayLine : analytics.perDayLine {
            lines.append("")
            lines.append(perDay)
        }
        lines.append("")
        lines.append(analytics.activityLine)
        if money == .shown, let hosted = analytics.hostedLine {
            lines.append("")
            lines.append("_\(hosted)_")
        }
        if money == .shown, let delta = analytics.deltaLine {
            lines.append("")
            lines.append(delta)
        }
        if let peak = analytics.peakDay, peak.share > 0 {
            lines.append("")
            lines.append(
                Localized.text("Peak %@ · %@", peak.title, Card.dayValue(peak, money: money)))
        }
        if analytics.isLocalLed {
            appendMarkdownLocal(&lines, analytics.localWork, money: money)
        }
        appendMarkdownMeters(
            &lines, title: Localized.text("Providers"), meters: analytics.providers, money: money)
        appendMarkdownMeters(
            &lines, title: Localized.text("Models"), meters: analytics.models, money: money)
        if !analytics.isLocalLed {
            appendMarkdownLocal(&lines, analytics.localWork, money: money)
        }
        appendMarkdownMeters(
            &lines, title: Localized.text("Projects"), meters: analytics.projects, money: money)
        appendMarkdownMeters(
            &lines, title: Localized.text("Tools"), meters: analytics.tools, money: money)
        let records = money == .hidden ? analytics.records.filter { !$0.isMoney } : analytics.records
        if !records.isEmpty {
            lines.append("")
            lines.append("## \(Localized.text("Records"))")
            for record in records {
                var row = "- **\(record.title):** \(record.value)"
                if let detail = record.detail, !detail.isEmpty { row += " — \(detail)" }
                lines.append(row)
            }
        }
        let insights =
            money == .hidden
            ? analytics.findings.filter { !$0.isMoney }.prefix(3).map(\.text)
            : analytics.insights
        if !insights.isEmpty {
            lines.append("")
            lines.append("## \(Localized.text("What stands out"))")
            for insight in insights { lines.append("- \(insight)") }
        }
        lines.append("")
        if let modelsLine = Card.footLine(analytics.modelsLine, money: money) {
            lines.append("")
            lines.append(modelsLine)
        }
        if let coverageNote = money == .hidden
            ? analytics.workCoverageNote : analytics.coverageNote
        {
            lines.append("")
            lines.append("_\(coverageNote)_")
        }
        lines.append("_\(money == .hidden ? analytics.workSource : analytics.source)_")
        if money == .shown {
            lines.append("")
            lines.append("_\(Localized.text("API-equivalent estimate · not a bill"))_")
        }
        if !analytics.missingServers.isEmpty {
            lines.append("")
            lines.append(
                "_\(Localized.text("Not counted: %@", analytics.missingServers.joined(separator: ", ")))_"
            )
        }
        lines.append("")
        lines.append("— *Tailscode*")
        return lines.joined(separator: "\n")
    }

    private static func appendMeterLines(
        _ lines: inout [String], title: String, meters: [UsageAnalytics.Meter], limit: Int,
        money: ShareMoney
    ) {
        guard !meters.isEmpty else { return }
        lines.append("")
        lines.append(title)
        for meter in meters.prefix(limit) { lines.append(meterRow(meter, money: money)) }
    }

    /// One meter as a line of pasted text, its name and its facts.
    private static func meterRow(_ meter: UsageAnalytics.Meter, money: ShareMoney) -> String {
        "\(meter.label)\(meterSuffix(meter, money: money))"
    }

    /// What follows a meter's name in pasted text: its speed and, where prices are written, its
    /// price; with prices hidden the detail loses the phrases that state one and keeps the rest.
    private static func meterSuffix(_ meter: UsageAnalytics.Meter, money: ShareMoney) -> String {
        let trailing = money == .hidden ? meter.speed : meter.trailing
        let detail = money == .hidden ? Card.workDetail(meter.detail) : meter.detail
        let value = trailing.map { " · \($0)" } ?? ""
        let words = detail.isEmpty ? "" : " · \(detail)"
        return value + words
    }

    private static func appendLocalLines(
        _ lines: inout [String], _ work: UsageAnalytics.LocalWork?, money: ShareMoney
    ) {
        guard let work else { return }
        lines.append("")
        lines.append(work.title)
        lines.append(work.headline)
        lines.append(statLine(work))
        for meter in work.models { lines.append(meterRow(meter, money: money)) }
        if let caption = work.caption { lines.append(caption) }
    }

    private static func appendMarkdownLocal(
        _ lines: inout [String], _ work: UsageAnalytics.LocalWork?, money: ShareMoney
    ) {
        guard let work else { return }
        lines.append("")
        lines.append("## \(work.title)")
        lines.append("")
        lines.append("**\(work.headline)**")
        lines.append("")
        lines.append(statLine(work))
        for meter in work.models {
            lines.append("- **\(meter.label)**\(meterSuffix(meter, money: money))")
        }
        if let caption = work.caption {
            lines.append("")
            lines.append("_\(caption)_")
        }
    }

    static func statLine(_ work: UsageAnalytics.LocalWork) -> String {
        work.stats.map { stat in
            "\(stat.label) \(stat.value)" + (stat.detail.map { " \($0)" } ?? "")
        }.joined(separator: " · ")
    }

    private static func appendMarkdownMeters(
        _ lines: inout [String], title: String, meters: [UsageAnalytics.Meter], money: ShareMoney
    ) {
        guard !meters.isEmpty else { return }
        lines.append("")
        lines.append("## \(title)")
        for meter in meters.prefix(5) {
            lines.append("- **\(meter.label)**\(meterSuffix(meter, money: money))")
        }
    }
}
