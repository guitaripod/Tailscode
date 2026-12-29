import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore
import TailscodeOnDevice

/// Hands the desk that tells turns in short the model inside this Mac, where Apple Intelligence is
/// on, and tells it whether any of the app's windows can be seen: a telling for a covered or
/// hidden app spends power on words nobody reads. The same model picks the Shipped commit a search
/// means when no model of the person's own can, and is a chat of its own beside the servers
/// (`DeviceChatDesk`).
@MainActor
enum DeviceTeller {
    static func install() {
        ReplyStyleSource.set { chat in CleanBrief.current(chat: chat, surface: .regular) ?? "" }
        CleanDesk.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        NeuralGistDesk.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        PictureDirector.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        let model = AppleGistModel(name: NeuralGistDeviceWords.appleIntelligence, place: NeuralGistDeviceWords.thisMac)
        model.setInFront(NSApp.occlusionState.contains(.visible))
        NeuralGistDesk.shared.useDevice(model)
        CleanDesk.shared.useDevice(model)
        let journalist = AppleJournalWriter(model: model)
        JournalDesk.shared.use(journalist)
        JournalDesk.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        let writer = AppleBriefModel(place: NeuralGistDeviceWords.thisMac)
        BriefDevice.use(writer)
        let chat = AppleChatModel()
        DeviceChatWords.setDevice(NeuralGistDeviceWords.thisMac, stopsBehind: false)
        #if DEBUG
            DeviceChatDesk.shared.use(DeviceChatStage.model ?? chat, reach: reach)
        #else
            DeviceChatDesk.shared.use(chat, reach: reach)
        #endif
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            chat.refresh()
            writer.refresh()
            journalist.refresh()
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { model.setInFront(NSApp.occlusionState.contains(.visible)) }
        }
    }

    /// What Siri and Shortcuts ask of this app (`ChatIntentHost`).
    static func answerIntents(for main: MainWindowController) {
        MacShortcuts.updateAppShortcutParameters()
        ChatIntentHost.maySteer = { SteerGate.mayProceed() }
        ChatIntentHost.open = { [weak main] chat in
            NSApp.activate(ignoringOtherApps: true)
            main?.openSession(withID: chat.sessionID)
        }
        #if DEBUG
            DeviceChatStage.ask { [weak main] id in
                await main?.sidebar.refresh()
                await main?.openSession(withID: id)
            }
        #endif
        ChatIntentHost.send = { words, chat in
            let listed = SessionListCache.load()
            guard let entry = listed.first(where: { $0.profileID == chat.profileID && $0.session.id == chat.sessionID }),
                !ServerDirectory.shared.watchesOnly(entry.profileID),
                let backend = ServerDirectory.shared.backend(forProfileID: entry.profileID)
            else { return false }
            do {
                try await backend.send(.opening(words, on: entry), to: entry.session.id)
                return true
            } catch {
                MidgarLog.error("a send from Siri failed: \(error)", category: .session)
                return false
            }
        }
    }

    /// The chats the app last listed, and what one says, asked over the connection the app holds.
    private static var reach: DeviceChatReach {
        DeviceChatReach(
            chats: { await .held(patience: $0) },
            messages: { entry in
                let backend = await MainActor.run { ServerDirectory.shared.backend(forProfileID: entry.profileID) }
                return (try? await backend?.messages(for: entry.session.id)) ?? []
            })
    }
}
