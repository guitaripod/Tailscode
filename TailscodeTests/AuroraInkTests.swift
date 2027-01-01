import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

@MainActor
struct AuroraInkTests {
    /// `CALayer.render(in:)` reads each layer's own contents and never what a Metal layer presented, so a
    /// chat photographed that way under Metal Chat had empty bubbles; the terminal's way back is
    /// photographed so. `AuroraInkView.lendingWords` has the text views paint their own words for it.
    @Test func aPictureDrawnFromTheLayersKeepsMetalChatsWords() async throws {
        try #require(AuroraInkView.isAvailable)
        let stage = try await Stage(
            NSAttributedString(
                string: "Written by the GPU",
                attributes: [.font: UIFont.systemFont(ofSize: 36, weight: .bold), .foregroundColor: UIColor.white]))
        defer { stage.close() }

        let bare = Self.inkedPixels(stage.host.view)
        let lent = AuroraInkView.lendingWords(under: stage.host.view) { Self.inkedPixels(stage.host.view) }
        CATransaction.flush()
        let after = Self.inkedPixels(stage.host.view)

        #expect(lent > 500)
        #expect(bare < lent / 10)
        #expect(after < lent / 10)
        #expect(stage.text.ink?.isEngaged == true)
    }

    /// Clean's mark ends every tidied answer. An attachment the GPU could not draw handed the whole
    /// answer back to the text system, and once it could, the glyph check passed over every
    /// attachment, the mark and a rule between sections alike, because the text system never shows an
    /// attachment's glyph as a glyph.
    @Test func anAnswerWithARuleAndCleansMarkIsDrawnWholeByTheGPU() async throws {
        try #require(AuroraInkView.isAvailable)
        let font = UIFont.systemFont(ofSize: 28)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
        let words = NSMutableAttributedString(string: "Above the rule\n", attributes: attributes)
        words.append(
            NSAttributedString(
                attachment: HairlineAttachment(font: font),
                attributes: [.font: font, .foregroundColor: UIColor(red: 0, green: 1, blue: 0, alpha: 1)]))
        words.append(NSAttributedString(string: "\nEnds in its mark.\u{00A0}", attributes: attributes))
        let tint = UIColor(red: 0.6, green: 0.2, blue: 1, alpha: 1)
        let image = try #require(
            UIImage(systemName: "arrow.up.right.circle.fill", withConfiguration: UIImage.SymbolConfiguration(font: font))?
                .withTintColor(tint, renderingMode: .alwaysOriginal))
        let mark = CleanMarkAttachment(
            image: image, tint: tint, address: try #require(URL(string: "tailscode://clean")),
            symbol: "arrow.up.right.circle.fill", summary: "")
        mark.bounds = CGRect(origin: CGPoint(x: 0, y: (font.capHeight - image.size.height) / 2), size: image.size)
        let glyph = NSMutableAttributedString(attachment: mark)
        glyph.addAttributes(attributes, range: NSRange(location: 0, length: glyph.length))
        words.append(glyph)

        let stage = try await Stage(words, height: 200)
        defer { stage.close() }
        let screen = Self.screenPixels(stage.window)

