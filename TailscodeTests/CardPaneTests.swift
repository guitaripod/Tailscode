import CodingAgentKit
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// A card's glass is pictures, so what holds it to the real thing is held here: the pictures are what
/// the shapes they stand for would have drawn, a tall card is the same picture in pieces, and a card
/// is as tall as its words without anything being laid out.
@MainActor
struct CardPaneTests {
    private struct Pixels {
        let width: Int
        let height: Int
        let bytes: [UInt8]

        init(_ image: CGImage) throws {
            width = image.width
            height = image.height
            var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try #require(
                CGContext(
                    data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            self.bytes = bytes
        }

        /// The furthest any channel of the rows from `first` on is from the other picture's rows.
        func furthest(from other: Pixels, startingAt first: Int = 0, rows: Int? = nil) -> Int {
            let start = first * width * 4
            let count = (rows ?? other.height) * width * 4
            return (0..<count).reduce(0) { max($0, abs(Int(bytes[start + $1]) - Int(other.bytes[$1]))) }
        }
    }

    private static let dotted = Projection(.polkaDots, share: 0.07)
    private static let lined = Projection(.scanLines, share: 0.05)
    private static let mint = UIColor(red: 0.45, green: 0.9, blue: 0.76, alpha: 1)

    private func traits(
        _ theme: String, dark: Bool = true, scale: CGFloat = 2, contrast: UIAccessibilityContrast = .normal
    ) -> UITraitCollection {
        UITraitCollection {
            $0[ThemeIdentityTrait.self] = theme
            $0.userInterfaceStyle = dark ? .dark : .light
            $0.displayScale = scale
            $0.accessibilityContrast = contrast
        }
    }

    private func picture(_ size: CGSize, scale: CGFloat, _ draw: (CGContext) -> Void) throws -> Pixels {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }
        return try Pixels(#require(image.cgImage))
    }

