import CoreText
import QuartzCore
import Testing

@testable import TailscodeMetal

/// A page of a full week holds hundreds of words. Only the ones being written may cost a picture each.
@Suite @MainActor struct InkViewTests {
    private static let sentence = "The ferries got icons of their own, and the map opens at once from what it showed last."

    private func view(_ words: InkView.Words) -> InkView {
        let style = InkStyle(
            font: CTFontCreateUIFontForLanguage(.system, 17, nil)!, ink: CGColor(gray: 0, alpha: 1), dim: CGColor(gray: 0.5, alpha: 1))
        let view = InkView(style: style)
        view.frame = CGRect(x: 0, y: 0, width: 220, height: 200)
        lay(view)
        view.show(words, animated: false)
        return view
    }

    private func lay(_ view: InkView) {
        #if canImport(UIKit)
            view.setNeedsLayout()
            view.layoutIfNeeded()
        #else
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
        #endif
    }

    /// The light at the end of the words is always there; everything else is a picture of words.
    private func pictures(_ view: InkView) -> [CALayer] {
        #if canImport(UIKit)
            let root: CALayer? = view.layer
        #else
            let root = view.layer
        #endif
        return (root?.sublayers ?? []).filter { !($0 is CAGradientLayer) }
    }

    @Test func wordsThatStandAreOnePicture() {
        for words in [InkView.Words.settled(Self.sentence), .standIn(Self.sentence)] {
            let view = view(words)
            #expect(pictures(view).count == 1)
            #expect(pictures(view).first?.contents != nil)
            #expect(view.intrinsicContentSize.height > 40)
        }
    }

    @Test func wordsBeingWrittenAreAPictureEachUntilTheyStand() {
        let view = view(.writing(Self.sentence))
        #expect(pictures(view).count > 10)
        let tall = view.intrinsicContentSize.height
        view.show(.settled(Self.sentence), animated: false)
        #expect(pictures(view).count == 1)
        #expect(view.intrinsicContentSize.height == tall)
    }

    @Test func anotherWidthLaysTheOnePictureAnew() {
        let view = view(.settled(Self.sentence))
        let narrow = pictures(view)[0].bounds
        view.frame.size.width = 600
        lay(view)
        #expect(pictures(view).count == 1)
        #expect(pictures(view)[0].bounds.width > narrow.width)
        #expect(pictures(view)[0].bounds.height < narrow.height)
    }

    @Test func nothingToSayIsNoPicture() {
        let view = view(.settled(Self.sentence))
        view.show(.settled(""), animated: false)
        #expect(pictures(view).isEmpty)
    }
}