        #expect(stage.text.ink?.isEngaged == true)
        #expect(screen.count { $0.g > 200 && $0.r < 60 && $0.b < 60 } > 200)
        #expect(screen.count { $0.b > 200 && $0.r > 100 && $0.g < 120 } > 200)
    }

    /// A row whose width changed, as every row's does when the phone turns, kept its tiles at the
    /// old width: each layer and its drawable stayed as wide as before while the words were placed
    /// for the new width, so a prompt came back stretched sideways and cut off at the bubble's edge.
    /// Only words that keep their line count show it: a row that rewraps changes height, which did
    /// place its tiles again.
    @Test func aRowThatChangesWidthResizesEveryTile() async throws {
        try #require(AuroraInkView.isAvailable)
        let stage = try await Stage(
            NSAttributedString(
                string: "latest feature additions",
                attributes: [.font: UIFont.systemFont(ofSize: 22), .foregroundColor: UIColor.white]),
            height: 200)
        defer { stage.close() }
        stage.text.frame.size.width = 220
        stage.window.layoutIfNeeded()
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(200))

        let ink = try #require(stage.text.ink)
        let tiles = (ink.layer.sublayers ?? []).compactMap { $0 as? CAMetalLayer }
        let scale = ink.traitCollection.displayScale
        #expect(!tiles.isEmpty)
        for tile in tiles {
            #expect(abs(tile.frame.width - ink.bounds.width) < 1)
            #expect(abs(tile.drawableSize.width - (ink.bounds.width * scale).rounded(.up)) < 1)
        }
    }

    /// A list keeps a row it has put aside where it last stood, and a row that stands more than a
    /// screen from the window lets go of its tiles. Given back for the same words, nothing about it
    /// changed but where it stands, so nothing laid it out again and a prompt sat empty until the
    /// next scroll or until the chat was opened again.
    @Test func aRowPutAsideAndGivenBackWithTheSameWordsIsDrawnAgain() async throws {
        try #require(AuroraInkView.isAvailable)
        let kept = StreamRendererSetting.choice
        StreamRendererSetting.set(.aurora)
        defer { StreamRendererSetting.set(kept) }
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 360, height: 300)
        window.windowLevel = .alert + 1
        let list = UIScrollView(frame: window.bounds)
        list.contentSize = CGSize(width: 360, height: 10000)
        window.addSubview(list)
        window.isHidden = false
        defer { window.isHidden = true }
        let cell = TextBubbleCell(frame: CGRect(x: 0, y: 20, width: 360, height: 80))
        list.addSubview(cell)
        let words = "hows it going"
        cell.configure(text: words, role: .user, reasoning: false)
        try await Self.settle(window)
        let ink = try #require(cell.textView.ink)
        #expect(ink.isEngaged)
        #expect(Self.shownTiles(ink) > 0)

        cell.isHidden = true
        list.contentOffset.y = 4000
        try await Self.settle(window)
        #expect(Self.shownTiles(ink) == 0)

        cell.frame.origin.y = 4020
        cell.configure(text: words, role: .user, reasoning: false)
        cell.isHidden = false
        try await Self.settle(window)
        #expect(Self.shownTiles(ink) > 0)
    }

    /// A prompt is sent into a row the list is reusing, and the list scrolls before the row is laid
    /// out: the tile was drawn with no words and then, before that picture was committed, with them,
    /// and the screen never showed the second one. On an iPad mini five to seven prompts in eight
    /// stayed an empty bubble; a simulator shows them all, so this proves the fix only on a device.
    @Test(arguments: [true, false]) func aPromptDrawnTwiceBeforeACommitShowsItsWords(_ scrolls: Bool) async throws {
        try #require(AuroraInkView.isAvailable)
        let kept = StreamRendererSetting.choice
        StreamRendererSetting.set(.aurora)
        defer { StreamRendererSetting.set(kept) }
        let (window, list) = try Self.listWindow()
        defer { window.isHidden = true }

        for round in 0..<6 {
            let cell = TextBubbleCell(frame: CGRect(x: 0, y: 200, width: 360, height: 40))
            list.addSubview(cell)
            try await Self.putAside(cell, in: window)

            cell.prepareForReuse()
            if scrolls {
                cell.configure(text: "hows it going", role: .user, reasoning: false)
                cell.isHidden = false
                list.contentOffset.y += 1
            } else {
                cell.configure(text: ".", role: .user, reasoning: false)
                cell.isHidden = false
                cell.layoutIfNeeded()
                cell.configure(text: "hows it going", role: .user, reasoning: false)
            }
            cell.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(300))

            let words = cell.textView.convert(cell.textView.bounds, to: nil)
            #expect(Self.inkShown(window, in: words) > 300, "round \(round)")
            cell.removeFromSuperview()
        }
    }

    /// The words a scroll finds unread are not drawn by it: the row's own layout reads them first.
    @Test func aScrollDrawsNoRowWhoseWordsAreStillToBeRead() async throws {
        try #require(AuroraInkView.isAvailable)
        let kept = StreamRendererSetting.choice
        StreamRendererSetting.set(.aurora)
        defer { StreamRendererSetting.set(kept) }
        let (window, list) = try Self.listWindow()
        defer { window.isHidden = true }
        let cell = TextBubbleCell(frame: CGRect(x: 0, y: 200, width: 360, height: 40))
        list.addSubview(cell)
        try await Self.putAside(cell, in: window)
        let ink = try #require(cell.textView.ink)

        cell.prepareForReuse()
        cell.configure(text: "hows it going", role: .user, reasoning: false)
        cell.isHidden = false
        ink.releaseTiles()
        list.contentOffset.y += 1
        #expect(Self.shownTiles(ink) == 0)
        cell.layoutIfNeeded()
        #expect(Self.shownTiles(ink) == 1)
    }

    /// A text view made narrower inside an animation keeps its words at the old width until the
    /// animation ends, and the turn of a phone is one: a prompt read on the way back upright was laid
    /// out for the wider row and stayed cut off at its bubble's edge. Only a prompt that wraps in both
    /// widths shows it.
    @Test func aPromptStaysInsideItsBubbleWhenThePhoneTurnsBack() async throws {
        try #require(AuroraInkView.isAvailable)
        let kept = StreamRendererSetting.choice
        StreamRendererSetting.set(.aurora)
        defer { StreamRendererSetting.set(kept) }
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 375)
        window.windowLevel = .alert + 1
        let page = PromptPage()
        window.rootViewController = page
        window.isHidden = false
        defer { window.isHidden = true }
        try await Self.settle(window)

        for width in [370.0, 400, 370] {
            UIView.animate(withDuration: 0.3) {
                window.frame.size.width = width
                window.layoutIfNeeded()
            }
            try Self.expectWordsInside(page.list, "turning to \(width)")
            try await Task.sleep(for: .milliseconds(400))
            try await Self.settle(window)
            try Self.expectWordsInside(page.list, "turned to \(width)")
        }
    }

    private static func expectWordsInside(_ list: UICollectionView, _ moment: String) throws {
        let cells = list.visibleCells.compactMap { $0 as? TextBubbleCell }
        #expect(!cells.isEmpty)
        for cell in cells {
            let ink = try #require(cell.textView.ink)
            #expect(ink.isEngaged)
            #expect(ink.inkedWidth > 0)
            #expect(ink.inkedWidth <= ink.bounds.width + 1, "\(moment): \(cell.textView.text ?? "")")
        }
    }

    /// Prompts in the transcript's own list.
    private final class PromptPage: UIViewController {
        private static let prompts = [
            "hows it going",
            "I was thinking we could make the entire now playing view react to the music with great detail at 120fps super efficient",
            "latest feature additions to the app and what is next",
            "when changing orientation on iphone when coming back the sent message is cut off on the right side",
        ]
        private(set) var list: UICollectionView!
        private var source: UICollectionViewDiffableDataSource<Int, Int>!

        override func viewDidLoad() {
            super.viewDidLoad()
            var config = UICollectionLayoutListConfiguration(appearance: .plain)
            config.showsSeparators = false
            list = UICollectionView(frame: view.bounds, collectionViewLayout: TranscriptLayout(config: config))
            list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            list.selfSizingInvalidation = .enabled
            list.register(TextBubbleCell.self, forCellWithReuseIdentifier: TextBubbleCell.reuseID)
            view.addSubview(list)
            source = UICollectionViewDiffableDataSource(collectionView: list) { list, path, item in
                let cell = list.dequeueReusableCell(withReuseIdentifier: TextBubbleCell.reuseID, for: path)
                (cell as? TextBubbleCell)?.configure(text: Self.prompts[item], role: .user, reasoning: false)
                return cell
            }
            var rows = NSDiffableDataSourceSnapshot<Int, Int>()
            rows.appendSections([0])
            rows.appendItems(Array(Self.prompts.indices))
            source.apply(rows, animatingDifferences: false)
        }
    }

    private static func listWindow() throws -> (UIWindow, UIScrollView) {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.backgroundColor = .black
        let list = UIScrollView(frame: window.bounds)
        list.contentInsetAdjustmentBehavior = .never
        list.contentSize = CGSize(width: window.bounds.width, height: 10000)
        window.addSubview(list)
        window.isHidden = false
        return (window, list)
    }

    /// Leaves `cell` as the list leaves one it will reuse: it has shown an answer and is hidden.
    private static func putAside(_ cell: TextBubbleCell, in window: UIWindow) async throws {
        cell.configure(text: "An answer the row held before.", role: .assistant, reasoning: false)
        try await settle(window)
        cell.isHidden = true
        window.layoutIfNeeded()
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(100))
    }

    /// How many pixels in `box` are not the plate's, on the screen as it is: asking for a screen
    /// update here would commit the very picture whose arrival is being checked.
    private static func inkShown(_ window: UIWindow, in box: CGRect) -> Int {
        let width = Int(box.width * 2)
        let shown = pixels(width: width, height: Int(box.height * 2)) { context in
            context.scaleBy(x: 2, y: 2)
            context.translateBy(x: -box.minX, y: -box.minY)
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        guard let plate = shown.first else { return 0 }
        return shown.count {
            abs(Int($0.r) - Int(plate.r)) > 60 || abs(Int($0.g) - Int(plate.g)) > 60
                || abs(Int($0.b) - Int(plate.b)) > 60
        }
    }

    private static func settle(_ window: UIWindow) async throws {
        window.layoutIfNeeded()
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(300))
        window.layoutIfNeeded()
        CATransaction.flush()
    }

    private static func shownTiles(_ ink: AuroraInkView) -> Int {
        (ink.layer.sublayers ?? []).count { $0 is CAMetalLayer && !$0.isHidden }
    }

    /// A window for the words alone. iOS blurs what a scroll view, any text view too, shows under the
    /// status bar, and the first lines are there: without the blur the pixels are what the GPU drew.
    @MainActor
    private struct Stage {
        let window: UIWindow
        let host = UIViewController()
        let text = MeasuredTextView()

        init(_ words: NSAttributedString, height: CGFloat = 120) async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 360, height: height)
            window.windowLevel = .alert + 1
            host.view.backgroundColor = .clear
            window.rootViewController = host
            window.isHidden = false
            text.isScrollEnabled = false
            text.isEditable = false
            text.backgroundColor = .clear
            if #available(iOS 26.0, *) { text.topEdgeEffect.isHidden = true }
            text.frame = host.view.bounds
            text.attributedText = words
            host.view.addSubview(text)
            #expect(text.inks(true))
            window.layoutIfNeeded()
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(500))
        }

        func close() { window.isHidden = true }
    }

    private static func inkedPixels(_ view: UIView) -> Int {
        pixels(width: Int(view.bounds.width), height: Int(view.bounds.height)) { view.layer.render(in: $0) }
            .count { $0.a > 0 }
    }

    /// What the screen shows of `window`, Metal layers and all, a pixel for each of the screen's: at
    /// one pixel a point, a rule a point tall that straddles two pixels on a 2x screen is averaged
    /// into a faint line no colour test can find.
    private static func screenPixels(_ window: UIWindow) -> [Pixel] {
        let scale = max(1, window.traitCollection.displayScale)
        return pixels(
            width: Int(window.bounds.width * scale), height: Int(window.bounds.height * scale)
        ) { context in
            context.scaleBy(x: scale, y: scale)
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private struct Pixel {
        let r: UInt8
        let g: UInt8
        let b: UInt8
        let a: UInt8
    }

    private static func pixels(width: Int, height: Int, _ draw: (CGContext) -> Void) -> [Pixel] {
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let data = context.data
        else { return [] }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        draw(context)
        UIGraphicsPopContext()
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        return (0..<(width * height)).map {
            Pixel(r: bytes[$0 * 4], g: bytes[$0 * 4 + 1], b: bytes[$0 * 4 + 2], a: bytes[$0 * 4 + 3])
        }
    }
}
