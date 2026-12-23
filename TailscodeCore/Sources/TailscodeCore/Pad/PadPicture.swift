import Foundation

/// A picture of a pad as shapes, in the measure of its own width, so every client paints the same one in its
/// own colours and lights what is pressed. The families have bodies of their own: a pad to hold, two grips
/// with a phone between them, and the wide one with its screen in the middle.
public struct PadPicture: Equatable, Sendable {
    public enum Stroke: Equatable, Sendable {
        case move(Double, Double)
        case line(Double, Double)
        case curve(Double, Double, Double, Double, Double, Double)
        case close
    }

    public enum Shape: Equatable, Sendable {
        case round(x: Double, y: Double, radius: Double)
        case bar(SplitRect, corner: Double)
    }

    /// Something on the pad that lights up.
    public struct Part: Equatable, Sendable {
        public let button: PadButton
        public let shape: Shape
        /// The stick it is the head of, which leans as it is pushed.
        public var stick: PadSide?
    }

    /// The outline, one closed shape after the other.
    public let body: [Stroke]
    /// The glass in the middle, where there is some.
    public let screen: SplitRect?
    public let parts: [Part]
    /// How tall it is for a width of 1.
    public let height: Double

    public static func of(_ kind: PadKind) -> PadPicture {
        switch kind {
        case .steamDeck: return deck
        case .kishi: return grips
        case .playStation: return pad(cross: (0.225, 0.235), left: (0.372, 0.375))
        case .xbox, .nintendo, .generic: return pad(cross: (0.372, 0.375), left: (0.225, 0.235))
        }
    }

    /// Where a part is, whatever its shape.
    public static func frame(of shape: Shape) -> SplitRect {
        switch shape {
        case .round(let x, let y, let radius): return SplitRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
        case .bar(let rect, _): return rect
        }
    }

    private static func pad(cross: (Double, Double), left: (Double, Double)) -> PadPicture {
        PadPicture(
            body: [
                .move(0.36, 0.105), .curve(0.33, 0.085, 0.24, 0.075, 0.19, 0.105), .curve(0.11, 0.15, 0.06, 0.32, 0.035, 0.47),
                .curve(0.015, 0.6, 0.075, 0.655, 0.15, 0.62), .curve(0.215, 0.585, 0.255, 0.5, 0.33, 0.475),
                .curve(0.42, 0.455, 0.58, 0.455, 0.67, 0.475), .curve(0.745, 0.5, 0.785, 0.585, 0.85, 0.62),
                .curve(0.925, 0.655, 0.985, 0.6, 0.965, 0.47), .curve(0.94, 0.32, 0.89, 0.15, 0.81, 0.105),
                .curve(0.76, 0.075, 0.67, 0.085, 0.64, 0.105), .curve(0.6, 0.12, 0.4, 0.12, 0.36, 0.105), .close,
            ],
            screen: nil,
            parts: face(0.775, 0.235, 0.058, 0.031) + arms(cross.0, cross.1, 0.036) + shoulders
                + middle(0.5, 0.215, 0.075, 0.0175) + [
                    head(.l3, .left, left.0, left.1, 0.058), head(.r3, .right, 0.628, 0.375, 0.058),
                ] + paddles(0.31, 0.545),
            height: 0.66)
    }

    private static let shoulders: [Part] = [
        Part(button: .l2, shape: .bar(SplitRect(x: 0.175, y: 0.0, width: 0.12, height: 0.046), corner: 0.02)),
        Part(button: .r2, shape: .bar(SplitRect(x: 0.705, y: 0.0, width: 0.12, height: 0.046), corner: 0.02)),
        Part(button: .l1, shape: .bar(SplitRect(x: 0.165, y: 0.054, width: 0.15, height: 0.036), corner: 0.016)),
        Part(button: .r1, shape: .bar(SplitRect(x: 0.685, y: 0.054, width: 0.15, height: 0.036), corner: 0.016)),
    ]

    private static let grips = PadPicture(
        body: [
            .move(0.19, 0.075), .curve(0.12, 0.055, 0.06, 0.07, 0.035, 0.12), .curve(0.005, 0.19, 0.0, 0.36, 0.03, 0.43),
            .curve(0.055, 0.49, 0.13, 0.49, 0.19, 0.465), .close, .move(0.81, 0.075), .curve(0.88, 0.055, 0.94, 0.07, 0.965, 0.12),
            .curve(0.995, 0.19, 1.0, 0.36, 0.97, 0.43), .curve(0.945, 0.49, 0.87, 0.49, 0.81, 0.465), .close,
        ],
        screen: SplitRect(x: 0.2, y: 0.085, width: 0.6, height: 0.37),
        parts: face(0.895, 0.175, 0.042, 0.0235) + arms(0.115, 0.335, 0.029) + [
            head(.l3, .left, 0.1, 0.175, 0.046), head(.r3, .right, 0.885, 0.335, 0.046),
            Part(button: .l2, shape: .bar(SplitRect(x: 0.05, y: 0.0, width: 0.095, height: 0.03), corner: 0.013)),
            Part(button: .r2, shape: .bar(SplitRect(x: 0.855, y: 0.0, width: 0.095, height: 0.03), corner: 0.013)),
            Part(button: .l1, shape: .bar(SplitRect(x: 0.06, y: 0.036, width: 0.115, height: 0.022), corner: 0.01)),
            Part(button: .r1, shape: .bar(SplitRect(x: 0.825, y: 0.036, width: 0.115, height: 0.022), corner: 0.01)),
            Part(button: .options, shape: .round(x: 0.07, y: 0.435, radius: 0.0125)),
            Part(button: .share, shape: .round(x: 0.15, y: 0.435, radius: 0.0125)),
            Part(button: .menu, shape: .round(x: 0.915, y: 0.435, radius: 0.0125)),
        ] + paddles(0.0, 0.52),
        height: 0.56)

