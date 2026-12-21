import Foundation
import Testing

@testable import TailscodeCore

/// Scenery is the one part of a theme that means nothing, so what is held here is that it stays
/// that way: behind the words, still, in no signal's colour, and only where it can be drawn.
@Suite struct ThemeSceneryTests {
    private static let places: [AppTheme] = [.outerRim, .cloudNine]

    private static var skies: [(palette: Palette, scenery: Scenery)] {
        places.flatMap { [$0.dark, $0.light] }.compactMap { palette in
            palette.scenery.map { (palette, $0) }
        }
    }

    private static var fields: [StarField] { skies.compactMap(\.scenery.field) }

    @Test func theSkyIsTheSameSkyEveryTime() throws {
        for field in Self.fields {
            #expect(!field.layers.isEmpty)
            for layer in field.layers {
                let stars = field.stars(in: layer)
                #expect(stars == field.stars(in: layer))
                #expect(stars.count == layer.count)
                #expect(field.bitmap(layer) == field.bitmap(layer))
            }
        }
        let deepSpace = try #require(Scenery.deepSpace.field)
        let first = deepSpace.stars(in: deepSpace.layers[0])[0]
        #expect(Int(first.x * 1000) == 342_668 && Int(first.y * 1000) == 339_210)
    }

    @Test func everyStarIsInsideItsTile() {
        for field in Self.fields {
            for layer in field.layers {
                for star in field.stars(in: layer) {
                    #expect(star.x >= 0 && star.x < Double(layer.tile))
                    #expect(star.y >= 0 && star.y < Double(layer.tile))
                    #expect(layer.radius.contains(star.radius))
                    #expect(star.alpha <= Scenery.starAlphaCeiling)
                    #expect(field.tints(of: layer).contains(star.tint))
                }
            }
        }
    }

    /// Layers whose tiles shared a factor would line up again within a window's width, and the
    /// eye would find the repeat; so would two banks of cloud.
    @Test func theTilesShareNoFactor() {
        func common(_ one: Int, _ other: Int) -> Int { other == 0 ? one : common(other, one % other) }
        for (_, scenery) in Self.skies {
            let tiles = (scenery.field?.layers.map(\.tile) ?? [])
                + scenery.ground.compactMap { ridge -> Int? in
                    guard case .clouds(let bank) = ridge else { return nil }
                    return bank.tile
                }
            for (index, one) in tiles.enumerated() {
                for other in tiles.dropFirst(index + 1) {
                    #expect(common(one, other) == 1, "\(one) and \(other) repeat together")
                }
            }
        }
    }

    @Test func theSkyStaysBehindTheWords() {
        for (palette, scenery) in Self.skies {
            if let field = scenery.field {
                for layer in field.layers {
                    let picture = field.bitmap(layer)
                    #expect(picture.width == layer.tile && picture.height == layer.tile)
                    #expect(picture.rgba.count == layer.tile * layer.tile * 4)
                    #expect(picture.peakAlpha <= Scenery.starAlphaCeiling + 0.01)
                    #expect(picture.peakAlpha > 0.1, "a layer nobody can see is not a layer")
                    #expect(
                        picture.litShare <= Scenery.litShareCeiling,
                        "\(layer.tile): \(picture.litShare) of the tile is lit")
                }
            }
            for wash in scenery.washes where wash.reach > 0 {
                #expect((0...1).contains(wash.x) && (0...1).contains(wash.y))
                if palette.isDark { #expect(wash.alpha <= SkyWash.nightAlphaCeiling) }
            }
        }
    }

    /// A shape painted at twice the density is the same sky, laid at half the size.
    @Test func aShapedLayerIsPaintedAtTwiceTheDensity() throws {
        let field = try #require(Scenery.glitterNight.field)
        let hearts = try #require(field.layers.first { $0.glint == .heart })
        #expect(hearts.pictureScale == 2)
        #expect(field.layers.first { $0.glint == .disc }?.pictureScale == 1)
        let fine = field.bitmap(hearts, scale: 2)
        #expect(fine.width == hearts.tile * 2 && fine.height == hearts.tile * 2)
        let coarse = field.bitmap(hearts).litShare
        #expect(abs(fine.litShare - coarse) < coarse * 0.6 + 0.0001)
    }

    @Test func aStarOnTheEdgeIsDrawnOnBothSides() {
        var canvas = SceneryCanvas(side: 32)
        canvas.light(
            StarField.Star(x: 0.3, y: 16, radius: 1.4, alpha: 0.7, tint: "#ffffff"), halo: 0)
        let picture = canvas.bitmap
        #expect(picture.alpha(column: 0, row: 16) > 0)
        #expect(picture.alpha(column: 31, row: 16) > 0, "the far edge did not take the star's other half")
        #expect(picture.alpha(column: 16, row: 16) == 0)
    }

