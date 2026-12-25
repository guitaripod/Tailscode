import Foundation
import Testing

@testable import TailscodeCore

@Suite struct FeatureGuideTests {
    @Test func everyPartSaysWhatItIsForAndWhatItCannotDo() {
        for area in FeatureArea.allCases {
            let guide = area.guide
            #expect(!guide.title.isEmpty)
            #expect(guide.purpose.count > 20, "\(area) does not say what it is for")
            #expect(!guide.limits.isEmpty, "\(area) names no limit")
            #expect(guide.limits.allSatisfy { $0.hasSuffix(".") && $0.count > 20 }, "\(area) has a limit that says nothing")
            #expect(Set(guide.limits).count == guide.limits.count)
        }
    }

    @Test func everyPartStandsInOneGroupAndIsReachedByACapability() {
        let listed = FeatureArea.Group.allCases.flatMap(\.areas)
        #expect(listed.count == FeatureArea.allCases.count)
        #expect(Set(listed) == Set(FeatureArea.allCases))
        #expect(Set(AppCapability.allCases.map(\.guideArea)) == Set(FeatureArea.allCases))
    }

    @Test func aPartTheClientLacksIsNotExplained() {
        let shown = FeatureArea.Group.allCases.flatMap {
            FeatureGuide.areas(in: $0, distribution: .appStore) { capability in
                capability.guideArea == .carMode ? .notApplicable("no car") : .implemented("x")
            }
        }
        #expect(!shown.contains(.carMode))
        #expect(shown.count == FeatureArea.allCases.count - 1)
    }

    @Test func aPartHalfThereIsStillExplained() {
        let shown = FeatureGuide.areas(in: .chats, distribution: .direct) {
            $0.guideArea == .search ? .partial("x", missing: "y") : .gap("z")
        }
        #expect(shown == [FeatureArea.search])
    }
}

@Suite struct ChatIntentWordsTests {
    private func entry(_ title: String, _ folder: String, _ time: TimeInterval) -> SessionEntry {
        SessionEntry(
            profileID: "one", profileName: "mac", host: "mac", backendType: .claudeCode,
            session: .init(
                id: title, agentType: .claudeCode, title: title, directory: folder,
                createdAt: Date(timeIntervalSince1970: time), updatedAt: Date(timeIntervalSince1970: time)))
    }

    @Test func aChatIsFoundByWhatWasHeard() {
        let chats = [
            entry("Fix the upload test", "/work/harbor-api", 1), entry("Rate limits", "/work/harbor-api", 3),
            entry("Dark mode for docs", "/work/lantern", 2),
        ]
        #expect(chats.matching("upload").map(\.session.title) == ["Fix the upload test"])
        #expect(chats.matching("lantern").map(\.session.title) == ["Dark mode for docs"])
        #expect(chats.matching("nothing like it").isEmpty)
    }
}
