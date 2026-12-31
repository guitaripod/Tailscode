import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// The model in a chat's bar: what it gives up as the bar runs out of room, in which order, and that a
/// finger down is all it takes to open the models.
@MainActor
struct ModelBarTests {
    private static let claude = ["low", "medium", "high", "xhigh", "max", "ultracode"]

    private func bar(_ word: String = "Fable", effort: String? = "xhigh", options: [String] = claude) -> ModelBarView {
        let bar = ModelBarView()
        var content = ModelBarView.Content(window: 1_000_000, server: "studio")
        content.model = .init(
            modelWord: word, chip: ModelChip(name: word, family: .fable, effort: nil), mark: MarkLook(.claude), effort: effort,
            options: options, choosesModel: true)
        bar.content = content
        return bar
    }

    @Test func aNarrowerBarGivesUpTheLeastUsefulFirst() {
        func fit(_ room: CGFloat) -> ModelBarView.Fit {
            ModelBarView.fit(room: room, name: 48, meter: 22, details: [18, 60])
        }
        #expect(fit(200) == .init(showsName: true, showsMeter: true, details: 2))
        #expect(fit(60) == .init(showsName: true, showsMeter: true, details: 1))
        #expect(fit(40) == .init(showsName: true, showsMeter: true, details: 0))
        #expect(fit(30) == .init())
        var last = fit(200)
        for room in stride(from: CGFloat(200), through: 0, by: -1) {
            let next = fit(room)
            #expect(next.details <= last.details && (last.showsMeter || !next.showsMeter) && (last.showsName || !next.showsName))
            last = next
        }
    }

    @Test func aModelWithoutLevelsSaysWhatItHoldsAlone() {
        #expect(ModelBarView.fit(room: 40, name: 36, meter: nil, details: [26]) == .init(showsName: true, showsMeter: false, details: 1))
        #expect(ModelBarView.fit(room: 20, name: 36, meter: nil, details: [26]) == .init())
    }

    @Test func aWindowIsSaidInAsFewSignsAsItTakes() {
        let point = Locale.current.decimalSeparator ?? "."
        #expect(ModelBarView.holds(1_000_000) == "1M")
        #expect(ModelBarView.holds(1_048_576) == "1M")
        #expect(ModelBarView.holds(1_500_000) == "1\(point)5M")
        #expect(ModelBarView.holds(262_144) == "262k")
        #expect(ModelBarView.holds(200_000) == "200k")
    }

    @Test func aLongNameIsSetSmallerBeforeItIsCut() {
        let name = bar("Optimus Alpha").subviews.compactMap { $0 as? UILabel }.first { $0.text == "Optimus Alpha" }
        #expect(name?.adjustsFontSizeToFitWidth == true)
        #expect(abs((name?.minimumScaleFactor ?? 0) - 0.6) < 0.001)
    }

    @Test func aFingerDownOpensTheModels() {
        let bar = bar()
        var opened = 0
        bar.onOpen = { opened += 1 }
        bar.sendActions(for: .touchDown)
        #expect(opened == 1)
        bar.sendActions(for: .touchUpInside)
        #expect(opened == 1)
        #expect(bar.accessibilityActivate())
        #expect(opened == 2)
    }

    @Test func theLevelIsSpokenAndNeverWritten() {
        let bar = bar()
        bar.frame.size = bar.intrinsicContentSize
        bar.layoutIfNeeded()
        let words = bar.subviews.compactMap { ($0 as? UILabel)?.text }
        #expect(!words.contains { $0.contains("xhigh") })
        #expect(bar.accessibilityValue?.contains("xhigh") == true)
        #expect(bar.accessibilityTraits.contains(.adjustable))
        #expect(!self.bar(options: []).accessibilityTraits.contains(.adjustable))
    }
}