    @Test(
        "The dots laid as one tile over and over are the dots, from the top down as here and from the foot up as on a Mac",
        arguments: [1.0, 2.0, 3.0], [false, true])
    func tiledDotsAreTheDots(scale: CGFloat, fromTheFoot: Bool) throws {
        let size = CGSize(width: 300, height: 90)
        func stand(_ context: CGContext) {
            guard fromTheFoot else { return }
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        let tiled = try picture(size, scale: scale) {
            stand($0)
            SceneryPainter.drawPattern(
                of: Self.dotted, tone: Self.mint.cgColor, in: $0, rect: CGRect(origin: .zero, size: size))
        }
        let shapes = try picture(size, scale: scale) { context in
            stand(context)
            context.setFillColor(Self.mint.withAlphaComponent(Self.dotted.share).cgColor)
            for row in 0..<Int(size.height / 4) + 1 {
                for column in 0..<Int(size.width / 8) + 1 {
                    let centre = CGPoint(
                        x: 2 + CGFloat(column) * 8 + (row % 2 == 0 ? 0 : 4), y: 2 + CGFloat(row) * 4)
                    let radius = CGFloat(Projection.dotRadius)
                    context.addEllipse(
                        in: CGRect(
                            x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
                }
            }
            context.fillPath()
        }
        #expect(tiled.bytes.contains { $0 > 0 })
        #expect(tiled.furthest(from: shapes) <= 1)
    }

    @Test("A tall card's pieces are the one picture it would have been", arguments: ["cloudnine", "outerrim"])
    func piecesAreTheWhole(theme: String) throws {
        let dress = CardDress(tone: Self.mint, rail: 3, isDelegated: true, traits: traits(theme))
        let width: CGFloat = 320
        for height in [CGFloat(257), 300, 401, 640] {
            let whole = try Pixels(
                #require(CardDressPainter.paint(dress, cut: .whole(CGSize(width: width, height: height)), scale: 2)))
            let made = CardDress.runs(in: height)
            let run = CardDress.Cut.runHeight
            #expect(run * CGFloat(made.count + 1) + made.foot == height)
            var cuts: [(CGFloat, CardDress.Cut)] = [(0, .head(width: width))]
            cuts += (0..<made.count).map { (run * CGFloat($0 + 1), .run(width: width)) }
            cuts.append((height - made.foot, .foot(CGSize(width: width, height: made.foot))))
            for (top, cut) in cuts {
                let piece = try Pixels(#require(CardDressPainter.paint(dress, cut: cut, scale: 2)))
                #expect(whole.furthest(from: piece, startingAt: Int(top * 2)) <= 2, "\(cut) of \(height)")
            }
        }
    }

    @Test("Only a card the same all the way across is one small picture stretched")
    func stretchesOnlyWhatIsEven() {
        func dress(_ theme: String, _ contrast: UIAccessibilityContrast) -> CardDress {
            CardDress(tone: Self.mint, rail: 3, isDelegated: true, traits: traits(theme, contrast: contrast))
        }
        let plain = dress("nord", .high)
        let lit = dress("nord", .normal)
        let dotted = dress("cloudnine", .high)
        let card = CGSize(width: 340, height: 96)
        #expect(plain.pattern == nil && plain.rim == nil && dotted.pattern == .polkaDots)
        #expect(plain.cut(for: CGSize(width: 340, height: 5_000)) == .stretched)
        #expect(plain.cut(for: CGSize(width: 340, height: 40)) == .whole(CGSize(width: 340, height: 40)))
        #expect(lit.cut(for: card) == (lit.rim == nil ? .stretched : .whole(card)))
        #expect(dotted.cut(for: card) == .whole(card))
        #expect(dotted.cut(for: CGSize(width: 340, height: 900)) == nil)
    }

    @Test("The light along an edge fades toward the corners and keeps the colour it lies on")
    @available(iOS 26.0, *)
    func edgesAreLit() throws {
        let dress = CardDress(tone: Self.mint, rail: 0, isDelegated: false, traits: traits("gruvbox", dark: false))
        let glint = try #require(dress.glint).bytes
        #expect(glint >> 8 & 0xFF < 0xF0, "a light over a yellow pane is yellow")
        let size = CGSize(width: 340, height: 96)
        let card = try Pixels(#require(CardDressPainter.paint(dress, cut: .whole(size), scale: 2)))
        func light(_ x: Int, _ y: Int) -> Int { Int(card.bytes[(y * card.width + x) * 4 + 3]) }
        #expect(light(340, 1) > light(60, 1) && light(60, 1) > light(60, 6))
        #expect(light(340, 1) == light(340, card.height - 2))
        #expect(abs(light(60, 1) - light(card.width - 61, 1)) <= 1)
        let line = CGSize(width: 340, height: 60)
        let even = try Pixels(#require(CardDressPainter.paint(dress, cut: .whole(line), scale: 2)))
        #expect(even.bytes[(even.width + 340) * 4 + 3] == even.bytes[(even.width + 60) * 4 + 3])
    }

    @Test("The shade under a card's top and down its sides never falls on one place twice")
    @available(iOS 26.0, *)
    func shadeIsMitred() throws {
        let dress = CardDress(tone: Self.mint, rail: 0, isDelegated: false, traits: traits("system", dark: false))
        let size = CGSize(width: 340, height: 96)
        let card = try Pixels(#require(CardDressPainter.paint(dress, cut: .whole(size), scale: 2)))
        let darkest = Int((GlassRim.shade.max() ?? 0) * 255 + 1)
        let inside = (16..<card.height - 12).flatMap { y in (0..<card.width).map { (y * card.width + $0) * 4 + 3 } }
        #expect(inside.allSatisfy { Int(card.bytes[$0]) <= darkest })
        #expect(card.bytes[(96 * card.width + 4) * 4 + 3] > 0 && card.bytes[(96 * card.width + 340) * 4 + 3] == 0)
    }

    @Test("A dress is the same dress however its colour is said, and another for another edge")
    func dressesAreShared() {
        let traits = traits("cloudnine")
        let first = CardDress(tone: Theme.Color.accent, rail: 3, isDelegated: true, traits: traits)
        let again = CardDress(
            tone: Theme.Color.accent.resolvedColor(with: traits), rail: 3, isDelegated: true, traits: traits)
        let failed = CardDress(tone: Theme.Color.danger, rail: 3, isDelegated: true, traits: traits)
        #expect(first == again)
        #expect(first != failed)
    }

    @Test("A blur keeps the light it was given and an even ground even")
    func blurKeepsLight() {
        let width = 64
        let height = 48
        var plane = [Float](repeating: 0, count: width * height)
        plane[24 * width + 32] = 1_000
        let blurred = SkyFrostPainter.blur(plane, width: width, height: height, radius: 3)
        #expect(abs(blurred.reduce(0, +) - 1_000) < 1)
        #expect(blurred[24 * width + 32] == blurred.max())
        #expect(abs(blurred[24 * width + 28] - blurred[20 * width + 32]) < 0.01)
        let even = SkyFrostPainter.blur(
            [Float](repeating: 40, count: width * height), width: width, height: height, radius: 9)
        #expect(even.allSatisfy { abs($0 - 40) < 0.01 })
    }

    @Test("The frosted sky is the canvas through glass where the sky is empty", arguments: [true, false])
    func frostIsTonedCanvas(dark: Bool) throws {
        let traits = traits("outerrim", dark: dark)
        let palette = try #require(traits.palette)
        let bare = Scenery(bladeGlow: 0, castShadow: 0)
        let tone = GlassTone.regular(dark: dark)
        let frost = try Pixels(
            #require(
                SkyFrostPainter.paint(
                    bare, canvas: palette.canvas, size: CGSize(width: 120, height: 80), tone: tone)))
        let flat = CardDress.Ink(
            tone.color(over: Theme.Color.background.resolvedColor(with: traits))).bytes
        for (channel, shift) in [(0, 24), (1, 16), (2, 8)] {
            let level = Int(flat >> UInt32(shift) & 0xFF)
            #expect(abs(Int(frost.bytes[(20 * frost.width + 30) * 4 + channel]) - level) <= 2)
        }
    }

    @Test("A light pink keeps the red that sRGB has no number for")
    func frostIsWide() throws {
        let frost = try #require(
            SkyFrostPainter.paint(
                Scenery(bladeGlow: 0, castShadow: 0), canvas: "#fde0ec", size: CGSize(width: 40, height: 40),
                tone: GlassTone(
                    lift: 95.4, slope: 0.75019, bend: -0.00052, chroma: 1.168, tightShare: 0.3, tightRadius: 4,
                    wideRadius: 19.5)))
        #expect(frost.colorSpace?.name == CGColorSpace.displayP3)
        let data = try #require(frost.dataProvider?.data as Data?)
        let red = Int(data[frost.bytesPerRow * 10 + 10 * 4 + 2])
        let wide = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let reddest = CGColor(srgbRed: 1, green: 0.92, blue: 0.96, alpha: 1)
            .converted(to: wide, intent: .defaultIntent, options: nil)
        let reach = try #require(reddest?.components?.first)
        #expect(red > Int(reach * 255) + 1)
    }

    private func card(
        title: String = "Translate onboarding: Danish", type: String? = "bulk", summary: String? = nil,
        active: Bool = false
    ) -> SubagentCard {
        SubagentCard(
            agentID: "a", title: title, agentType: type, isActive: active, isCompleted: !active,
            updatedAt: Date().addingTimeInterval(-7_200), expanded: false, isLoading: false, steps: [],
            report: nil, spawnSummary: summary)
    }

    private func height(of card: SubagentCard, width: CGFloat = 393, gap: CGFloat = 0) -> CGFloat {
        let cell = SubagentCardCell(frame: CGRect(x: 0, y: 0, width: width, height: 100))
        cell.configure(card, onToggle: {})
        cell.gapAbove = gap
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
        attributes.size = CGSize(width: width, height: 44)
        return cell.preferredLayoutAttributesFitting(attributes).size.height
    }

    @Test("A folded card grows by its words and by the air above it")
    func foldedHeights() {
        let long = String(repeating: "Translate the whole catalog ", count: 3)
        let bare = height(of: card())
        #expect(height(of: card(title: long)) > bare + 10)
        #expect(height(of: card(summary: "Done.")) > bare + 10)
        #expect(height(of: card(summary: long + long)) > height(of: card(summary: "Done.")) + 10)
        #expect(height(of: card(), gap: 9) == bare + 9)
        #expect(height(of: card(title: long), width: 900) == height(of: card(), width: 900))
    }

    @Test("Everything on a folded card stands inside it, either way it is read", arguments: [false, true])
    func wordsStandInside(turned: Bool) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 600))
        window.traitOverrides.layoutDirection = turned ? .rightToLeft : .leftToRight
        let cell = SubagentCardCell(frame: CGRect(x: 0, y: 0, width: 393, height: 100))
        window.addSubview(cell)
        window.isHidden = false
        defer { window.isHidden = true }
        let busy = card(
            title: String(repeating: "Translate ", count: 20), type: "general-purpose-translator",
            summary: String(repeating: "Everything came back. ", count: 30), active: true)
        cell.configure(busy, onToggle: {})
        cell.frame.size.height = height(of: busy)
        cell.layoutIfNeeded()
        let words = labels(in: cell).filter { $0.text?.isEmpty == false }
        #expect(words.count == 4)
        for label in words {
            let frame = label.convert(label.bounds, to: cell)
            #expect(frame.width > 0 && frame.height > 0, "\(label.text ?? "") has no room")
            #expect(cell.bounds.contains(frame), "\(label.text ?? "") at \(frame)")
        }
        let title = words[0].convert(words[0].bounds, to: cell)
        #expect(turned ? title.maxX > 393 - 90 : title.minX < 90)
    }

    private func labels(in view: UIView) -> [UILabel] {
        ((view as? UILabel).map { [$0] } ?? []) + view.subviews.flatMap(labels)
    }

    @Test("A report opens as one run of words and only its start is read")
    func reportOpensOnOneLine() {
        #expect(SubagentCard.opening(of: "\n\n ## Done\n\n  All  214\tkeys. \n") == "## Done All 214 keys.")
        let long = SubagentCard.opening(of: String(repeating: "word \n", count: 40_000))
        #expect(long.hasPrefix("word word word"))
        #expect(long.count < 900)
        #expect(SubagentCard.opening(of: " \n ") == "")
    }
}
