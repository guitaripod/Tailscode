import Foundation
import Testing

@testable import TailscodeCore

@Suite struct ThemeShelfTests {
    @Test func thePlacesLeadTheCatalogOnAShelfOfTheirOwn() {
        #expect(ThemeShelf.places.themes == [.farReach, .cloudNine])
        #expect(ThemeShelf.places.reason?.isEmpty == false)
        #expect(ThemeShelf.palettes.reason == nil)
        #expect(ThemeShelf.places.themes + ThemeShelf.palettes.themes == AppTheme.all)
        #expect(Set(AppTheme.all.map(\.id)).count == AppTheme.all.count)
    }

    /// The reason the first shelf gives is a claim about every theme on it and about none below
    /// it, so it is held to what the themes really draw.
    @Test func theReasonIsTrueOfEveryPlaceAndOfNoPalette() throws {
        for theme in ThemeShelf.places.themes {
            let night = try #require(theme.dark.scenery)
            let day = try #require(theme.light.scenery)
            #expect(night != day, "\(theme.name) draws one sky for both")
            #expect(night.bladeGlow > 0, "\(theme.name) has no light in the dark")
        }
        for theme in ThemeShelf.palettes.themes {
            #expect(theme.dark.scenery == nil && theme.light.scenery == nil, "\(theme.name)")
        }
    }

    /// Everybody on Linux who never chose a theme stored nothing, so what nothing means may not
    /// follow the catalog's order.
    @Test func leadingTheCatalogRepaintsNobody() {
        #expect(AppTheme.fallback == .rosePine)
        #expect(AppTheme.named(nil) == .rosePine)
        #expect(AppTheme.named("no such theme") == .rosePine)
    }

    @Test func aPreviewStaysInItsBoxAndLightsOnlyWhatTheThemeLights() {
        for theme in AppTheme.all {
            for palette in [theme.dark.corrected(), theme.light.corrected()] {
                let marks = ThemePreview.marks(for: palette)
                for mark in marks {
                    #expect(mark.x >= 0 && mark.x + mark.width <= ThemePreview.width)
                    #expect(mark.y >= 0 && mark.y + mark.height <= ThemePreview.height)
                    #expect(Contrast.channels(mark.color) != nil, "\(palette.name): \(mark.color)")
                }
                let lit = (palette.scenery?.bladeGlow ?? 0) > 0
                #expect(marks.contains { $0.glow > 0 } == lit, "\(palette.name)")
                #expect(marks.contains { $0.wrap != nil } == (palette.scenery?.projection != nil))
            }
        }
    }
}
