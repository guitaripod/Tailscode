import AppKit
import CodingAgentKit
import TailscodeCore

extension TranscriptViewController {
    /// The messages and the code in sight, each as something to press. A pointer gets what can be done to
    /// one by resting on it; a hand on the keys gets letters at the corner where that would show.
    func messagesInSight(in window: NSWindow) -> [KeyTarget] {
        guard !placeholderShown, view.window === window, !view.isHiddenOrHasHiddenAncestor, hoverBar.blocked?() != true,
            let sight = pageInSight, let first = rowNearest(sight.minY + 1, below: true),
            let last = rowNearest(sight.maxY - 1, below: false), first <= last
        else { return [] }
        var found: [KeyTarget] = []
        var taken: Set<String> = []
        for index in first...last {
            let frame = rowViews[index].convert(rowViews[index].bounds, to: canvas)
            let middle = NSPoint(x: frame.midX, y: min(max(frame.midY, sight.minY + 1), sight.maxY - 1))
            if let code = codeTarget(at: middle), let corner = corner(of: code.block, in: sight, inset: 4) {
                found.append(
                    target(at: corner, called: Localized.text("Copy code")) { $0.hoverBar.copyCode(code.body) })
            }
            guard let message = messageTarget(at: middle), taken.insert(message.messageID).inserted,
                let corner = corner(of: message.block, in: sight, inset: 0)
            else { continue }
            found.append(
                target(at: corner, called: message.messageID) { pane in
                    pane.hoverBar.menu(for: message)?.popUp(
                        positioning: nil, at: NSPoint(x: corner.minX, y: corner.maxY + 4), in: pane.canvas)
                })
        }
        return found
    }

    private func target(
        at corner: NSRect, called name: String, run: @escaping @MainActor (TranscriptViewController) -> Void
    ) -> KeyTarget {
        var target = KeyTarget(
            view: canvas, deed: .run { [weak self] in self.map(run) }, frame: canvas.convert(corner, to: nil),
            spot: NSPoint(x: corner.midX, y: corner.midY), turn: .detail)
        target.called = name
        return target
    }

    /// What of the page is in sight, clear of the bar over it.
    private var pageInSight: NSRect? {
        let clip = scrollView.contentView
        let insets = scrollView.contentInsets
        let seen = NSRect(
            x: clip.bounds.minX, y: clip.bounds.minY + insets.top, width: clip.bounds.width,
            height: clip.bounds.height - insets.top - insets.bottom)
        return seen.height > 0 ? canvas.convert(seen, from: clip) : nil
    }

    /// The row standing at a height of the page, or the next one on that side of a gap between two.
    private func rowNearest(_ height: CGFloat, below: Bool) -> Int? {
        for step in 0..<12 {
            if let row = rowIndex(atCanvasY: height + CGFloat(step) * (below ? 8 : -8)) { return row }
        }
        return below ? 0 : min(rowViews.count, renderedRows.count) - 1
    }

    /// The top trailing corner of what of a block is in sight, where its verbs would show.
    private func corner(of block: NSRect, in sight: NSRect, inset: CGFloat) -> NSRect? {
        let seen = block.intersection(sight)
        guard seen.height >= 14, seen.width >= 40 else { return nil }
        let side = min(22, seen.height)
        return NSRect(x: seen.maxX - side - inset, y: seen.minY + inset, width: side, height: side)
    }
}
