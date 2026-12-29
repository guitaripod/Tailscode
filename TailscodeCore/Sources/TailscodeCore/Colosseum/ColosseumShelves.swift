/// Places on one sheet: shelves of like heights, each filled from the left. A shelf left empty is any height again.
struct ColosseumShelves {
    private struct Shelf {
        var y: Int
        var height: Int
        var spans: [(x: Int, width: Int)] = []
    }

    let width: Int
    let height: Int
    private var shelves: [Shelf] = []

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    /// Where something `wide` by `high` goes, which is taken from then on; nil where there is no room for it.
    mutating func spot(_ wide: Int, _ high: Int) -> (x: Int, y: Int)? {
        var best: (shelf: Int, x: Int, waste: Int)?
        for (index, shelf) in shelves.enumerated() where shelf.height >= high {
            let waste = shelf.height - high
            guard waste <= max(6, high / 3), waste < best?.waste ?? .max, let x = gap(in: shelf, wide) else { continue }
            best = (index, x, waste)
        }
        if let best {
            insert(best.x, wide, shelf: best.shelf)
            return (best.x, shelves[best.shelf].y)
        }
        if let empty = shelves.indices.filter({ shelves[$0].spans.isEmpty && shelves[$0].height >= high })
            .min(by: { shelves[$0].height < shelves[$1].height })
        {
            let spare = shelves[empty].height - high
            if spare > 12 {
                shelves.insert(Shelf(y: shelves[empty].y + high, height: spare), at: empty + 1)
                shelves[empty].height = high
            }
            insert(0, wide, shelf: empty)
            return (0, shelves[empty].y)
        }
        let y = shelves.last.map { $0.y + $0.height } ?? 0
        guard y + high <= height else { return nil }
        shelves.append(Shelf(y: y, height: high, spans: [(0, wide)]))
        return (0, y)
    }

    private func gap(in shelf: Shelf, _ wide: Int) -> Int? {
        var x = 0
        for span in shelf.spans {
            if span.x - x >= wide { return x }
            x = span.x + span.width
        }
        return width - x >= wide ? x : nil
    }

    private mutating func insert(_ x: Int, _ wide: Int, shelf: Int) {
        let at = shelves[shelf].spans.firstIndex { $0.x > x } ?? shelves[shelf].spans.count
        shelves[shelf].spans.insert((x, wide), at: at)
    }

    /// What stood at a place has gone.
    mutating func release(x: Int, y: Int) {
        guard let index = shelves.firstIndex(where: { $0.y <= y && y < $0.y + $0.height }) else { return }
        shelves[index].spans.removeAll { $0.x == x }
        guard shelves[index].spans.isEmpty else { return }
        if index + 1 < shelves.count, shelves[index + 1].spans.isEmpty {
            shelves[index].height += shelves[index + 1].height
            shelves.remove(at: index + 1)
        }
        if index > 0, shelves[index - 1].spans.isEmpty {
            shelves[index - 1].height += shelves[index].height
            shelves.remove(at: index)
        }
    }
}
