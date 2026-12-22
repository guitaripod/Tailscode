import SwiftUI
import Testing
import UIKit

@testable import Tailscode

/// The board's rows are drawn where they are told to stand, with nothing to measure them, so the
/// places themselves have to be right.
@MainActor
@Suite("Board picture")
struct BoardPictureTests {
    private static let styles: [(style: BoardRowStyle, counts: ClosedRange<Int>, widths: [CGFloat])] = [
        (.list, 2...3, [292, 332, 372, 400]), (.tiles, 4...6, [292, 332, 372, 400]),
        (.island, 1...4, [300, 340, 380]), (.small, 1...2, [130, 154, 180]),
    ]

    private func end(ran: TimeInterval, size: CGFloat, pulse: CGFloat?) -> BoardEnd {
        BoardEnd(clock: RunningClock.width(ran: ran, size: size), pulse: pulse)
    }

    @Test("Every part of a row stands inside it and beside the others")
    func places() {
        for (style, counts, widths) in Self.styles {
            for count in counts {
                for width in widths {
                    for ran in [5.0, 4000, 40_000] {
                        let ends = (0..<count).map { index in
                            end(ran: ran, size: style.clockSize, pulse: index == 1 ? nil : CardBeat.width(12))
                        }
                        let spots = style.spots(ends: ends, width: width)
                        #expect(spots.count == count)
                        #expect(abs((spots.map(\.area.maxY).max() ?? 0) - style.height(count)) < 0.01)
                        for (index, spot) in spots.enumerated() {
                            #expect(spot.area.minX >= 0 && spot.area.maxX <= width + 0.01)
                            for part in [spot.mark, spot.title, spot.clock] + [spot.line, spot.beat].compactMap({ $0 }) {
                                #expect(spot.area.insetBy(dx: -0.01, dy: -0.01).contains(part))
                                #expect(part.width > 20 || part == spot.mark)
                            }
                            #expect(spot.mark.maxX < spot.title.minX)
                            #expect(spot.title.maxX < spot.clock.minX)
                            if let line = spot.line, let beat = spot.beat { #expect(line.maxX < beat.minX) }
                            for other in spots.dropFirst(index + 1) { #expect(!spot.area.intersects(other.area)) }
                        }
                    }
                }
            }
        }
    }

    @Test("A clock's column holds what it reads, for ten minutes to come", arguments: [9, 11, 12, 13, 16, 24] as [CGFloat])
    func clock(size: CGFloat) {
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        func digits(_ ran: TimeInterval) -> String {
            RunningClock.stopped(from: Date(timeIntervalSince1970: 0), to: Date(timeIntervalSince1970: ran))
        }
        for ran in stride(from: 0.0, through: 90 * 3600, by: 599) {
            let column = RunningClock.width(ran: ran, size: size)
            for later in [0.0, 300, 599] {
                let words = (digits(ran + later) as NSString).size(withAttributes: [.font: font]).width
                #expect(words <= column, "\(digits(ran + later)) at \(size)")
            }
        }
        let hours = ("9:59:59" as NSString).size(withAttributes: [.font: font]).width
        #expect(hours <= RunningClock.width(ran: 5, size: size, alone: true))
    }
}
