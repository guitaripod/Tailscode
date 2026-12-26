import Foundation
import Testing

@testable import TailscodeCore

extension DeviceStores {
    @Suite("New-user nudges", .serialized)
    struct NewUserNudgeTests {
        private static let keys = [
            NotificationPrimer.offeredKey, DemoNudge.dismissedKey, DemoMode.defaultsKey,
        ]

        /// A demo dresses every model of the process, which the suites beside this one read.
        init() { MarkLookStore.pose(.automatic) }

        private func withCleanStore(_ body: () -> Void) {
            let defaults = UserDefaults.standard
            let previous = Self.keys.map { ($0, defaults.object(forKey: $0)) }
            for key in Self.keys { defaults.removeObject(forKey: key) }
            body()
            for (key, value) in previous {
                if let value {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
        }

        @Test("The notification question is offered once and never again")
        func primerOnce() {
            withCleanStore {
                #expect(NotificationPrimer.shouldOffer(systemAnswerPending: true, isDemo: false))
                NotificationPrimer.markOffered()
                #expect(!NotificationPrimer.shouldOffer(systemAnswerPending: true, isDemo: false))
            }
        }

        @Test("The demo never asks, and neither does a system that has already answered")
        func primerGates() {
            withCleanStore {
                #expect(!NotificationPrimer.shouldOffer(systemAnswerPending: true, isDemo: true))
                #expect(!NotificationPrimer.shouldOffer(systemAnswerPending: false, isDemo: false))
                #expect(!NotificationPrimer.hasOffered)
            }
        }

        @Test("The demo card shows in the demo until it is set aside")
        func nudgeDismissal() {
            withCleanStore {
                #expect(DemoNudge.isShown(demoActive: true))
                #expect(!DemoNudge.isShown(demoActive: false))
                DemoNudge.dismiss()
                #expect(!DemoNudge.isShown(demoActive: true))
            }
        }

        @Test("Entering the demo again brings the card back")
        func nudgeResetsOnEntry() {
            withCleanStore {
                DemoNudge.dismiss()
                DemoMode.enter()
                #expect(DemoNudge.isShown(demoActive: DemoMode.isActive))
                DemoMode.leave()
                #expect(!DemoNudge.isShown(demoActive: DemoMode.isActive))
            }
        }

        @Test("A demo asked for on the command line leaves nothing for the next launch to find")
        func launchDemoIsNotRemembered() {
            withCleanStore {
                DemoMode.enterForThisLaunch()
                #expect(DemoMode.isActive)
                #expect(UserDefaults.standard.object(forKey: DemoMode.defaultsKey) == nil)
                DemoMode.leave()
                #expect(!DemoMode.isActive)
                DemoMode.enter()
                #expect(UserDefaults.standard.bool(forKey: DemoMode.defaultsKey))
                DemoMode.leave()
            }
        }

        @Test("The handoff carries the install command verbatim between the other two steps")
        func handoffMessage() {
            let command = "curl -fsSL https://example.com/install.sh | BRIDGE_PASSWORD=abc bash"
            let message = SetupHandoff.message(installCommand: command)
            #expect(message.contains(SetupHandoff.tailscaleDownloadURL))
            #expect(message.contains("\n\(command)\n"))
            #expect(message.contains("prints a code and a link"))
            #expect(!message.contains("tailscale ip"))
            let order = [SetupHandoff.tailscaleDownloadURL, command, "prints a code and a link"]
                .compactMap { message.range(of: $0)?.lowerBound }
            #expect(order == order.sorted() && order.count == 3)
        }
    }
}
