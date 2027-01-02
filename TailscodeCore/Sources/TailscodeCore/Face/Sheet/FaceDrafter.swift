import Foundation

/// Lays every living face that changed out on one sheet, for a GPU to draw all of them in one go: what one of them
/// needs is drawn together with the same of every other, since no two of them touch, so a dozen faces take as many
/// steps as one. It knows no GPU and no screen, and belongs to the thread that drafts.
public final class FaceDrafter {
    private var frame = FaceSheetFrame()
    private var seated: [(sitter: FaceSitter, x: Float, y: Float)] = []

    /// How wide the sheet is unless a face is wider, and the room between two faces on it, in pixels.
    private static let wide = 1024, gutter = 2

    public init() {}

    /// Moves every face in `asks` on to its time, and answers what each does next beside a sheet with those that look
    /// any different, or nil where nobody does.
    public func draft(_ asks: [FaceAsk]) -> (answers: [FaceAnswer], sheet: FaceSheetFrame?) {
        frame.clear()
        seated.removeAll(keepingCapacity: true)
        var answers: [FaceAnswer] = [], x = 0, y = 0, row = 0
        answers.reserveCapacity(asks.count)
        for (index, ask) in asks.enumerated() {
            var motion = ask.motion
            let hero = ask.cast.crest?.hero
            let now = motion.frame(at: ask.time, pose: ask.pose, cast: ask.cast, dark: ask.dark) { ask.seat.stands($0, inCorner: $0 != hero) }
            let isDrawn = !now.evolving && ask.sitter.take(now, of: ask)
            if now.evolving { ask.sitter.forget() }
            answers.append(FaceAnswer(motion: motion, opacity: now.opacity, evolves: now.evolving, isDrawn: isDrawn))
            guard isDrawn else { continue }
            if x > 0, x + ask.seat.width > Self.wide { (x, y, row) = (0, y + row + Self.gutter, 0) }
            frame.cells.append(.init(face: index, x: x, y: y, width: ask.seat.width, height: ask.seat.height))
            seated.append((ask.sitter, Float(x), Float(y)))
            x += ask.seat.width + Self.gutter
            row = max(row, ask.seat.height)
            frame.width = max(frame.width, x)
            frame.height = max(frame.height, y + row)
        }
        guard !seated.isEmpty else { return (answers, nil) }
        draw()
        return (answers, frame)
    }

    /// Every layer of every face, from the flames behind it to the mark in its corner. The glow goes on last of what is
    /// behind, under all of it, because the rounds cut out of a face cut its flames and not its light.
    private func draw() {
        burn(\.behind)
        lay(\.flatHero)
        stand(\.hero)
        burn(\.bits)
        lay(\.beads, .lay)
        burn(\.front)
        cut()
        lay(\.glows, .under)
        lay(\.flatCorner)
        stand(\.corner)
    }

    private func burn(_ lights: KeyPath<FaceSitter, FaceSitter.Lights>) {
        let ranks = seated.reduce(0) { max($0, $1.sitter[keyPath: lights].ranks) }
        for rank in 0..<ranks {
            let start = frame.points.count, first = frame.indices.count
            for seat in seated {
                let own = seat.sitter[keyPath: lights], origin = SIMD2(seat.x, seat.y)
                for light in own.lights where light.rank == rank {
                    add(own.points[light.points], at: origin)
                    cover(from: light.low + origin, to: light.high + origin, ink: light.ink)
                }
            }
            step(.wind, from: start, to: frame.points.count)
            step(.paintCounted, from: first, to: frame.indices.count)
        }
    }

    private func add(_ points: ArraySlice<SIMD2<Float>>, at origin: SIMD2<Float>) {
        frame.points.reserveCapacity(frame.points.count + points.count)
        for point in points { frame.points.append(point + origin) }
    }

    /// A square all in one ink, for what was counted to be painted through.
    private func cover(from low: SIMD2<Float>, to high: SIMD2<Float>, ink: SIMD4<Float>) {
        square([low, SIMD2(high.x, low.y), SIMD2(low.x, high.y), high].map { FaceSheetCorner(at: $0, pin: SIMD2(), ink: ink, stuff: SIMD4()) }[...], at: SIMD2())
    }

