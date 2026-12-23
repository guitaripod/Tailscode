import AppKit

/// The rows a text view has wrapped its words onto, for a caret that goes up and down by what the eye
/// sees and is drawn exactly where the text drew the character it stands on. Every place is counted
/// in the text's UTF-16 units.
@MainActor
struct DrawnRows {
    struct Row {
        /// What the row holds, the line break that ends it included.
        let range: NSRange
        /// Where its paragraph begins, which is what the line counts its own characters from.
        let paragraph: Int
        let line: NSTextLineFragment
        /// The row's corner in the text container.
        let origin: CGPoint

        /// How far across the container the character at `place` begins.
        func across(_ place: Int) -> CGFloat {
            origin.x + line.locationForCharacter(at: place - paragraph).x
        }

        /// The row's baseline in the text container.
        var baseline: CGFloat { origin.y + line.glyphOrigin.y }

        /// The character that stands at `x`, or the row's last one when it is shorter than that.
        func place(at x: CGFloat) -> Int {
            let first = range.location
            var last = NSMaxRange(range)
            while last > first, across(last - 1) > x { last -= 1 }
            return max(first, last - 1)
        }
    }

    let rows: [Row]

    /// Nothing for a view laid out by the older text system, which has no such rows to ask for.
    init?(_ view: NSTextView) {
        guard let layout = view.textLayoutManager, let content = layout.textContentManager else { return nil }
        var found: [Row] = []
        layout.enumerateTextLayoutFragments(from: layout.documentRange.location, options: [.ensuresLayout]) { fragment in
            let paragraph = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
            let corner = fragment.layoutFragmentFrame.origin
            for line in fragment.textLineFragments {
                let range = line.characterRange
                found.append(
                    Row(
                        range: NSRange(location: paragraph + range.location, length: range.length), paragraph: paragraph,
                        line: line,
                        origin: CGPoint(x: corner.x + line.typographicBounds.minX, y: corner.y + line.typographicBounds.minY)))
            }
            return true
        }
        rows = found
    }

    /// The row the character at `place` is on. A place where a row was wrapped is the next row's.
    func index(of place: Int) -> Int? {
        rows.lastIndex { $0.range.location <= place }
    }

    /// Where a caret at `place` lands some rows below, or above when `count` is negative, aiming for
    /// `aim` across the container, or for where it stands. Nothing when there is no such row.
    func step(from place: Int, by count: Int, aim: CGFloat?) -> (place: Int, aim: CGFloat)? {
        guard let here = index(of: place), rows.indices.contains(here + count) else { return nil }
        let across = aim ?? rows[here].across(place)
        return (rows[here + count].place(at: across + 0.5), across)
    }
}
