import Foundation

/// How a button is drawn beside words, the way its own pad prints it.
public enum PadGlyph: Equatable, Hashable, Sendable {
    public enum Shape: String, Sendable {
        case cross, circle, square, triangle
    }

    public enum Mark: String, Sendable {
        case lines, squares, plus, minus, share
    }

    /// A letter in a round button.
    case letter(String)
    /// One of the four a PlayStation pad prints in place of letters.
    case shape(Shape)
    /// A button on the shoulder, and a trigger under it.
    case shoulder(String)
    case trigger(String)
    /// A stick pressed in, and which one.
    case stick(String)
    /// The cross, with the arm that is meant.
    case arm(PadDirection)
    case mark(Mark)
    case paddle(String)

    public static func of(_ button: PadButton, on kind: PadKind) -> PadGlyph {
        switch button {
        case .a, .b, .x, .y: return kind == .playStation ? .shape(shapes[button] ?? .cross) : .letter(kind.name(of: button))
        case .up, .down, .left, .right: return .arm(button.direction ?? .up)
        case .l1, .r1: return .shoulder(kind.name(of: button))
        case .l2, .r2: return .trigger(kind.name(of: button))
        case .l3: return .stick("L")
        case .r3: return .stick("R")
        case .menu: return .mark(kind == .nintendo ? .plus : .lines)
        case .options: return .mark(kind == .nintendo ? .minus : kind == .playStation ? .share : .squares)
        case .share: return .mark(.share)
        case .p1, .p2, .p3, .p4: return .paddle(kind.name(of: button))
        }
    }

    private static let shapes: [PadButton: Shape] = [.a: .cross, .b: .circle, .x: .square, .y: .triangle]

    /// The glyph as text, for a surface that draws buttons out of type.
    public var text: String {
        switch self {
        case .letter(let letter), .shoulder(let letter), .trigger(let letter), .paddle(let letter): return letter
        case .stick(let side): return side
        case .shape(.cross): return "✕"
        case .shape(.circle): return "○"
        case .shape(.square): return "□"
        case .shape(.triangle): return "△"
        case .arm(.up): return "▲"
        case .arm(.down): return "▼"
        case .arm(.left): return "◀"
        case .arm(.right): return "▶"
        case .mark(.lines): return "≡"
        case .mark(.squares): return "⧉"
        case .mark(.plus): return "+"
        case .mark(.minus): return "−"
        case .mark(.share): return "⇪"
        }
    }

    /// Whether it is drawn round, and not as the long shape of a shoulder.
    public var isRound: Bool {
        switch self {
        case .shoulder, .trigger, .paddle: return false
        default: return true
        }
    }

    /// The names Apple's symbols have for it, the best first, for a pad that names none itself.
    public var symbols: [String] {
        switch self {
        case .letter(let letter): return ["\(letter.lowercased()).circle.fill"]
        case .shape(.cross): return ["xmark.circle.fill"]
        case .shape(.circle): return ["circle.circle.fill", "circle.circle"]
        case .shape(.square): return ["square.circle.fill"]
        case .shape(.triangle): return ["triangle.circle.fill"]
        case .shoulder(let name):
            return ["\(name.lowercased()).button.roundedbottom.horizontal.fill", "\(name.lowercased()).rectangle.roundedbottom.fill"]
        case .trigger(let name):
            return ["\(name.lowercased()).button.roundedtop.horizontal.fill", "\(name.lowercased()).rectangle.roundedtop.fill"]
        case .stick(let side): return ["\(side.lowercased()).joystick.press.down.fill", "\(side.lowercased()).joystick.fill"]
        case .arm(let way): return ["dpad.\(way.rawValue).filled", "dpad.\(way.rawValue).fill", "dpad.fill"]
        case .mark(.lines): return ["line.3.horizontal.circle.fill"]
        case .mark(.squares): return ["rectangle.on.rectangle.circle.fill", "square.on.square"]
        case .mark(.plus): return ["plus.circle.fill"]
        case .mark(.minus): return ["minus.circle.fill"]
        case .mark(.share): return ["square.and.arrow.up.circle.fill", "square.and.arrow.up"]
        case .paddle(let name): return ["\(name.lowercased()).button.horizontal.fill"]
        }
    }
}
