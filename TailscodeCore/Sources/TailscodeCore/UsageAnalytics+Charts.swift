import CodingAgentKit
import Foundation

extension UsageAnalytics {
    /// One app's row in the day grid: what each column of the window held for that app, every
    /// column on the one scale the whole grid shares.
    public struct AppRow: Sendable, Equatable {
        public let label: String
        /// What the app did across the whole window, trailing its row: the money, or the tokens
        /// where nothing was billed.
        public let total: String
        public let columns: [AppColumn]
    }

    public struct AppColumn: Sendable, Equatable {
        public let title: String
        public let value: String
        /// `0...1` against the busiest cell of every app, so one shade means one amount on every row.
        public let share: Double
        public let isToday: Bool
    }

    /// One column of the running total: everything the window had up to and including this column.
    public struct RunningPoint: Sendable, Equatable {
        public let title: String
        public let value: String
        /// `0...1` of the window's whole total.
        public let share: Double
        public let isToday: Bool
    }

    /// One column of the cache chart: the share of what the models read that came from the prompt
    /// cache. A column where nothing was read carries no share and no value.
    public struct CacheColumn: Sendable, Equatable {
        public let title: String
        public let value: String?
        /// `0...1`, the cached part of what was read, never scaled against the other columns.
        public let share: Double
        public let isToday: Bool
    }

    struct AppTally {
        let name: String
        let cost: [String: Double]
        let tokens: [String: SessionSpendReport.Tokens]
    }

    struct AppCellTally {
        let cost: Double
        let work: Int
    }

    static let appRowLimit = 8

    static func appRows(
        apps: [AppTally], groups: [Group], priced: Bool, prefix: String,
        work: (SessionSpendReport.Tokens) -> Int
    ) -> [AppRow] {
        let cells: [[AppCellTally]] = apps.map { app in
            groups.map { group in
                group.days.reduce(into: AppCellTally(cost: 0, work: 0)) { sum, key in
                    sum = AppCellTally(
                        cost: sum.cost + (app.cost[key] ?? 0),
                        work: sum.work + (app.tokens[key].map(work) ?? 0))
                }
            }
        }
        let weigh = { (cell: AppCellTally) -> Double in priced ? cell.cost : Double(cell.work) }
        let peak = cells.flatMap { $0 }.map(weigh).max() ?? 0
        let totals = cells.map { row in
            row.reduce(into: AppCellTally(cost: 0, work: 0)) { sum, cell in
                sum = AppCellTally(cost: sum.cost + cell.cost, work: sum.work + cell.work)
            }
        }
        return apps.indices
            .filter { weigh(totals[$0]) > 0 }
            .sorted { lhs, rhs in
                weigh(totals[lhs]) == weigh(totals[rhs])
                    ? apps[lhs].name < apps[rhs].name : weigh(totals[lhs]) > weigh(totals[rhs])
            }
            .prefix(appRowLimit)
            .map { index in
                let total = totals[index]
                return AppRow(
                    label: apps[index].name,
                    total: priced
                        ? prefix + SessionSpend.money(total.cost)
                        : StatusFacts.tokens(total.work),
                    columns: zip(groups, cells[index]).map { group, cell in
                        AppColumn(
                            title: group.title,
                            value: priced
                                ? prefix + SessionSpend.money(cell.cost)
                                : StatusFacts.tokens(cell.work),
                            share: peak > 0 ? weigh(cell) / peak : 0,
                            isToday: group.holdsToday)
                    })
            }
    }

    static func runningPoints(bars: [DayBar], priced: Bool, prefix: String) -> [RunningPoint] {
        let total = bars.reduce(0.0) { $0 + (priced ? $1.costUSD : Double($1.tokens)) }
        guard total > 0 else { return [] }
        var sum = 0.0
        return bars.map { bar in
            sum += priced ? bar.costUSD : Double(bar.tokens)
            return RunningPoint(
                title: bar.title,
                value: priced
                    ? prefix + SessionSpend.money(sum) : StatusFacts.tokens(Int(sum.rounded())),
                share: sum / total,
                isToday: bar.isToday)
        }
    }

    static func cacheColumns(
        groups: [Group], tokens: [String: SessionSpendReport.Tokens]
    ) -> [CacheColumn] {
        let cached = groups.map { group in
            group.days.reduce(into: (read: 0, cacheRead: 0)) { sum, key in
                guard let day = tokens[key] else { return }
                sum.read += day.input + day.cacheRead
                sum.cacheRead += day.cacheRead
            }
        }
        guard cached.contains(where: { $0.cacheRead > 0 }) else { return [] }
        return zip(groups, cached).map { group, sum in
            let rate = sum.read > 0 ? Double(sum.cacheRead) / Double(sum.read) : 0
            return CacheColumn(
                title: group.title,
                value: sum.read > 0 ? "\(Int((rate * 100).rounded()))%" : nil,
                share: rate,
                isToday: group.holdsToday)
        }
    }
}