    /// Two stars on one pixel add their light, and the pixel stays their colour: only its
    /// opacity is held to the ceiling.
    @Test func starsThatOverlapKeepTheirColour() {
        var canvas = SceneryCanvas(side: 16)
        let star = StarField.Star(x: 8.5, y: 8.5, radius: 1.2, alpha: 0.7, tint: "#808080")
        canvas.light(star, halo: 0)
        canvas.light(star, halo: 0)
        let picture = canvas.bitmap
        let index = (8 * 16 + 8) * 4
        for channel in 0..<3 {
            #expect(abs(Int(picture.rgba[index + channel]) - 0x80) <= 1)
        }
        #expect(Double(picture.rgba[index + 3]) / 255 <= Scenery.starAlphaCeiling + 0.01)
        #expect(picture.rgba[index + 3] > 0)
    }

    /// A sparkle is four points with nothing between them, and a heart has its dip at the top
    /// and its point at the bottom: painted large, each is its own shape and not a blot.
    @Test func aGlintIsItsShape() {
        func painted(_ glint: Glint) -> SceneryBitmap {
            var canvas = SceneryCanvas(side: 64)
            canvas.light(
                StarField.Star(x: 32, y: 32, radius: 20, alpha: 0.7, tint: "#ffffff"), halo: 0,
                glint: glint)
            return canvas.bitmap
        }
        let disc = painted(.disc)
        let sparkle = painted(.sparkle)
        #expect(sparkle.alpha(column: 32, row: 14) > 0.5, "a sparkle's upper point")
        #expect(sparkle.alpha(column: 46, row: 32) > 0.5, "a sparkle's trailing point")
        #expect(sparkle.alpha(column: 44, row: 20) == 0, "a sparkle filled between its points")
        #expect(disc.alpha(column: 44, row: 20) > 0.5)
        #expect(sparkle.litShare < disc.litShare * 0.6)
        let heart = painted(.heart)
        #expect(heart.alpha(column: 32, row: 47) > 0.5, "a heart's point")
        #expect(heart.alpha(column: 32, row: 18) == 0, "a heart with no dip")
        #expect(heart.alpha(column: 22, row: 22) > 0.5 && heart.alpha(column: 42, row: 22) > 0.5)
        #expect(heart.alpha(column: 14, row: 46) == 0, "a heart with no point")
        for glint in Glint.allCases {
            #expect(glint.contains(x: 0, y: 0), "\(glint) is hollow")
            #expect(!glint.contains(x: 1.2, y: 1.2))
            #expect(glint.extent >= 0.99 && glint.extent < 1.2)
        }
    }

    /// A star in the accent would be saying that something is running.
    @Test func sceneryWearsNoSignal() {
        for (palette, scenery) in Self.skies {
            let published = palette.corrected()
            let signals = Set(
                [
                    palette.accent, palette.accentDim, palette.warn, palette.danger, palette.info,
                    palette.special, published.accent, published.accentDim, published.warn,
                    published.danger, published.info, published.special,
                ].map { $0.lowercased() })
            #expect(!scenery.colours.isEmpty)
            for colour in scenery.colours {
                #expect(Contrast.channels(colour) != nil, "\(colour) is not a colour")
                #expect(!signals.contains(colour.lowercased()), "\(colour) is a signal")
            }
        }
    }

    @Test func theBodiesStandOnTheHorizon() throws {
        for (palette, scenery) in Self.skies {
            for body in scenery.horizon {
                #expect(body.x - body.reach >= 0, "\(palette.name): a body cut by the bar's leading edge")
                #expect(body.rise > -body.radius, "a body wholly under the horizon is not drawn")
                #expect(body.radius > 0 && body.alpha > 0 && body.alpha <= 1)
            }
            let span = HorizonBody.span(of: scenery.horizon)
            #expect(span.upperBound - span.lowerBound < 160, "\(palette.name): too wide for a phone's title")
        }
        let suns = Scenery.twinSuns.horizon
        #expect(suns.count == 2)
        #expect(suns[0].radius > suns[1].radius)
        let bow = try #require(Scenery.candyFloss.horizon.first)
        guard case .bow(let bands, let band) = bow.form else {
            Issue.record("the day has no rainbow")
            return
        }
        #expect(Double(bands.count) * band < bow.radius, "a bow with no sky under it")
    }

