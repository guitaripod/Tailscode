import UIKit

/// Where the pieces of the face's panel stand: in one column under the face, or in two where the window is too short
/// for one, and in something that scrolls where even that is not enough.
struct FacePanelLayout: Equatable {
    /// The pieces' heights at the width they are given.
    struct Heights: Equatable {
        var turn: [CGFloat]
        var mind: CGFloat
        var quick: CGFloat
        var places: CGFloat
    }

    static let gap: CGFloat = 10
    static let margin: CGFloat = 16
    static let widest: CGFloat = 372
    /// The air between the face and the first piece.
    static let drop: CGFloat = 14

    /// The whole panel in the window.
    let frame: CGRect
    let turn: [CGRect]
    let mind: CGRect
    let quick: CGRect
    let places: CGRect
    let content: CGSize

    var scrolls: Bool { content.height > frame.height + 0.5 }

    /// Whether one column of `heights` has room under the face.
    static func isShort(_ heights: Heights, face: CGRect, in area: CGRect) -> Bool {
        let stacked = heights.turn + [heights.mind, heights.quick, heights.places]
        let tall = stacked.reduce(0, +) + gap * CGFloat(stacked.count - 1)
        return tall > area.maxY - top(under: face, in: area) && area.width >= 2 * 260 + 2 * margin + gap
    }

    /// How wide a column is in `area`.
    static func column(in area: CGRect, isShort: Bool) -> CGFloat {
        let room = area.width - 2 * margin
        return min(widest, isShort ? (room - gap) / 2 : room).rounded(.down)
    }

    init(heights: Heights, face: CGRect, in area: CGRect, isShort: Bool) {
        let column = Self.column(in: area, isShort: isShort)
        var turn: [CGRect] = []
        var y: CGFloat = 0
        for height in heights.turn {
            turn.append(CGRect(x: 0, y: y, width: column, height: height))
            y += height + Self.gap
        }
        self.turn = turn
        mind = CGRect(x: 0, y: y, width: column, height: heights.mind)
        let left = mind.maxY
        let x = isShort ? column + Self.gap : 0
        quick = CGRect(x: x, y: isShort ? 0 : left + Self.gap, width: column, height: heights.quick)
        places = CGRect(x: x, y: quick.maxY + Self.gap, width: column, height: heights.places)
        content = CGSize(width: x + column, height: max(left, places.maxY))
        let top = Self.top(under: face, in: area)
        let room = max(0, area.maxY - top)
        let furthest = area.maxX - Self.margin - content.width
        frame = CGRect(
            x: max(area.minX + Self.margin, min(furthest, face.midX - content.width / 2)).rounded(), y: top,
            width: content.width, height: min(room, content.height))
    }

    /// Under the face, or from the top of the window where the face stands too low for anything to hang from it.
    private static func top(under face: CGRect, in area: CGRect) -> CGFloat {
        let hung = max(area.minY, face.maxY + drop)
        return hung > area.midY ? area.minY : hung
    }
}