    private static let deck = PadPicture(
        body: [
            .move(0.16, 0.06), .line(0.84, 0.06), .curve(0.93, 0.06, 0.985, 0.09, 0.99, 0.19), .curve(1.0, 0.29, 0.99, 0.4, 0.955, 0.435),
            .curve(0.925, 0.46, 0.88, 0.43, 0.84, 0.42), .line(0.16, 0.42), .curve(0.12, 0.43, 0.075, 0.46, 0.045, 0.435),
            .curve(0.01, 0.4, 0.0, 0.29, 0.01, 0.19), .curve(0.015, 0.09, 0.07, 0.06, 0.16, 0.06), .close,
        ],
        screen: SplitRect(x: 0.245, y: 0.085, width: 0.51, height: 0.31),
        parts: face(0.927, 0.165, 0.032, 0.0185) + arms(0.073, 0.165, 0.0235) + [
            head(.l3, .left, 0.18, 0.165, 0.04), head(.r3, .right, 0.82, 0.165, 0.04),
            Part(button: .l2, shape: .bar(SplitRect(x: 0.045, y: 0.0, width: 0.1, height: 0.024), corner: 0.011)),
            Part(button: .r2, shape: .bar(SplitRect(x: 0.855, y: 0.0, width: 0.1, height: 0.024), corner: 0.011)),
            Part(button: .l1, shape: .bar(SplitRect(x: 0.06, y: 0.03, width: 0.115, height: 0.02), corner: 0.01)),
            Part(button: .r1, shape: .bar(SplitRect(x: 0.825, y: 0.03, width: 0.115, height: 0.02), corner: 0.01)),
            Part(button: .options, shape: .round(x: 0.125, y: 0.092, radius: 0.0105)),
            Part(button: .menu, shape: .round(x: 0.875, y: 0.092, radius: 0.0105)),
            Part(button: .share, shape: .round(x: 0.835, y: 0.385, radius: 0.0105)),
        ] + paddles(0.0, 0.475),
        height: 0.52)

    private static func face(_ x: Double, _ y: Double, _ reach: Double, _ radius: Double) -> [Part] {
        [
            Part(button: .a, shape: .round(x: x, y: y + reach, radius: radius)),
            Part(button: .b, shape: .round(x: x + reach, y: y, radius: radius)),
            Part(button: .x, shape: .round(x: x - reach, y: y, radius: radius)),
            Part(button: .y, shape: .round(x: x, y: y - reach, radius: radius)),
        ]
    }

    private static func arms(_ x: Double, _ y: Double, _ arm: Double) -> [Part] {
        let half = arm * 0.46
        func bar(_ button: PadButton, _ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Part {
            Part(button: button, shape: .bar(SplitRect(x: x, y: y, width: width, height: height), corner: half * 0.45))
        }
        return [
            bar(.up, x - half, y - half - arm, half * 2, arm), bar(.down, x - half, y + half, half * 2, arm),
            bar(.left, x - half - arm, y - half, arm, half * 2), bar(.right, x + half, y - half, arm, half * 2),
        ]
    }

    private static func middle(_ x: Double, _ y: Double, _ reach: Double, _ radius: Double) -> [Part] {
        [
            Part(button: .options, shape: .round(x: x - reach, y: y, radius: radius)),
            Part(button: .menu, shape: .round(x: x + reach, y: y, radius: radius)),
            Part(button: .share, shape: .round(x: x, y: y + 0.045, radius: radius * 0.85)),
        ]
    }

    private static func head(_ button: PadButton, _ side: PadSide, _ x: Double, _ y: Double, _ radius: Double) -> Part {
        Part(button: button, shape: .round(x: x, y: y, radius: radius), stick: side)
    }

    /// The paddles, which are on the back, drawn under the pad where they can be seen.
    private static func paddles(_ inset: Double, _ y: Double) -> [Part] {
        let wide = 0.07, tall = 0.026
        func bar(_ button: PadButton, _ x: Double, _ y: Double) -> Part {
            Part(button: button, shape: .bar(SplitRect(x: x, y: y, width: wide, height: tall), corner: tall / 2))
        }
        let left = inset + 0.02, right = 1 - inset - 0.02 - wide
        return [bar(.p2, left, y), bar(.p1, right, y), bar(.p4, left + wide + 0.012, y), bar(.p3, right - wide - 0.012, y)]
    }

    /// The parts under the letters this pad prints, which stand the other way round on a Nintendo one.
    public func parts(for kind: PadKind) -> [Part] {
        guard kind == .nintendo else { return parts }
        let letters: [PadButton: PadButton] = [.a: .b, .b: .a, .x: .y, .y: .x]
        return parts.map { Part(button: letters[$0.button] ?? $0.button, shape: $0.shape, stick: $0.stick) }
    }
}
