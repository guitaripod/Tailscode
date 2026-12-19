import Foundation

/// The phone screens `PhoneOffer` shows, as marks every desk paints with its own toolkit, so
/// the Mac's stage and the Linux card show one phone. A screen carries no words, only the clock
/// a Lock Screen shows and bars where words would stand, so it reads the same in every
/// language. Measures count from the top left corner of a phone `width` by `height`, bezel
/// included; inks are roles each desk resolves from its theme on a dark ground.
public enum PhoneArt {
    public static let width = 360.0
    public static let height = 780.0
    /// The phone's corner radius as a share of its height, for a toolkit that rounds a card.
    public static let corner = outerRadius / height

    public enum Ink: Sendable, Hashable {
        /// The screen's own dark ground.
        case ground
        /// The phone's black body and the island.
        case shade
        case label
        case accent
        case info
        case special
        case success
        /// What is set on an accent, a success or a tint: black or white, whichever reads.
        case onAccent
    }

    public struct Box: Sendable, Hashable {
        public var x: Double
        public var top: Double
        public var width: Double
        public var height: Double

        public init(_ x: Double, _ top: Double, _ width: Double, _ height: Double) {
            self.x = x
            self.top = top
            self.width = width
            self.height = height
        }
    }

    public struct Spot: Sendable, Hashable {
        public var x: Double
        public var y: Double

        public init(_ x: Double, _ y: Double) {
            self.x = x
            self.y = y
        }
    }

    public enum Mark: Sendable, Hashable {
        case fill(Box, radius: Double, ink: Ink, alpha: Double)
        case outline(Box, radius: Double, ink: Ink, alpha: Double, width: Double)
        /// One stroke through the spots, with round ends and corners.
        case stroke([Spot], ink: Ink, alpha: Double, width: Double)
        /// A closed shape filled.
        case shape([Spot], ink: Ink, alpha: Double)
        /// The ink falling from the screen's top edge, gone `depth` down.
        case wash(Ink, strength: Double, depth: Double)
        /// A round light fading out from its centre.
        case glow(Spot, radius: Double, ink: Ink, alpha: Double)
        /// One line of light text centred in its box: the Lock Screen's clock.
        case clock(String, size: Double, box: Box)
    }

    public static func marks(for stop: PhoneOffer.Stop) -> [Mark] {
        body + drawn(stop) + [rim]
    }

    /// The screen inside the bezel, where every mark of a stop falls.
    public static let screen = Box(bezel, bezel, width - 2 * bezel, height - 2 * bezel)

    private static func drawn(_ stop: PhoneOffer.Stop) -> [Mark] {
        switch stop {
        case .approve: approve
        case .live: live
        case .reply: reply
        case .finished: finished
        }
    }

    private static let bezel = 12.0
    private static let outerRadius = 62.0
    private static let screenRadius = 52.0

    private static var body: [Mark] {
        [
            .fill(Box(0, 0, width, height), radius: outerRadius, ink: .shade, alpha: 1),
            .fill(screen, radius: screenRadius, ink: .ground, alpha: 1),
        ]
    }

    private static var rim: Mark {
        .outline(Box(0, 0, width, height), radius: outerRadius, ink: .label, alpha: 0.32, width: 4)
    }

    private static var island: Mark {
        .fill(Box(132, 30, 96, 30), radius: 15, ink: .shade, alpha: 1)
    }

    private static var homeIndicator: Mark {
        .fill(Box(118, 748, 124, 7), radius: 3.5, ink: .label, alpha: 0.7)
    }

    private static func lockScreenClock(top: Double) -> [Mark] {
        [
            .clock("9:41", size: 112, box: Box(bezel, top, width - 2 * bezel, 120)),
            .fill(Box(126, top + 130, 108, 14), radius: 7, ink: .label, alpha: 0.5),
        ]
    }

    /// A Lock Screen holding an agent's ask: the command it wants to run and Allow beside Deny.
    private static var approve: [Mark] {
        var marks: [Mark] = [
            .wash(.accent, strength: 0.6, depth: 560),
            .glow(Spot(180, 720), radius: 300, ink: .special, alpha: 0.32),
            island,
        ]
        marks += lock(in: Box(168, 82, 24, 30), ink: .label, alpha: 0.9)
        marks += lockScreenClock(top: 120)
        marks += [
            .fill(Box(24, 330, 312, 232), radius: 36, ink: .label, alpha: 0.17),
            .fill(Box(42, 350, 54, 54), radius: 14, ink: .accent, alpha: 1),
        ]
        marks += prompt(in: Box(54, 363, 30, 28), ink: .onAccent)
        marks += [
            .fill(Box(110, 358, 120, 16), radius: 8, ink: .label, alpha: 0.9),
            .fill(Box(286, 360, 32, 11), radius: 5.5, ink: .label, alpha: 0.4),
            .fill(Box(110, 386, 176, 12), radius: 6, ink: .label, alpha: 0.5),
            .fill(Box(42, 422, 276, 52), radius: 15, ink: .shade, alpha: 0.5),
            .fill(Box(58, 442, 18, 12), radius: 6, ink: .accent, alpha: 1),
            .fill(Box(84, 442, 150, 12), radius: 6, ink: .label, alpha: 0.75),
            .fill(Box(42, 490, 134, 54), radius: 27, ink: .accent, alpha: 1),
        ]
        marks += check(in: Box(92, 503, 34, 28), ink: .onAccent, width: 7)
        marks.append(.fill(Box(184, 490, 134, 54), radius: 27, ink: .label, alpha: 0.16))
        marks += cross(in: Box(240, 506, 22, 22), ink: .label, alpha: 0.85, width: 6)
        marks += [
            .fill(Box(44, 664, 58, 58), radius: 29, ink: .label, alpha: 0.15),
            .fill(Box(258, 664, 58, 58), radius: 29, ink: .label, alpha: 0.15),
            homeIndicator,
        ]
        return marks
    }

