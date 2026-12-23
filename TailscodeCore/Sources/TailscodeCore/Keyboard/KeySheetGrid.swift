import Foundation

/// The sheet at rest laid out in columns, and the walk of the arrow keys over it.
public struct KeySheetGrid: Equatable, Sendable {
    public struct Place: Hashable, Sendable {
        public let column: Int
        public let row: Int

        public init(column: Int, row: Int) {
            self.column = column
            self.row = row
        }
    }

    public enum Step: Sendable {
        case up
        case down
        case left
        case right
    }

    public let columns: [[KeySheet.Section]]

    /// Sections in reading order, dealt into columns whose longest is as short as it can be.
    public init(_ sections: [KeySheet.Section], columns count: Int) {
        let heights = sections.map { Double($0.rows.count) + Self.heading }
        let limit = Self.shortest(heights, columns: max(1, count))
        var columns: [[KeySheet.Section]] = [[]]
        var filled = 0.0
        for (section, height) in zip(sections, heights) {
            if filled > 0, filled + height > limit {
                columns.append([])
                filled = 0
            }
            columns[columns.count - 1].append(section)
            filled += height
        }
        self.columns = columns
    }

    /// What a section's title and the gap above it take, in rows.
    private static let heading = 2.0

    public func row(at place: Place) -> KeySheet.Row? {
        guard columns.indices.contains(place.column) else { return nil }
        let rows = columns[place.column].flatMap(\.rows)
        return rows.indices.contains(place.row) ? rows[place.row] : nil
    }

    /// Where an arrow key goes from here, over the rows that do something. The first press lands on
    /// the first of them; sideways goes to the one nearest the same height, and an edge holds.
    public func step(_ step: Step, from place: Place?) -> Place? {
        guard let place else {
            return columns.indices.lazy.compactMap { stops($0).first.map(\.place) }.first
        }
        let column = stops(place.column)
        switch step {
        case .up: return column.last { $0.place.row < place.row }?.place ?? place
        case .down: return column.first { $0.place.row > place.row }?.place ?? place
        case .left, .right:
            let aside = step == .left ? Array(columns.indices.prefix(place.column).reversed()) : Array(columns.indices.dropFirst(place.column + 1))
            let here = column.first { $0.place == place }?.level ?? 0
            let nearest = aside.lazy.compactMap { stops($0).min { abs($0.level - here) < abs($1.level - here) } }.first
            return nearest?.place ?? place
        }
    }

    /// The rows of a column that do something, each with how far down it stands, the titles counted.
    private func stops(_ column: Int) -> [(place: Place, level: Double)] {
        var level = 0.0
        var row = 0
        var found: [(Place, Double)] = []
        for section in columns[column] {
            level += Self.heading
            for each in section.rows {
                if each.action != nil { found.append((Place(column: column, row: row), level)) }
                row += 1
                level += 1
            }
        }
        return found
    }

    /// The least height that lets the sections fit in this many columns without changing order.
    private static func shortest(_ heights: [Double], columns: Int) -> Double {
        var low = heights.max() ?? 0
        var high = heights.reduce(0, +)
        while high - low > 0.5 {
            let middle = (low + high) / 2
            if needed(heights, limit: middle) <= columns { high = middle } else { low = middle }
        }
        return needed(heights, limit: low) <= columns ? low : high
    }

    private static func needed(_ heights: [Double], limit: Double) -> Int {
        var columns = 1
        var filled = 0.0
        for height in heights {
            if filled > 0, filled + height > limit {
                columns += 1
                filled = 0
            }
            filled += height
        }
        return columns
    }
}
