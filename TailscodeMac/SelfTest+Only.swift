import AgentTestSupport
import AppKit
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension SelfTest {
    /// `TAILSCODE_SELFTEST_ONLY=<name>`: one stage on its own, as the Linux client offers it, for
    /// a change that touches one surface and a Mac too busy to finish the whole pass in time.
    static func runOnly(_ name: String) async -> Never {
        do {
            switch name {
            case "firstrun": report("first run: \(try FirstRunChecks.run()) claims hold")
            case "brain": report("neural trace views: \(try BrainViewChecks.run()) claims hold")
            case "ironwit": report("ironwit's panels: \(try BrainPanelChecks.runAlone()) claims hold")
            case "theme": report("theme: \(try checkTheme()) palettes reach AppKit and keep their meanings")
            case "scenery": report("scenery: \(try checkScenery()) claims hold")
            case "shipped": report("shipped: \(try checkShipped()) claims hold")
            case "machine": report("agents and schedules: \(try await checkMachine()) claims hold")
            case "movingday":
                let claims = movingDayClaims()
                if let broken = claims.first(where: { !$0.holds }) { throw SelfTestFailure("moving day: " + broken.label) }
                report("moving day: \(claims.count) claims hold")
            case "studio":
                let failures = StudioCheck.run()
                guard failures.isEmpty else { throw SelfTestFailure("studio: " + failures.joined(separator: " · ")) }
                report("studio: the shelf, the stage, the chips, the folds, the keys, the sheet and the dock's presses hold")
            case "viewer":
                let failures = MediaViewerCheck.run()
                guard failures.isEmpty else { throw SelfTestFailure("viewer: " + failures.joined(separator: " · ")) }
                report("viewer: the pager, the keys, the stack of sheets, a gallery's toolbar and a clip's controls hold")
            case "pictures": report("pictures: \(try await checkPictureFeed()) claims hold")
            case "icons": report("avatars: \(try checkAvatars()) claims hold")
            case "party":
                var claims = 0
                try ChatChecks.party { held, claim in
                    guard held else { throw SelfTestFailure("party: " + claim) }
                    claims += 1
                }
                try ChatChecks.partyNews { held, claim in
                    guard held else { throw SelfTestFailure("party news: " + claim) }
                    claims += 1
                }
                claims += try await checkChooserInspector()
                report("party: \(claims) claims hold")
            case "intel":
                report("model intel: \(try await checkModelIntel()) claims hold")
            case "sidebar":
                report("chat list: \(try checkSidebarRows()) claims hold")
                report("chat list answers: \(try await checkSidebarAnswers()) claims hold")
                report("chat list heights: \(try await checkSidebarHeights()) claims hold")
                report("chat list looks: \(try checkChatLooks()) claims hold")
            case "phonecard":
                report("phone card: \(try checkPhoneCard()) claims hold")
            case "peers":
                report("model peers: \(try await checkPeers()) claims hold")
            case "links":
                report("chat links: \(try await checkChatLinks()) claims hold")
            case "guests":
                report("guests: \(try await checkGuests()) claims hold")
            case "chat":
                let chat = ChatChecks.Child().verdict()
                if let failure = chat.failures.first { throw SelfTestFailure("compact chat: " + failure) }
                report("compact chat: " + chat.notes)
            case "chapters":
                report("chapters: \(try checkChapters()) claims hold, the compactions between them among them")
            case "quickask":
                report("quick ask party: \(try await checkQuickAskParty()) claims hold")
            case "quickask-effort":
                report("quick ask effort: \(try await checkQuickAskEffort()) claims hold")
            case "dictation":
                report("dictation: \(try await checkDictation()) claims hold")
                report("quick ask dictation: \(try await checkQuickAskDictation()) claims hold")
            #if DEBUG
                case "keys":
                    for keys in KeyChecks.begin().map({ $0.verdict() }) {
                        if let failure = keys.failure { throw SelfTestFailure("keys: " + failure) }
                        report("keys: " + keys.notes)
                    }
            #endif
            case "raidsound": report("raid sound: \(try await checkRaidSound()) claims hold")
            case "transform": report("transformation: \(try await checkTransformation()) claims hold")
            case "journal": report("journal: \(try checkJournal()) claims hold")
            case "settings": report("settings: \(try checkSettingsPages()) claims hold")
            case "power": report("power page: \(try await checkPowerPage()) claims hold")
            case "pointer": report("pointer and selection: \(try checkPointerFeedback()) claims hold")
            case "terminal":
                if let problem = await checkTerminal() { throw SelfTestFailure("terminal: \(problem)") }
                report("terminal: a shell held by a server draws what is typed and what it answers")
            default:
                report("no check named \(name)")
                exit(2)
            }
            report("SELFTEST_OK")
            exit(0)
        } catch {
            report("\(error)")
            report("SELFTEST_FAILED")
            exit(1)
        }
    }
}