    private func square(_ corners: ArraySlice<FaceSheetCorner>, at origin: SIMD2<Float>) {
        let base = UInt32(frame.corners.count)
        for var corner in corners {
            corner.at += origin
            frame.corners.append(corner)
        }
        for index in [0, 1, 2, 1, 3, 2] as [UInt32] { frame.indices.append(base + index) }
    }

    private func lay(_ squares: KeyPath<FaceSitter, [FaceSheetCorner]>, _ kind: FaceSheetStep.Kind) {
        let first = frame.indices.count
        for seat in seated {
            let own = seat.sitter[keyPath: squares]
            for start in stride(from: 0, to: own.count, by: 4) { square(own[start..<start + 4], at: SIMD2(seat.x, seat.y)) }
        }
        step(kind, from: first, to: frame.indices.count)
    }

    private func cut() {
        let first = frame.indices.count
        var round: [FaceSheetCorner] = []
        for seat in seated {
            for cut in [seat.sitter.seat.disc].compactMap({ $0 }) + seat.sitter.seat.notches {
                round.removeAll(keepingCapacity: true)
                FaceSitter.bead(at: SIMD2(Float(cut.x), Float(cut.y)), radius: Float(cut.radius), ink: SIMD4(0, 0, 0, 1), into: &round)
                square(round[...], at: SIMD2(seat.x, seat.y))
            }
        }
        step(.clear, from: first, to: frame.indices.count)
    }

    /// Everybody cut from one page together.
    private func stand(_ body: KeyPath<FaceSitter, FaceSitter.Body>) {
        var left = seated.indices.filter { seated[$0].sitter[keyPath: body].page != nil }
        while let next = left.first, let page = seated[next].sitter[keyPath: body].page {
            let first = frame.indices.count
            for index in left where seated[index].sitter[keyPath: body].page?.key == page.key {
                let own = seated[index].sitter[keyPath: body], base = UInt32(frame.corners.count), origin = SIMD2(seated[index].x, seated[index].y)
                for var corner in own.corners {
                    corner.at += origin
                    frame.corners.append(corner)
                }
                for index in own.indices { frame.indices.append(base + index) }
            }
            left.removeAll { seated[$0].sitter[keyPath: body].page?.key == page.key }
            let slot = frame.pages.firstIndex { $0.key == page.key } ?? frame.pages.count
            if slot == frame.pages.count { frame.pages.append(page) }
            step(.lay, from: first, to: frame.indices.count, page: slot)
        }
    }

    /// Whoever is drawn flat, one after another: there are few, and each is counted in steps of its own.
    private func lay(_ flat: KeyPath<FaceSitter, ColosseumOutliner>) {
        for seat in seated {
            let own = seat.sitter[keyPath: flat], origin = SIMD2(seat.x, seat.y)
            for fill in own.fills {
                guard let kind = ColosseumFill.Step(rawValue: fill.step) else { continue }
                let points = own.points[Int(fill.start)..<Int(fill.start + fill.count)]
                if let counts = kind.counting {
                    let start = frame.points.count
                    add(points, at: origin)
                    step(counts, from: start, to: frame.points.count)
                } else {
                    let first = frame.indices.count, ink = SIMD4(fill.color.0, fill.color.1, fill.color.2, fill.color.3)
                    for point in points {
                        frame.indices.append(UInt32(frame.corners.count))
                        frame.corners.append(FaceSheetCorner(at: point + origin, pin: SIMD2(), ink: ink, stuff: SIMD4()))
                    }
                    step(kind == .paintMarked ? .paintMarked : (kind == .paintCounted ? .paintCounted : .lay), from: first, to: frame.indices.count)
                }
            }
        }
    }

    private func step(_ kind: FaceSheetStep.Kind, from start: Int, to end: Int, page: Int = -1) {
        guard end > start else { return }
        frame.steps.append(FaceSheetStep(kind: kind, start: start, count: end - start, page: page))
    }
}

extension ColosseumFill.Step {
    /// What it is called on the sheet of faces where it only counts.
    fileprivate var counting: FaceSheetStep.Kind? {
        switch self {
        case .wind: return .wind
        case .flip: return .flip
        case .add: return .add
        case .cut: return .cut
        case .paintMarked, .paintCounted, .paint: return nil
        }
    }
}