    /// A Lock Screen with a Live Activity for each of three running turns, the island following
    /// the first.
    private static var live: [Mark] {
        var marks: [Mark] = [
            .wash(.special, strength: 0.55, depth: 600),
            .glow(Spot(180, 760), radius: 280, ink: .accent, alpha: 0.28),
            .fill(Box(70, 28, 220, 36), radius: 18, ink: .shade, alpha: 1),
            .fill(Box(84, 36, 20, 20), radius: 10, ink: .accent, alpha: 1),
            .fill(Box(220, 40, 56, 12), radius: 6, ink: .label, alpha: 0.2),
            .fill(Box(220, 40, 38, 12), radius: 6, ink: .accent, alpha: 1),
        ]
        marks += lockScreenClock(top: 84)
        let tints: [Ink] = [.accent, .info, .special]
        let done = [0.72, 0.38, 0.9]
        let words = [150.0, 118, 170]
        for turn in 0..<3 {
            let top = 278 + Double(turn) * 124
            marks += [
                .fill(Box(24, top, 312, 110), radius: 32, ink: .label, alpha: 0.16),
                .fill(Box(42, top + 27, 56, 56), radius: 28, ink: tints[turn], alpha: 1),
            ]
            marks += prompt(in: Box(56, top + 41, 28, 28), ink: .onAccent)
            marks += [
                .fill(Box(114, top + 30, words[turn], 15), radius: 7.5, ink: .label, alpha: 0.88),
                .fill(Box(114, top + 66, 198, 12), radius: 6, ink: .label, alpha: 0.2),
                .fill(Box(114, top + 66, 198 * done[turn], 12), radius: 6, ink: tints[turn], alpha: 1),
            ]
        }
        marks.append(homeIndicator)
        return marks
    }

    /// A finished turn's notice opened to answer it: what the agent said, a reply on its way and
    /// the keyboard it is typed on.
    private static var reply: [Mark] {
        var marks: [Mark] = [
            .wash(.info, strength: 0.55, depth: 560),
            .glow(Spot(180, 420), radius: 240, ink: .accent, alpha: 0.2),
            island,
            .fill(Box(24, 92, 312, 240), radius: 36, ink: .label, alpha: 0.17),
            .fill(Box(42, 112, 54, 54), radius: 14, ink: .accent, alpha: 1),
        ]
        marks += prompt(in: Box(54, 125, 30, 28), ink: .onAccent)
        marks += [
            .fill(Box(110, 120, 120, 16), radius: 8, ink: .label, alpha: 0.9),
            .fill(Box(110, 146, 84, 11), radius: 5.5, ink: .label, alpha: 0.4),
            .fill(Box(278, 116, 40, 40), radius: 20, ink: .success, alpha: 1),
        ]
        marks += check(in: Box(288, 127, 20, 17), ink: .onAccent, width: 5)
        marks += [
            .fill(Box(42, 192, 270, 13), radius: 6.5, ink: .label, alpha: 0.55),
            .fill(Box(42, 220, 240, 13), radius: 6.5, ink: .label, alpha: 0.55),
            .fill(Box(42, 248, 256, 13), radius: 6.5, ink: .label, alpha: 0.55),
            .fill(Box(42, 276, 150, 13), radius: 6.5, ink: .label, alpha: 0.55),
            .fill(Box(24, 352, 312, 66), radius: 33, ink: .label, alpha: 0.17),
            .fill(Box(48, 379, 150, 13), radius: 6.5, ink: .label, alpha: 0.9),
            .fill(Box(205, 371, 4, 29), radius: 2, ink: .accent, alpha: 1),
            .fill(Box(274, 359, 52, 52), radius: 26, ink: .accent, alpha: 1),
        ]
        marks += plane(in: Box(285, 370, 30, 30), ink: .onAccent)
        marks += keyboard
        marks.append(homeIndicator)
        return marks
    }

