import AppKit
import ImageIO
import TailscodeCore
import UniformTypeIdentifiers
import UserNotifications

/// The notices the Studio raises: a picture or a clip that landed while nobody was looking, worn as the
/// notice's own picture, with what a hand would do next on its buttons.
extension MacNotifier {
    static let studioSavedID = "tailscode.studio.saved"
    static let studioRevealID = "reveal"
    nonisolated private static let studioThread = "studio"
    nonisolated static let studioFile = "studio.file"
    nonisolated static let studioClip = "studio.clip"

    /// One after the other, so of two notices about one press the later one is what stays.
    private static let studioDesk = DispatchQueue(label: "tailscode.studio-notices", qos: .utility)

    static var studioCategories: [UNNotificationCategory] {
        let kinds = StudioNoticeKind.allCases.map { kind in
            UNNotificationCategory(
                identifier: kind.rawValue,
                actions: kind.answers.map { answer in
                    UNNotificationAction(
                        identifier: answer.rawValue, title: answer.title,
                        options: answer.opensApp ? [.foreground] : [],
                        icon: UNNotificationActionIcon(systemImageName: answer.symbol))
                },
                intentIdentifiers: [])
        }
        let saved = UNNotificationCategory(
            identifier: studioSavedID,
            actions: [
                UNNotificationAction(
                    identifier: studioRevealID, title: Localized.text("Show in Finder"), options: [],
                    icon: UNNotificationActionIcon(systemImageName: "folder"))
            ],
            intentIdentifiers: [])
        return kinds + [saved]
    }

    /// A picture that landed, or the reason there is none. The same name takes the last one's place, and
    /// only the last of a press makes a sound.
    func raiseStudio(_ arrival: ImageGenArrival, picture: Data?) {
        let content = Self.studioContent(
            title: arrival.title, body: arrival.body, kind: arrival.kind.rawValue,
            sounds: arrival.isLast)
        content.userInfo = arrival.carried
        post(content, id: arrival.id) { picture.flatMap { ImageLibrary.downsample($0, longestSide: 1024) } }
    }

    func raiseStudio(_ arrival: ForgeArrival, poster: NSImage?) {
        let content = Self.studioContent(
            title: arrival.title, body: arrival.body,
            kind: arrival.asset == nil ? AlertCategory.turnFailed.rawValue : StudioNoticeKind.clip.rawValue,
            sounds: true)
        content.userInfo = [Self.studioClip: arrival.id]
        let shown = poster?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        post(content, id: arrival.id) { shown }
    }

    /// Where a picture saved from its notice went, on a silent notice that can show it there.
    func raiseSaved(id: String, title: String, body: String, file: URL?) {
        let content = Self.studioContent(
            title: title, body: body,
            kind: file == nil ? AlertCategory.turnFailed.rawValue : Self.studioSavedID, sounds: false)
        if let file { content.userInfo = [Self.studioFile: file.path] }
        post(content, id: id) {
            file.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }.flatMap {
                ImageLibrary.downsample($0, longestSide: 1024)
            }
        }
    }

    /// Takes down notices about something somebody is now looking at.
    func lower(_ identifiers: [String]) {
        guard !identifiers.isEmpty, !StagedRun.isOn else { return }
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    /// The lane of the Studio a notice is about, or nil when it says where a picture was saved or is
    /// about something else altogether.
    nonisolated static func studioLane(of content: UNNotificationContent) -> StudioLaneID? {
        guard content.threadIdentifier == studioThread else { return nil }
        if content.userInfo[studioClip] != nil { return .video }
        return ImageGenArrival(carried: content.userInfo) == nil ? nil : .image
    }

    /// Takes down what was raised about a lane before this app was last started, which only macOS still
    /// knows of. What was raised since is in `known` and waits for its own surface.
    func clearStudio(_ lane: StudioLaneID, except known: Set<String>) {
        guard !StagedRun.isOn else { return }
        UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
            let old = delivered.map(\.request).filter {
                Self.studioLane(of: $0.content) == lane && !known.contains($0.identifier)
            }
            guard !old.isEmpty else { return }
            UNUserNotificationCenter.current().removeDeliveredNotifications(
                withIdentifiers: old.map(\.identifier))
        }
    }

    private static func studioContent(
        title: String, body: String, kind: String, sounds: Bool
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = sounds ? .default : nil
        content.categoryIdentifier = kind
        content.threadIdentifier = studioThread
        return content
    }

    /// Dresses a notice with its picture away from the window's thread and hands it to macOS. A run that
    /// is only being looked at raises nothing on somebody's desk.
    private func post(
        _ content: UNMutableNotificationContent, id: String,
        picture: @escaping @Sendable () -> CGImage?
    ) {
        guard !StagedRun.isOn else { return }
        nonisolated(unsafe) let content = content
        Self.studioDesk.async {
            if let shown = picture().flatMap(Self.attachment) { content.attachments = [shown] }
            nonisolated(unsafe) let request = UNNotificationRequest(
                identifier: id, content: content, trigger: nil)
            DispatchQueue.main.async { MainThread.call { MacNotifier.shared.deliver(request) } }
        }
    }

    /// A copy for the notice alone: macOS moves the file it is given into a store of its own.
    private nonisolated static func attachment(_ image: CGImage) -> UNNotificationAttachment? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "studio-notice-\(UUID().uuidString).jpg")
        guard
            let file = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            file, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { return nil }
        do {
            return try UNNotificationAttachment(identifier: "picture", url: url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }
}

/// A press on one of the Studio's notices, read where macOS hands it over and answered on the main
/// thread. The app may have been started by it.
struct StudioPress: Sendable {
    private enum About: Sendable {
        case picture(ImageGenArrival)
        case clip(String)
        case saved(URL)
    }

    private let about: About
    private let action: String

    init?(_ response: UNNotificationResponse) {
        let content = response.notification.request.content
        action = response.actionIdentifier
        if let arrival = ImageGenArrival(carried: content.userInfo) {
            about = .picture(arrival)
        } else if let clip = content.userInfo[MacNotifier.studioClip] as? String {
            about = .clip(clip)
        } else if let path = content.userInfo[MacNotifier.studioFile] as? String {
            about = .saved(URL(fileURLWithPath: path))
        } else {
            return nil
        }
    }

    @MainActor
    func answer() {
        guard action != UNNotificationDismissActionIdentifier else { return }
        switch about {
        case .picture(let arrival): MacStudioNotices.shared.answered(action, arrival)
        case .clip(let id): MacStudioNotices.shared.openClip(id)
        case .saved(let file): StudioFiles.reveal(file)
        }
    }
}