    /// A moon is lit along its leading limb and in shadow across the rest, and nothing of it is
    /// painted below the horizon, which is the picture's own lower edge.
    @Test func aMoonIsACrescentStandingOnItsHorizon() throws {
        let moon = try #require(Scenery.glitterNight.horizon.first)
        let picture = try #require(moon.picture(scale: 2))
        #expect(picture.width == Int((2 * moon.reach * 2).rounded(.up)))
        #expect(picture.height == Int(((moon.rise + moon.reach) * 2).rounded(.up)))
        let centre = (column: Int(moon.reach * 2), row: Int(moon.reach * 2))
        let limb = picture.alpha(column: centre.column - Int(moon.radius * 1.6), row: centre.row)
        let shadow = picture.alpha(column: centre.column + Int(moon.radius * 0.8), row: centre.row)
        #expect(limb > 0.85, "the lit limb is \(limb)")
        #expect(shadow < 0.4 && shadow > 0.05, "the shadow is \(shadow)")
        #expect(picture.alpha(column: centre.column, row: 0) < 0.02, "the glow has an edge")
        #expect(HorizonBody.span(of: [moon]).lowerBound == moon.x - moon.reach)
        let sparkle = try #require(Scenery.glitterNight.horizon.dropFirst().first?.picture(scale: 2))
        #expect(sparkle.peakAlpha > 0.8)
        #expect(Scenery.twinSuns.horizon.allSatisfy { $0.picture(scale: 2) == nil })
    }

    /// A ridge is under the words that cross it, so it may only be a shade: both registers of
    /// text and every signal the transcript sets as words still read on the canvas it shades.
    /// The agents' own colours are not asked, because they name quota cards and never a line of
    /// a conversation.
    @Test func theGroundStaysUnderTheWords() {
        for (authored, scenery) in Self.skies where !scenery.ground.isEmpty {
            let palette = authored.corrected()
            let written: [(String, String, Double)] = [
                ("text", palette.text, Contrast.readable),
                ("textDim", palette.textDim, Contrast.secondary),
                ("accent", palette.accent, Contrast.readable),
                ("accentDim", palette.accentDim, Contrast.readable),
                ("warn", palette.warn, Contrast.readable),
                ("danger", palette.danger, Contrast.readable),
                ("info", palette.info, Contrast.readable),
                ("special", palette.special, Contrast.readable),
            ]
            for ridge in scenery.ground {
                #expect(ridge.alpha > 0 && ridge.alpha <= Ridge.alphaCeiling)
                let shade = Contrast.blend(palette.canvas, ridge.color, ridge.alpha) ?? palette.canvas
                for (slot, colour, needs) in written {
                    let ratio = Contrast.ratio(colour, on: shade) ?? 0
                    #expect(ratio >= needs, "\(palette.name): \(slot) reads at \(ratio) on the ground")
                }
            }
            if let far = scenery.ground.first, let near = scenery.ground.last,
                scenery.ground.count > 1
            {
                #expect(far.alpha < near.alpha, "\(palette.name): the far ridge is the fainter one")
            }
        }
        for dune in Scenery.twinSuns.ground {
            guard case .dune(let dune) = dune else { continue }
            #expect((0...1).contains(dune.x) && dune.reach > 0 && dune.height > 0)
        }
    }

    /// A bank of cloud runs under any width because its strip meets itself, and it stands on
    /// its base: never lower, never higher than its peak, its billows shouldered close enough
    /// that the base shows between them only as a notch.
    @Test func aCloudBankIsOneStripThatMeetsItself() throws {
        for (_, scenery) in Self.skies {
            for ridge in scenery.ground {
                guard case .clouds(let bank) = ridge else { continue }
                let puffs = bank.puffs
                #expect(puffs.count == bank.billows)
                #expect(abs(bank.top(at: 0, puffs: puffs) - bank.top(at: Double(bank.tile), puffs: puffs)) < 1e-9)
                var flat = 0.0
                var longest = 0.0
                for step in 0..<(bank.tile * 2) {
                    let top = bank.top(at: Double(step) / 2, puffs: puffs)
                    #expect(top >= bank.base && top <= bank.peak + 1e-9)
                    flat = top - bank.base < 1 ? flat + 0.5 : 0
                    longest = max(longest, flat)
                }
                #expect(longest < bank.radius.lowerBound * 0.5, "a gap of \(longest) points in the bank")
                let picture = try #require(bank.picture(scale: 2))
                #expect(picture.width == bank.tile * 2)
                #expect(picture.height >= Int(bank.peak * 2))
                var steepest = 0.0
                var seam = 0.0
                for row in 0..<picture.height {
                    for column in 1..<picture.width {
                        steepest = max(
                            steepest,
                            abs(picture.alpha(column: column, row: row) - picture.alpha(column: column - 1, row: row)))
                    }
                    seam = max(
                        seam,
                        abs(picture.alpha(column: 0, row: row) - picture.alpha(column: picture.width - 1, row: row)))
                }
                #expect(seam <= steepest + 0.01, "the strip's ends step \(seam) where it never steps more than \(steepest)")
                #expect(abs(bank.distance(x: 3, up: bank.base + 9, puffs: puffs) - bank.distance(x: 3 + Double(bank.tile), up: bank.base + 9, puffs: puffs)) < 1e-9)
                let floor = picture.alpha(column: picture.width / 2, row: picture.height - 1)
                #expect(abs(floor - bank.alpha) < 0.01, "the bank does not reach the canvas's edge")
                let ceiling = Ridge.crestAlpha + bank.alpha * (1 - Ridge.crestAlpha)
                #expect(picture.peakAlpha <= ceiling + 0.01)
            }
        }
    }

