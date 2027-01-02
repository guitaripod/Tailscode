import CodingAgentKit
import MidgarCore
import TailscodeCore
import TailscodeOnDevice
import UIKit

/// Hands the desk that tells turns in short the model inside this phone or iPad, where Apple
/// Intelligence is on, and tells it whether the app is in front: the model writes only while it
/// is, since a telling from behind spends power on a screen nobody is looking at. The same model
/// picks the Shipped commit a search means, and is a chat of its own beside the servers (`DeviceChatDesk`).
@MainActor
enum DeviceTeller {
    static func install() {
        let surface: CleanSurface = UIDevice.current.userInterfaceIdiom == .phone ? .small : .regular
        ReplyStyleSource.set { chat in CleanBrief.current(chat: chat, surface: surface) ?? "" }
        CleanDesk.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        NeuralGistDesk.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        PictureDirector.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        ChatIntentHost.maySteer = { SteerGate.mayProceed() }
        ChatIntentHost.send = { words, chat in
            await NoticeReplies.deliver(words, sessionID: chat.sessionID, profileID: chat.profileID)
        }
        ChatIntentHost.open = { chat in
            SceneRouting.sessionURL(chat.sessionID).map(PendingRoute.deliver)
        }
        let place =
            UIDevice.current.userInterfaceIdiom == .pad ? NeuralGistDeviceWords.thisIPad : NeuralGistDeviceWords.thisIPhone
        #if DEBUG
            if let told = ChatPictureStaging.told {
                PictureDirector.shared.stage(
                    PictureStoryStage(
                        told, name: NeuralGistDeviceWords.appleIntelligence, place: place,
                        thinking: MidgarFilmPace.stretched(.milliseconds(2_600))))
            }
        #endif
        guard #available(iOS 26.0, *) else { return }
        let model = AppleGistModel(name: NeuralGistDeviceWords.appleIntelligence, place: place)
        model.setInFront(UIApplication.shared.applicationState == .active)
        NeuralGistDesk.shared.useDevice(model)
        CleanDesk.shared.useDevice(model)
        let journalist = AppleJournalWriter(model: model)
        JournalDesk.shared.use(journalist)
        JournalDesk.shared.onOutcome = { MidgarLog.info($0, category: .chat) }
        let writer = AppleBriefModel(place: place)
        BriefDevice.use(writer)
        let chat = AppleChatModel()
        DeviceChatWords.setDevice(place, stopsBehind: true)
        ConnectionController.shared.watchDeviceChat()
        #if DEBUG
            DeviceChatDesk.shared.use(DeviceChatStage.model ?? chat, reach: reach)
            DeviceChatStage.ask { id in
                await MainActor.run { ChatIntentHost.open(ChatKey(profileID: DeviceChat.profileID, sessionID: id)) }
            }
        #else
            DeviceChatDesk.shared.use(chat, reach: reach)
        #endif
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            model.setInFront(true)
            chat.refresh()
            writer.refresh()
            journalist.refresh()
        }
        center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            model.setInFront(false)
        }
    }

    /// The chats the app last listed, and what one says, asked of its server over the connection
    /// the app already holds.
    private static var reach: DeviceChatReach {
        DeviceChatReach(
            chats: { await .held(patience: $0) },
            messages: { entry in
                let backend = await MainActor.run {
                    ConnectionController.shared.machine(entry.profileID).flatMap {
                        ConnectionController.shared.makeBackend(for: $0)
                    }
                }
                return (try? await backend?.messages(for: entry.session.id)) ?? []
            })
    }
}
