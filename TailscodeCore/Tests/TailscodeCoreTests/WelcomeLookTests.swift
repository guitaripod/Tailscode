import Foundation
import Testing

@testable import TailscodeCore

@Suite struct WelcomeLookTests {
    @Test func onlySomebodyNewWhoChoseNothingIsDressed() {
        #expect(WelcomeLook.themeForNewcomer(isNewcomer: true, stored: nil) == "outerrim")
        #expect(WelcomeLook.themeForNewcomer(isNewcomer: false, stored: nil) == nil)
        #expect(WelcomeLook.themeForNewcomer(isNewcomer: true, stored: "gruvbox") == nil)
    }

    @Test func theWelcomeOffersTheTwoPlacesAndNothingElse() {
        let look = WelcomeLook.reading(wearing: "outerrim")
        #expect(look.choices.map(\.id) == ["outerrim", "cloudnine"])
        #expect(look.choices.map(\.title) == ["Far Reach", "Cloud Nine"])
        #expect(look.choices.map(\.isChosen) == [true, false])
        #expect(WelcomeLook.reading(wearing: "cloudnine").choices.map(\.isChosen) == [false, true])
        #expect(look.choices.contains { $0.id == WelcomeLook.newcomerID })
        for other in [AppTheme.fallback.id, ThemeSelection.systemID] {
            let worn = WelcomeLook.reading(wearing: other)
            #expect(worn.choices.map(\.id) == ["outerrim", "cloudnine"])
            #expect(worn.choices.map(\.isChosen) == [false, false])
        }
    }

    @Test func theWelcomeSaysWhyTheseTwoAndWhereTheRestAre() throws {
        let look = WelcomeLook.reading(wearing: "outerrim")
        let lines = look.caption.split(separator: "\n").map(String.init)
        #expect(lines.count == 2)
        #expect(lines.first == ThemeShelf.places.reason)
        #expect(!look.title.isEmpty)
    }
}
