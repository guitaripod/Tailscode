import Testing
import UIKit

@testable import Tailscode

/// A box that is written in gets the keyboard where the system holds it back.
@MainActor
struct KeyboardClaimTests {
    @Test func onlyAWindowThatIsSeenAndNotActiveIsAskedFor() {
        #expect(KeyboardClaim.holdsKeysBack(.foregroundInactive))
        for state in [UIScene.ActivationState.foregroundActive, .background, .unattached, nil] {
            #expect(!KeyboardClaim.holdsKeysBack(state))
        }
    }
}
