import CodingAgentKit
import Testing

@testable import TailscodeCore

struct ModelRowFiguresTests {
    @Test func aWindowIsTheNumberItIsSoldAs() {
        let said = [
            (200_000, "200k"), (131_072, "128k"), (262_144, "256k"), (1_000_000, "1M"), (1_048_576, "1M"),
            (2_097_152, "2.1M"), (1_500_000, "1.5M"), (512, "512"), (400_000, "400k"),
        ]
        for (tokens, words) in said { #expect(ModelRowFigures.round(tokens) == words) }
    }

    @Test func aPairOfPricesNamesItsCurrencyOnce() {
        Money.speaksDollarsOnly = true
        defer { Money.speaksDollarsOnly = false }
        #expect(ModelRowFigures.pair(3, 15) == "$3/15")
        #expect(ModelRowFigures.pair(0.9, 3.5) == "$0.9/3.5")
        #expect(ModelRowFigures.pair(0.05, 0.2) == "$0.05/0.2")
        #expect(ModelRowFigures.pair(10, 100) == "$10/100")
        #expect(ModelRowFigures.joined("0,9 €", "3,5 €") == "0,9/3,5 €")
        #expect(ModelRowFigures.joined("6,99 kr.", "34,95 kr.") == "6,99/34,95 kr.")
        #expect(ModelRowFigures.joined("$1,250.5", "$6,000") == "$1,250.5/6,000")
    }

    @Test func nothingKnownIsNoFigures() {
        #expect(ModelRowFigures(window: nil, input: nil, output: nil) == nil)
        #expect(ModelRowFigures(window: 0, input: 3, output: nil) == nil)
    }

    @Test func aPriceIsNamedOnlyForAModelSomebodySells() {
        let chooser = ModelChooser(
            sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, intel: ModelIntelDemo.book())
        let rows = chooser.rows.filter { $0.candidate != nil }
        #expect(rows.contains { chooser.figures(for: $0)?.price != nil })
        for row in rows where row.candidate?.isLocal == true { #expect(chooser.figures(for: row)?.price == nil) }
    }

    @Test func aFreeRowSaysItsWindowOnce() throws {
        let chooser = ModelChooser(
            sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, intel: ModelIntelDemo.book())
        let rows = chooser.rows.filter { $0.sectionID == ModelChooser.freeID }
        try #require(!rows.isEmpty)
        for row in rows {
            let figures = try #require(chooser.figures(for: row))
            #expect(figures.window != nil && figures.price == nil)
            #expect(!figures.trimming(row.detail).contains("context"))
        }
    }
}
