import CodingAgentKit
import Foundation

@testable import TailscodeCore

/// Type set by counting letters, so a page can be composed and checked where there are no fonts.
final class CountingScribe: ColosseumScribe, @unchecked Sendable {
    private(set) var drawn = 0

    private static func wide(_ line: ColosseumLine) -> Double { line.runs.contains(where: \.mono) ? 0.60 : 0.53 }

    func measure(_ line: ColosseumLine) -> ColosseumMeasure {
        let letter = line.size * Self.wide(line) + line.tracking
        let room = max(1, Int(line.width / letter))
        var rows = [0]
        for word in line.text.replacingOccurrences(of: "\u{2060}", with: "").split(separator: " ", omittingEmptySubsequences: false).map(\.count) {
            let last = rows[rows.count - 1]
            if last == 0 || last + 1 + word <= room {
                rows[rows.count - 1] = last == 0 ? word : last + 1 + word
            } else {
                rows.append(word)
            }
            while rows[rows.count - 1] > room {
                let over = rows[rows.count - 1] - room
                rows[rows.count - 1] = room
                rows.append(over)
            }
        }
        let shown = min(rows.count, max(1, line.lines))
        let widest = rows.prefix(shown).max() ?? 0
        return ColosseumMeasure(
            width: min(line.width, Double(widest) * letter), height: Double(shown) * line.size * 1.32, lines: shown, cut: rows.count > shown)
    }

    func draw(_ line: ColosseumLine, width: Int, height: Int, scale: Double, pad: Int) -> [UInt8] {
        drawn += 1
        return [UInt8](repeating: 255, count: width * height * 4)
    }
}

/// Every glass the Colosseum is known to be looked at through, and a few nobody ships.
enum ColosseumGlass {
    static let all: [(name: String, screen: ColosseumScreen)] = [
        ("iPhone", ColosseumScreen(width: 390, height: 844, scale: 3, insets: .init(top: 59, bottom: 34), tools: [.more, .close], touch: true)),
        ("iPhone on its side", ColosseumScreen(width: 844, height: 390, scale: 3, insets: .init(left: 59, bottom: 21, right: 59), tools: [.more, .close], touch: true)),
        ("iPhone XS", ColosseumScreen(width: 375, height: 812, scale: 3, insets: .init(top: 50, bottom: 34), tools: [.more, .close], touch: true)),
        ("iPhone SE", ColosseumScreen(width: 320, height: 568, scale: 2, insets: .init(top: 20), tools: [.more, .close], touch: true)),
        ("iPad", ColosseumScreen(width: 1376, height: 1032, scale: 2, insets: .init(top: 24, bottom: 20), tools: [.more, .close], touch: true)),
        ("iPad upright", ColosseumScreen(width: 1032, height: 1376, scale: 2, insets: .init(top: 24, bottom: 20), tools: [.more, .close], touch: true)),
        ("iPad mini slide over", ColosseumScreen(width: 320, height: 1032, scale: 2, insets: .init(top: 24, bottom: 20), tools: [.more, .close], touch: true)),
        ("Duo", ColosseumScreen(width: 951, height: 669, scale: 2, insets: .init(right: 84), tools: [.more, .close], touch: true)),
        ("Duo as a book", ColosseumScreen(width: 951, height: 669, scale: 2, insets: .init(right: 84), fold: .book(455.5...495.5), tools: [.more, .close], touch: true)),
        ("Duo as a laptop", ColosseumScreen(width: 669, height: 951, scale: 2, insets: .init(top: 24, bottom: 20), fold: .laptop(455.5...495.5), tools: [.more, .close], touch: true)),
        ("Duo shut", ColosseumScreen(width: 466, height: 678, scale: 3, insets: .init(bottom: 34, right: 84), rail: .init(isLeft: false, camera: 120), tools: [.more, .close], touch: true)),
        ("Duo shut on its side", ColosseumScreen(width: 678, height: 466, scale: 3, insets: .init(left: 84, bottom: 21), rail: .init(isLeft: true, camera: 120), tools: [.more, .close], touch: true)),
        ("Duo shut, large text", ColosseumScreen(width: 466, height: 678, scale: 3, insets: .init(bottom: 34, right: 84), rail: .init(isLeft: false, camera: 120), tools: [.more, .close], textScale: 1.6, touch: true)),
        ("window", ColosseumScreen(width: 1280, height: 800, tools: [.more, .close])),
        ("small window", ColosseumScreen(width: 640, height: 440, tools: [.more, .close])),
        ("display", ColosseumScreen(width: 1920, height: 1080, tools: [.more, .close])),
        ("Mac", ColosseumScreen(width: 1512, height: 945, scale: 2, insets: .init(top: 28), tools: [.more, .close])),
        ("wide display", ColosseumScreen(width: 3440, height: 1440, tools: [.more, .close])),
        ("upright display", ColosseumScreen(width: 1080, height: 1920, tools: [.more, .close])),
        ("large text", ColosseumScreen(width: 390, height: 844, scale: 3, insets: .init(top: 59, bottom: 34), tools: [.more, .close], textScale: 1.6, touch: true)),
        ("large text on a desk", ColosseumScreen(width: 1280, height: 800, tools: [.more, .close], textScale: 1.6)),
    ]

    static let day = Date(timeIntervalSince1970: 1_800_000_000)
}

extension ColosseumBrief {
    static func of(_ wall: AgentWall, on screen: ColosseumScreen, hour: AgentHour? = nil, style: ColosseumStyle = .standard, now: Date = ColosseumGlass.day) -> ColosseumBrief {
        let palette = WallPalette.current(theme: .outerRim)
        return ColosseumBrief(
            screen: screen, style: style, wall: wall, hour: hour, look: ColosseumLook(palette: palette, style: style, now: now), palette: palette, now: now)
    }
}

extension ColosseumInscription {
    var rect: ColosseumRect { ColosseumRect(x: x, y: y, width: region.measure.width, height: region.measure.height) }
}