    /// Work that ended while the person was away: done, said once, with the turns that ended
    /// under it.
    private static var finished: [Mark] {
        var marks: [Mark] = [
            .wash(.success, strength: 0.45, depth: 520),
            .glow(Spot(180, 196), radius: 190, ink: .success, alpha: 0.42),
            .glow(Spot(180, 760), radius: 260, ink: .info, alpha: 0.24),
            island,
            .fill(Box(118, 118, 124, 124), radius: 62, ink: .success, alpha: 1),
        ]
        marks += check(in: Box(146, 152, 68, 56), ink: .onAccent, width: 13)
        marks += [
            .fill(Box(105, 270, 150, 17), radius: 8.5, ink: .label, alpha: 0.9),
            .fill(Box(136, 300, 88, 12), radius: 6, ink: .label, alpha: 0.45),
        ]
        let tints: [Ink] = [.accent, .info, .special]
        let words = [168.0, 132, 154]
        for row in 0..<3 {
            let top = 356 + Double(row) * 100
            marks += [
                .fill(Box(24, top, 312, 86), radius: 28, ink: .label, alpha: 0.15),
                .fill(Box(42, top + 19, 48, 48), radius: 24, ink: tints[row], alpha: 1),
            ]
            marks += check(in: Box(55, top + 33, 22, 18), ink: .onAccent, width: 5)
            marks += [
                .fill(Box(106, top + 24, words[row], 14), radius: 7, ink: .label, alpha: 0.88),
                .fill(Box(106, top + 50, words[row] * 0.6, 11), radius: 5.5, ink: .label, alpha: 0.4),
            ]
        }
        marks.append(homeIndicator)
        return marks
    }

    private static var keyboard: [Mark] {
        var marks: [Mark] = []
        let rows: [(count: Int, top: Double)] = [(10, 470), (9, 528), (7, 586)]
        let key = 27.5
        let gap = 5.0
        for row in rows {
            let span = Double(row.count) * key + Double(row.count - 1) * gap
            let start = (width - span) / 2
            for index in 0..<row.count {
                marks.append(
                    .fill(
                        Box(start + Double(index) * (key + gap), row.top, key, 46), radius: 8, ink: .label,
                        alpha: 0.16))
            }
        }
        marks.append(.fill(Box(96, 644, 168, 46), radius: 8, ink: .label, alpha: 0.16))
        marks.append(.fill(Box(272, 644, 52, 46), radius: 8, ink: .accent, alpha: 0.9))
        return marks
    }

    private static func check(in box: Box, ink: Ink, alpha: Double = 1, width: Double) -> [Mark] {
        [
            .stroke(
                [
                    Spot(box.x + box.width * 0.06, box.top + box.height * 0.55),
                    Spot(box.x + box.width * 0.38, box.top + box.height * 0.88),
                    Spot(box.x + box.width * 0.94, box.top + box.height * 0.12),
                ], ink: ink, alpha: alpha, width: width)
        ]
    }

    private static func cross(in box: Box, ink: Ink, alpha: Double, width: Double) -> [Mark] {
        [
            .stroke(
                [Spot(box.x, box.top), Spot(box.x + box.width, box.top + box.height)], ink: ink, alpha: alpha,
                width: width),
            .stroke(
                [Spot(box.x + box.width, box.top), Spot(box.x, box.top + box.height)], ink: ink, alpha: alpha,
                width: width),
        ]
    }

    /// A terminal's prompt, `>_`: the agents' own mark, drawn for every one of them alike.
    private static func prompt(in box: Box, ink: Ink) -> [Mark] {
        let stroke = box.width * 0.17
        return [
            .stroke(
                [
                    Spot(box.x + box.width * 0.08, box.top + box.height * 0.18),
                    Spot(box.x + box.width * 0.44, box.top + box.height * 0.5),
                    Spot(box.x + box.width * 0.08, box.top + box.height * 0.82),
                ], ink: ink, alpha: 1, width: stroke),
            .stroke(
                [
                    Spot(box.x + box.width * 0.56, box.top + box.height * 0.84),
                    Spot(box.x + box.width * 0.94, box.top + box.height * 0.84),
                ], ink: ink, alpha: 1, width: stroke),
        ]
    }

    private static func lock(in box: Box, ink: Ink, alpha: Double) -> [Mark] {
        let bodyTop = box.top + box.height * 0.44
        let left = box.x + box.width * 0.22
        let right = box.x + box.width * 0.78
        let radius = (right - left) / 2
        let centre = Spot((left + right) / 2, box.top + radius + box.height * 0.04)
        var shackle = [Spot(left, bodyTop)]
        for step in 0...12 {
            let angle = Double.pi + Double.pi * Double(step) / 12
            shackle.append(Spot(centre.x + radius * cos(angle), centre.y + radius * sin(angle)))
        }
        shackle.append(Spot(right, bodyTop))
        return [
            .stroke(shackle, ink: ink, alpha: alpha, width: box.width * 0.16),
            .fill(Box(box.x, bodyTop, box.width, box.top + box.height - bodyTop), radius: box.width * 0.16, ink: ink, alpha: alpha),
        ]
    }

    /// A paper plane, the send button's mark.
    private static func plane(in box: Box, ink: Ink) -> [Mark] {
        [
            .shape(
                [
                    Spot(box.x, box.top + box.height * 0.46),
                    Spot(box.x + box.width, box.top),
                    Spot(box.x + box.width * 0.6, box.top + box.height),
                    Spot(box.x + box.width * 0.44, box.top + box.height * 0.58),
                ], ink: ink, alpha: 1)
        ]
    }
}
