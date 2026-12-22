import AppKit
import TailscodeCore

extension SelfTest {
    /// Core proves a sky as numbers; what this checks is the half Core cannot see, which is that
    /// the painter the Mac and the phone share turns those numbers into a picture: a sky that is
    /// a whole opaque ground and not one flat fill, stars lit on it, ground standing on its lower
    /// edge and nowhere above its peak, bodies that stand on their horizon with nothing of them
    /// below it, and each pattern a delegated card wears drawn as that pattern.
    static func checkScenery() throws -> Int {
        func expect(_ condition: Bool, _ label: String) throws {
            if !condition { throw SelfTestFailure(label) }
        }
        var checks = 0
        let places = AppTheme.all.filter { $0.dark.scenery != nil || $0.light.scenery != nil }
        try expect(places.count >= 2, "the catalog has \(places.count) places")
        for palette in places.flatMap({ [$0.dark.corrected(), $0.light.corrected()] }) {
            guard let scenery = palette.scenery else {
                throw SelfTestFailure("\(palette.name) reached AppKit without its scenery")
            }
            let side = 480
            let square = CGRect(x: 0, y: 0, width: side, height: side)
            let sky = try picture(side: side) { context in
                SceneryPainter.drawSky(scenery, canvas: palette.canvas, in: context, sky: square)
            }
            try expect(sky.allSatisfy { $0 >> 24 == 0xff }, "\(palette.name): its sky is not a whole ground")
            try expect(Set(sky).count > 12, "\(palette.name): its sky is one flat fill")
            if scenery.field != nil {
                let unlit = try picture(side: side) { context in
                    SceneryPainter.drawSky(
                        Scenery(
                            washes: scenery.washes, ground: scenery.ground,
                            bladeGlow: 0, castShadow: 0),
                        canvas: palette.canvas, in: context, sky: square)
                }
                let lit = zip(sky, unlit).filter { $0 != $1 }.count
                try expect(lit > 40, "\(palette.name): no star is lit on its sky")
            }
            if !scenery.ground.isEmpty {
                let bare = try picture(side: side) { context in
                    SceneryPainter.drawSky(
                        Scenery(field: scenery.field, washes: scenery.washes, bladeGlow: 0, castShadow: 0),
                        canvas: palette.canvas, in: context, sky: square)
                }
                let changed = zip(sky, bare).enumerated().filter { $0.element.0 != $0.element.1 }
                    .map { $0.offset / side }
                try expect(changed.count > side * 20, "\(palette.name): its ground is not drawn")
                let tallest = scenery.ground.map { ridge -> Double in
                    switch ridge {
                    case .dune(let dune): return dune.height
                    case .clouds(let bank): return bank.peak + Ridge.crestWidth
                    }
                }.max() ?? 0
                let highest = changed.min() ?? side
                try expect(
                    Double(side - highest) <= tallest + 2,
                    "\(palette.name): its ground stands \(side - highest) high, above its peak")
            }
            if !scenery.horizon.isEmpty {
                let horizon = 200
                let stood = try picture(side: side) { context in
                    SceneryPainter.drawHorizon(
                        scenery.horizon, in: context, horizon: CGFloat(horizon), leading: 120,
                        width: CGFloat(side))
                }
                let above = stood.prefix(horizon * side).contains { $0 >> 24 > 0x80 }
                let below = stood.dropFirst(horizon * side).contains { $0 >> 24 != 0 }
                try expect(above, "\(palette.name): what stands on its horizon is not drawn")
                try expect(!below, "\(palette.name): something is drawn under its horizon")
            }
            checks += 1
        }
        checks += try checkThemeShelves()
        let lines = try picture(side: 60) { context in
            SceneryPainter.drawProjection(
                Projection(.scanLines, share: 0.05), tone: SceneryPainter.color("#5fe08a"),
                in: context, rect: CGRect(x: 0, y: 0, width: 60, height: 60))
        }
        try expect(lines[30] >> 24 > lines[60 + 30] >> 24, "the scan lines are not lines")
        let dotted = Projection(.polkaDots, share: 0.07)
        let dots = try picture(side: 64) { context in
            SceneryPainter.drawProjection(
                dotted, tone: SceneryPainter.color("#74e6c3"), in: context,
                rect: CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        let quarter = Int(dotted.pitch / 4)
        let onDot = dots[(32 + quarter) * 64 + 40 + quarter] >> 24
        let betweenDots = dots[(32 + quarter) * 64 + 40 + quarter + Int(dotted.pitch / 2)] >> 24
        let nextRow = dots[(32 + quarter + Int(dotted.pitch / 2)) * 64 + 40 + quarter + Int(dotted.pitch / 2)] >> 24
        try expect(onDot > betweenDots, "the polka dots are not dots")
        try expect(nextRow > betweenDots, "the polka dots are not staggered")
        checks += 1
        return checks
    }

    /// The two places lead the theme pop-up under a heading of their own and every item names the
    /// theme it picks, and each preview is a picture that no other theme draws.
    private static func checkThemeShelves() throws -> Int {
        let items = PreferencesWindow.themeMenu().items
        let ids = items.compactMap { $0.representedObject as? String }
        guard ids == ["outerrim", "cloudnine", ThemeSelection.systemID] + AppTheme.palettes.map(\.id)
        else { throw SelfTestFailure("the theme pop-up lists \(ids)") }
        guard items.first?.isSectionHeader == true, items.filter(\.isSectionHeader).count == 2 else {
            throw SelfTestFailure("the theme pop-up does not set the two places apart")
        }
        let side = 176
        var drawn: Set<[UInt32]> = []
        for palette in AppTheme.places.flatMap({ [$0.dark.corrected(), $0.light.corrected()] }) {
            let preview = try picture(side: side) { context in
                ThemePreviewPainter.draw(
                    palette, in: context,
                    rect: CGRect(x: 0, y: 0, width: Double(side), height: ThemePreview.height))
            }
            guard Set(preview).count > 40 else {
                throw SelfTestFailure("\(palette.name): its preview is nearly blank")
            }
            drawn.insert(preview)
        }
        guard drawn.count == AppTheme.places.count * 2 else {
            throw SelfTestFailure("two previews are the same picture")
        }
        return 2 + drawn.count
    }

    /// A square drawn into with y running down, as the views that use the painter are, and
    /// handed back a pixel at a time, a row at a time from the top, alpha in the top byte.
    private static func picture(side: Int, draw: (CGContext) -> Void) throws -> [UInt32] {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw SelfTestFailure("no bitmap to draw a sky into") }
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: 1, y: -1)
        draw(context)
        guard let data = context.data else { throw SelfTestFailure("the sky's bitmap has no bytes") }
        let pixels = data.bindMemory(to: UInt32.self, capacity: side * side)
        return Array(UnsafeBufferPointer(start: pixels, count: side * side))
    }
}
