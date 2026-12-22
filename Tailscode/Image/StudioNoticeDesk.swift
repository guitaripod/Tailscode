import ImageIO
import TailscodeCore
import UIKit
import UniformTypeIdentifiers
import UserNotifications

/// The notices the Studio raises: a picture or a clip that landed while nobody was looking, worn as the
/// notice's own picture, with what a hand would do next on its buttons.
///
/// They go straight to Notification Center rather than through `NotificationManager`, which holds back what
/// a person at their computer hears about there: nothing but this device knows about a picture it asked for.
@MainActor
enum StudioNoticeDesk {
    nonisolated private static let thread = "studio"
    nonisolated static let clipField = "studio.clip"
    /// What a button could not do before the app was opened.
    nonisolated static let owedField = "studio.owed"
    nonisolated private static let answerField = "studio.answer"

    /// One after the other, so of two notices about one press the later one is what stays.
    private static var line: Task<Void, Never>?
    /// The last thing said under each name that iOS does not have yet. Several pictures of one press come
    /// together when the app has been asleep, and only the newest word on them is worth the wait.
    private static var newest: [String: UUID] = [:]

    /// A picture that landed, or the reason there is none. The same name takes the last one's place. One
    /// that is not handed over is read from where it was kept.
    static func raise(_ arrival: ImageGenArrival, picture: Data?, sounds: Bool) {
        let content = content(
            title: arrival.title, body: arrival.body, category: arrival.kind.rawValue, sounds: sounds)
        content.userInfo = arrival.carried
        post(content, id: arrival.id) { await shrunk(picture, or: arrival.picture?.path) }
    }

    static func raise(
        _ arrival: ForgeArrival, sounds: Bool, poster: @escaping @MainActor () async -> CGImage?
    ) {
        let content = content(
            title: arrival.title, body: arrival.body,
            category: arrival.asset == nil ? NoticeActionID.plainCategory : StudioNoticeKind.clip.rawValue,
            sounds: sounds)
        content.userInfo = [clipField: arrival.id]
        post(content, id: arrival.id, picture: poster)
    }

    /// Leaves one with iOS for its time. It waits its turn like the rest, and by then something better may
    /// have been raised under the same name.
    static func leave(_ forecast: StudioForecast) {
        let content = content(
            title: forecast.title, body: forecast.body, category: NoticeActionID.plainCategory, sounds: true)
        content.userInfo =
            forecast.isClip ? [clipField: forecast.id] : ImageGenArrival.carried(id: forecast.id)
        inLine("leave") {
            guard StudioAlarm.shared.stands(forecast) else { return }
            await hand(
                content, id: forecast.id,
                trigger: UNTimeIntervalNotificationTrigger(
                    timeInterval: max(1, forecast.at.timeIntervalSinceNow), repeats: false))
        }
    }

    /// Whether a notice is about something that ended, or should have by now, rather than what a button
    /// pressed on one came to, which is said whoever has the app open.
    nonisolated static func isNews(_ request: UNNotificationRequest) -> Bool {
        request.content.threadIdentifier == thread && request.content.userInfo[answerField] == nil
    }