    /// Night is lit and day is ink: nothing glows at noon, and nothing casts a shadow in space.
    @Test func eachFaceIsItsOwnPlace() {
        #expect(AppTheme.outerRim.dark.scenery == .deepSpace)
        #expect(AppTheme.outerRim.light.scenery == .twinSuns)
        #expect(Scenery.deepSpace.bladeGlow > 0 && Scenery.deepSpace.castShadow == 0)
        #expect(Scenery.twinSuns.bladeGlow == 0 && Scenery.twinSuns.castShadow > 0)
        #expect(Scenery.deepSpace.projection?.pattern == .scanLines)
        #expect(Scenery.twinSuns.projection == nil)
        #expect(AppTheme.outerRim.dark.corrected().scenery == .deepSpace)

        #expect(AppTheme.cloudNine.dark.scenery == .glitterNight)
        #expect(AppTheme.cloudNine.light.scenery == .candyFloss)
        #expect(Scenery.glitterNight.bladeGlow > 0 && Scenery.candyFloss.bladeGlow == 0)
        #expect(Scenery.glitterNight.castShadow == 0 && Scenery.candyFloss.castShadow == 0)
        #expect(Scenery.glitterNight.field != nil && Scenery.candyFloss.field == nil)
        #expect(Scenery.glitterNight.projection?.pattern == .polkaDots)
        #expect(Scenery.candyFloss.projection?.pattern == .polkaDots)
        for scenery in [Scenery.glitterNight, .candyFloss] {
            #expect(!scenery.horizon.isEmpty && scenery.ground.count == 2)
        }
    }

    /// Pink is motion and cherry is failure, and a diff crosses the two: in both faces they sit
    /// well apart round the wheel, so `+` and `-` are never told apart by their signs alone.
    @Test func pinkMotionIsNotCherryFailure() throws {
        func hue(_ hex: String) throws -> Double {
            let rgb = try #require(Contrast.channels(hex))
            let high = max(rgb.red, rgb.green, rgb.blue)
            let low = min(rgb.red, rgb.green, rgb.blue)
            let span = high - low
            guard span > 0 else { return 0 }
            let raw: Double
            if high == rgb.red {
                raw = (rgb.green - rgb.blue) / span
            } else if high == rgb.green {
                raw = (rgb.blue - rgb.red) / span + 2
            } else {
                raw = (rgb.red - rgb.green) / span + 4
            }
            return (raw * 60 + 360).truncatingRemainder(dividingBy: 360)
        }
        for authored in [AppTheme.cloudNine.dark, AppTheme.cloudNine.light] {
            let palette = authored.corrected()
            let apart = abs(try hue(palette.accent) - hue(palette.danger))
            #expect(min(apart, 360 - apart) >= 35, "\(palette.name): \(apart)° apart")
        }
    }

    /// A theme with scenery is in the catalog every client reads, which is a promise that
    /// every client draws it; the capability registry is where a client that does not says so.
    @Test func theCatalogOffersItEverywhere() {
        #expect(AppTheme.all.contains(.outerRim) && AppTheme.all.contains(.cloudNine))
        #expect(AppTheme.named("outerrim") == .outerRim)
        #expect(AppTheme.named("cloudnine") == .cloudNine)
        #expect(
            AppTheme.all.filter { $0.dark.scenery != nil || $0.light.scenery != nil } == Self.places)
        #expect(ThemeReport.text().contains("moon, sparkle, sparkle on the horizon"))
        #expect(ThemeReport.text().contains("rainbow, heart on the horizon"))
    }
}