    /// Takes back what was left for later and leaves what is on the screen.
    static func withhold(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    /// What a button on a notice came to, on the notice it was pressed on and without a sound. `owes` is
    /// what opening the notice goes on with.
    static func answer(
        _ arrival: ImageGenArrival, words: String, picture: Data?, owes: ImageGenArrival.Answer? = nil
    ) async {
        let content = content(
            title: arrival.title, body: words, category: NoticeActionID.plainCategory, sounds: false)
        content.userInfo = arrival.carried
        content.userInfo[answerField] = true
        if let owes { content.userInfo[owedField] = owes.rawValue }
        post(content, id: arrival.id) { await shrunk(picture) }
        await line?.value
    }

    /// Takes down notices about something somebody is now looking at, and the one still being dressed.
    static func lower(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        for id in identifiers { newest[id] = nil }
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    /// Takes down all there is about pictures, or about clips, for whoever has those in front of them. Only
    /// iOS still knows of a notice raised before the app was last started. One that is owed something waits
    /// to be opened.
    static func clear(clips: Bool) {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let seen = delivered.map(\.request).filter {
                $0.content.threadIdentifier == thread && $0.content.userInfo[owedField] == nil
                    && ($0.content.userInfo[clipField] != nil) == clips
            }
            guard !seen.isEmpty else { return }
            center.removeDeliveredNotifications(withIdentifiers: seen.map(\.identifier))
        }
    }

    private static func content(
        title: String, body: String, category: String, sounds: Bool
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = sounds ? .default : nil
        content.interruptionLevel = sounds ? .active : .passive
        content.categoryIdentifier = category
        content.threadIdentifier = thread
        return content
    }

    /// How long a notice waits for its picture, which for a clip is read off the machine.
    private static let patience: Duration = .seconds(6)

    /// Dresses a notice with its picture and hands it to iOS, with the app kept awake until it has.
    private static func post(
        _ content: UNMutableNotificationContent, id: String,
        picture: @escaping @MainActor () async -> CGImage?
    ) {
        let turn = UUID()
        newest[id] = turn
        inLine("post") {
            guard newest[id] == turn else { return }
            if let image = await soon(picture), let shown = await attachment(image) {
                content.attachments = [shown]
            }
            guard newest[id] == turn else {
                for shown in content.attachments { try? FileManager.default.removeItem(at: shown.url) }
                return
            }
            await hand(content, id: id)
            guard let said = newest[id] else { return lower([id]) }
            if said == turn { newest[id] = nil }
        }
    }

    /// One after the other, with the app kept awake until this one's turn is over.
    private static func inLine(_ reason: String, _ work: @escaping @MainActor () async -> Void) {
        let before = line
        let hold = BackgroundTaskLockGuard(application: .shared).holdAwake(
            reason: "StudioNoticeDesk." + reason)
        line = Task {
            defer { hold?.release() }
            await before?.value
            await work()
        }
    }

    private static func hand(
        _ content: UNNotificationContent, id: String, trigger: UNNotificationTrigger? = nil
    ) async {
        nonisolated(unsafe) let request = UNNotificationRequest(
            identifier: id, content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }

    /// The picture, or nothing once the wait for it would make the notice late.
    private static func soon(_ picture: @escaping @MainActor () async -> CGImage?) async -> CGImage? {
        let (answers, answer) = AsyncStream.makeStream(of: CGImage?.self)
        Task { answer.yield(await picture()) }
        let limit = Task {
            try? await Task.sleep(for: patience)
            answer.yield(nil)
        }
        defer { limit.cancel() }
        for await image in answers { return image }
        return nil
    }

    private static func shrunk(_ data: Data?, or path: String? = nil) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            (data ?? path.flatMap { FileManager.default.contents(atPath: $0) })
                .flatMap { ImageLibrary.downsample($0, longestSide: 1024) }
        }.value
    }

    /// A copy for the notice alone: iOS moves the file it is given into a store of its own.
    private static func attachment(_ image: CGImage) async -> UNNotificationAttachment? {
        let file = await Task.detached(priority: .userInitiated) { () -> URL? in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(
                "studio-notice-\(UUID().uuidString).jpg")
            guard
                let written = CGImageDestinationCreateWithURL(
                    url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(
                written, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            return CGImageDestinationFinalize(written) ? url : nil
        }.value
        guard let file else { return nil }
        do {
            return try UNNotificationAttachment(identifier: "picture", url: file)
        } catch {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
    }
}

/// A press on one of the Studio's notices, read where iOS hands it over and answered on the main thread.
/// The app may have been started by it.
struct StudioPress: Sendable {
    private enum About: Sendable {
        case picture(ImageGenArrival)
        case clip(String)
    }

    private let about: About
    private let action: String
    private let owed: ImageGenArrival.Answer?

    init?(_ response: UNNotificationResponse) {
        let content = response.notification.request.content
        action = response.actionIdentifier
        owed = (content.userInfo[StudioNoticeDesk.owedField] as? String)
            .flatMap(ImageGenArrival.Answer.init(rawValue:))
        if let arrival = ImageGenArrival(carried: content.userInfo) {
            about = .picture(arrival)
        } else if let clip = content.userInfo[StudioNoticeDesk.clipField] as? String {
            about = .clip(clip)
        } else {
            return nil
        }
    }

    @MainActor
    func answer() async {
        guard action != UNNotificationDismissActionIdentifier else { return }
        StudioAway.shared.wake()
        switch about {
        case .picture(let arrival):
            await StudioNotices.shared.answered(action, arrival)
            guard let owed else { return }
            Task { await StudioNotices.shared.resume(owed, arrival) }
        case .clip(let id): StudioNotices.shared.openClip(id)
        }
    }
}
