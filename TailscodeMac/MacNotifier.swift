import AppKit
import CodingAgentKit
import TailscodeCore
import UserNotifications

/// The app tapping your shoulder: UNUserNotificationCenter, raised only for the edges
/// `ActivityWatch` finds and only while the app is not the thing being looked at. Tapping one
/// lands back in the window as an ordinary open of the session it names.
@MainActor
final class MacNotifier: NSObject {
    static let shared = MacNotifier()

    var onOpen: ((String) -> Void)?
    var onOpenUsage: (() -> Void)?
    /// What a click on a model's news does: the window, with the party open on its strip.
    var onOpenParty: (() -> Void)?
    private var watch = ActivityWatch(rules: MacNotifier.rules)
    private var dueTimer: Timer?

    /// What the person asked to hear about, read from the same keys every client writes.
    static var rules: NoticeRules {
        NoticeRulesKeys.read { UserDefaults.standard.object(forKey: $0) }
    }

    static func setRules(_ rules: NoticeRules) {
        NoticeRulesKeys.write(rules) { key, value in
            if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        shared.watch.rules = rules
        shared.armDue()
        StoreNotice.post(NoticeRulesKeys.didChange)
    }

    static var notifyTurnComplete: Bool { rules.finish != .never }

    static var notifyNeedsYou: Bool { rules.needsYou }

    static func isMuted(_ sessionID: String) -> Bool { rules.isMuted(sessionID) }

    static func toggleMute(_ sessionID: String, name: String? = nil) {
        setRules(rules.togglingMute(sessionID, name: name))
    }

    static func unmute(_ sessionID: String) { setRules(rules.unmuting(sessionID)) }

    static var notifyRunningLow: Bool {
        UserDefaults.standard.object(forKey: "pref.notify.runningLow") as? Bool ?? true
    }

    static func setNotifyRunningLow(_ value: Bool) {
        UserDefaults.standard.set(value, forKey: "pref.notify.runningLow")
    }

    static func setNotifyNeedsYou(_ value: Bool) {
        var next = rules
        next.needsYou = value
        setRules(next)
    }

    func activate() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories(Set(Self.categories))
    }

    /// The kinds this app raises and the buttons each carries, from the same catalog every client
    /// reads: an approval arrives wearing Approve and Deny, a picture with what can be done with it,
    /// and everything else answers only to being opened.
    private static var categories: [UNNotificationCategory] {
        AlertCategory.allCases.map { category in
            UNNotificationCategory(
                identifier: category.rawValue,
                actions: category.actions.map { action in
                    UNNotificationAction(
                        identifier: action.id, title: action.title,
                        options: action.isDestructive ? [.destructive] : [])
                },
                intentIdentifiers: [])
        } + studioCategories
    }

    /// Work across the listing.
    func observeListing(_ rows: [ActivityObservation]) {
        deliver(watch.observeListing(rows))
        armDue()
    }

    func observeConversation(
        profileID: String, sessionID: String, title: String, state: ConversationState,
        heldQueue: Int = 0
    ) {
        let (alerts, withdrawals) = watch.observeConversation(
            profileID: profileID, sessionID: sessionID, title: title, state: state,
            heldQueue: heldQueue)
        if !withdrawals.isEmpty {
            ActivityInbox.withdraw(withdrawals)
            let center = UNUserNotificationCenter.current()
            center.removeDeliveredNotifications(withIdentifiers: withdrawals)
            center.removePendingNotificationRequests(withIdentifiers: withdrawals)
        }
        deliver(alerts)
        armDue()
    }

    /// Lets the listing speak for a conversation nothing streams any more.
    func releaseConversation(profileID: String, sessionID: String) {
        watch.releaseConversation(profileID: profileID, sessionID: sessionID)
    }

    /// Sleeps until the next finished work is owed. One timer at a time, moved only when work is
    /// owed sooner; a fire that finds the work started again raises nothing.
    private func armDue() {
        guard let next = watch.nextDue else { return }
        if let timer = dueTimer, timer.isValid, timer.fireDate <= next { return }
        dueTimer?.invalidate()
        let timer = Timer(fire: next.addingTimeInterval(0.05), interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { MacNotifier.shared.fireDue() }
        }
        RunLoop.main.add(timer, forMode: .common)
        dueTimer = timer
    }

    private func fireDue() {
        dueTimer = nil
        deliver(watch.due())
        armDue()
    }

    /// Opening a conversation answers every notice about it, in both places a notice lives: the
    /// inbox alone would let the next pass adopt a banner still standing in Notification Center
    /// and file it all over again.
    static func clearNotices(sessionID: String) {
        ActivityInbox.clear(sessionID: sessionID)
        UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
            let identifiers = delivered.filter {
                $0.request.content.userInfo["sessionID"] as? String == sessionID
            }.map(\.request.identifier)
            guard !identifiers.isEmpty else { return }
            UNUserNotificationCenter.current().removeDeliveredNotifications(
                withIdentifiers: identifiers)
        }
    }

    /// Takes down every banner whose chat has been read anywhere since it appeared, the phone
    /// included: the read mark travels through the servers, so this runs on every listing
    /// (`NoticeWithdrawal`).
    static func withdrawRead() {
        let isUnread = SessionSeenStore.unreadEvaluator()
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let delivered = await center.deliveredNotifications()
            let shown = delivered.compactMap { notice -> NoticeWithdrawal.Shown? in
                guard let sessionID = notice.request.content.userInfo["sessionID"] as? String else {
                    return nil
                }
                return NoticeWithdrawal.Shown(
                    identifier: notice.request.identifier, sessionID: sessionID, shownAt: notice.date)
            }
            let stale = NoticeWithdrawal.stale(shown, isUnread: isUnread)
            guard !stale.isEmpty else { return }
            center.removeDeliveredNotifications(withIdentifiers: stale)
        }
    }

    /// Raised and written down in one step: a notice nobody happened to be at the screen for is
    /// the whole event lost otherwise, so what banners also goes to the list that keeps it until
    /// someone looks.
    private func deliver(_ alerts: [ActivityAlert]) {
        guard !NSApp.isActive else { return }
        var raised: [ActivityAlert] = []
        for alert in alerts {
            send(alert)
            raised.append(alert)
        }
        ActivityInbox.record(raised)
    }

    private func send(_ alert: ActivityAlert) {
        let face = alert.reason.face
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        content.categoryIdentifier = face.category.rawValue
        content.threadIdentifier = alert.sessionID
        var userInfo: [String: Any] = [
            "sessionID": alert.sessionID, "profileID": alert.profileID,
        ]
        if let permission = alert.permission,
            let encoded = try? JSONEncoder().encode(permission)
        {
            userInfo["permission"] = String(decoding: encoded, as: UTF8.self)
        }
        content.userInfo = userInfo
        if let attachment = Self.faceAttachment(face) {
            content.attachments = [attachment]
        }
        deliver(UNNotificationRequest(identifier: alert.identifier, content: content, trigger: nil))
    }

    /// A delegate run's notice, under the same switches a conversation's alerts answer to: a wait
    /// for a person is an approval, an end is a finished turn. Nothing to open, so no session rides
    /// along and a click merely brings the app forward.
    func raiseDelegate(_ notice: DelegateNotice, identifier: String) {
        guard !NSApp.isActive else { return }
        switch notice.kind {
        case .asks: guard Self.notifyNeedsYou else { return }
        case .passed, .failed: guard Self.notifyTurnComplete else { return }
        }
        let face: AlertFace = notice.kind == .asks ? .needsApproval : .turnEnded
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        content.categoryIdentifier = face.category.rawValue
        content.threadIdentifier = "delegate"
        if let attachment = Self.faceAttachment(face) {
            content.attachments = [attachment]
        }
        deliver(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    /// A usage window on course to run out before it resets, said once. It answers to its own switch
    /// and only while the app is in the background, carries no buttons because there is nothing a
    /// button could do that opening the usage window does not, and a click brings that window up.
    func raiseRunningLow(_ notice: RunningLowNotice) {
        guard !NSApp.isActive, Self.notifyRunningLow else { return }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        content.threadIdentifier = "range"
        content.userInfo = ["opens": "usage"]
        deliver(
            UNNotificationRequest(
                identifier: "range:\(notice.id)", content: content, trigger: nil))
    }

    /// A model a server just published on a line the person uses, or one they hold that it stopped
    /// offering. It answers to neither notification switch: it is raised once per line, only while
    /// the app is not in front, and a click opens the party on the line.
    func raiseModelNews(_ item: ModelNewsItem, server: String) {
        guard !NSApp.isActive else { return }
        let words = item.notice(server: server)
        let content = UNMutableNotificationContent()
        content.title = words.title
        content.body = words.body
        content.sound = .default
        content.threadIdentifier = "modelnews"
        content.userInfo = ["opens": "party"]
        deliver(UNNotificationRequest(identifier: "modelnews:\(item.id)", content: content, trigger: nil))
    }

    /// A time the person asked to be told about. It answers to neither notification switch and is
    /// raised with the app in front too: the person set it for that minute, and a banner they did
    /// not get is the alarm not having rung.
    func raiseClockAlarm(_ alarm: ClockAlarm, style: ClockStyle, now: Date) {
        let notice = alarm.notice(now: now, style: style)
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        content.threadIdentifier = "clock"
        deliver(UNNotificationRequest(identifier: "clock:\(alarm.id)", content: content, trigger: nil))
    }

    /// The alert's face as a thumbnail, so a glance at a stack of banners separates the finished
    /// from the waiting before a word is read. Written fresh per notification because the system
    /// takes ownership of the file it is handed.
    private static func faceAttachment(_ face: AlertFace) -> UNNotificationAttachment? {
        let image = faceImage(face)
        guard let tiff = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiff),
            let data = bitmap.representation(using: .png, properties: [:])
        else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("alert-face-\(UUID().uuidString).png")
        do {
            try data.write(to: url)
            return try UNNotificationAttachment(identifier: "face", url: url)
        } catch {
            return nil
        }
    }

    private static func faceImage(_ face: AlertFace) -> NSImage {
        let side: CGFloat = 256
        let tint = face.tone.color
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            tint.withAlphaComponent(0.18).setFill()
            NSBezierPath(ovalIn: rect).fill()
            let config = NSImage.SymbolConfiguration(pointSize: side * 0.42, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
            guard
                let symbol = NSImage(
                    systemSymbolName: face.symbol, accessibilityDescription: nil)?
                    .withSymbolConfiguration(config)
            else { return true }
            let size = symbol.size
            symbol.draw(
                in: NSRect(
                    x: (side - size.width) / 2, y: (side - size.height) / 2,
                    width: size.width, height: size.height))
            return true
        }
    }

    /// Hands a notification to macOS once it may be shown. The system prompt appears the first
    /// time something is actually worth saying — never at launch, and never in a headless run — and
    /// the alert that raised it waits for the answer rather than being added while the question is
    /// still on screen, where it was dropped in silence and never arrived.
    func deliver(_ request: UNNotificationRequest) {
        let parcel = Parcel(request: request)
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
                    granted, _ in
                    guard granted else { return }
                    UNUserNotificationCenter.current().add(parcel.request)
                }
            case .denied:
                return
            default:
                UNUserNotificationCenter.current().add(parcel.request)
            }
        }
    }

    /// A request is immutable once built, so it crosses to the notification center's queue as is.
    private struct Parcel: @unchecked Sendable {
        let request: UNNotificationRequest
    }

    /// Proves the whole delivery path from Preferences — authorization, banner, sound — which is
    /// otherwise only observable by backgrounding the app and waiting for a real turn. The short
    /// delay is what lets it banner over the foreground app.
    ///
    /// The one control whose job is to report whether the path works has to report a refusal too:
    /// a request added while macOS is denying this app is dropped in silence, which is the one
    /// answer this button must never give. So it asks first, and says where the switch is.
    func sendTest() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else {
                let allowed = settings.authorizationStatus != .denied
                Task { @MainActor in allowed ? Self.scheduleTest() : Self.reportRefusal() }
                return
            }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
                granted, _ in
                Task { @MainActor in granted ? Self.scheduleTest() : Self.reportRefusal() }
            }
        }
    }

    private static func scheduleTest() {
        let content = UNMutableNotificationContent()
        content.title = "Tailscode"
        content.body = Localized.text(
            "Notifications are working. This is what a finished turn looks like.")
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(
                identifier: "test:\(UUID().uuidString)", content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)))
    }

    private static func reportRefusal() {
        MacDialogs.confirm(
            on: NSApp.keyWindow,
            title: Localized.text("macOS is not delivering notifications for Tailscode"),
            body: Localized.text(
                "Nothing this app raises will reach you until notifications are turned on for it "
                    + "in System Settings."),
            confirmLabel: Localized.text("Open Settings"), destructive: false
        ) {
            guard
                let url = URL(
                    string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
            else { return }
            NSWorkspace.shared.open(url)
        }
    }
}

/// Both delegate methods take the completion-handler form, never `async`: the async variants
/// hand their compiler-generated completion to whatever concurrency thread the method resumed
/// on, and the system does app-lifecycle work inside that completion — the shape that crashed
/// the iOS client mid-foreground. The completion is invoked from the main thread, after the work.
extension MacNotifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler:
            @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let isStudioNews = Self.studioLane(of: notification.request.content) != nil
        let identifier = notification.request.identifier
        nonisolated(unsafe) let complete = completionHandler
        DispatchQueue.main.async {
            let isSeen = isStudioNews && !MainThread.call { MacStudioNotices.shared.isMissed(identifier) }
            complete(isSeen ? [] : [.banner, .list, .sound])
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let content = response.notification.request.content
        let payload = content.userInfo["permission"] as? String
        let profileID = content.userInfo["profileID"] as? String
        let sessionID = content.userInfo["sessionID"] as? String
        let opensUsage = content.userInfo["opens"] as? String == "usage"
        let opensParty = content.userInfo["opens"] as? String == "party"
        let studio = StudioPress(response)
        let identifier = response.notification.request.identifier
        let action = response.actionIdentifier
        nonisolated(unsafe) let complete = completionHandler
        Task { @MainActor in
            if let sessionID { MacDeskSense.look(sessionID) }
            if let studio {
                studio.answer()
                complete()
                return
            }
            switch action {
            case AlertCategory.approveActionID, AlertCategory.denyActionID:
                guard action == AlertCategory.denyActionID || SteerGate.mayProceed() else {
                    NSApp.activate(ignoringOtherApps: true)
                    SteerGate.steer {}
                    break
                }
                await Self.decide(
                    payload: payload, profileID: profileID, identifier: identifier,
                    approve: action == AlertCategory.approveActionID)
            default:
                if let sessionID {
                    NSApp.activate(ignoringOtherApps: true)
                    MacNotifier.shared.onOpen?(sessionID)
                } else if opensUsage {
                    NSApp.activate(ignoringOtherApps: true)
                    MacNotifier.shared.onOpenUsage?()
                } else if opensParty {
                    NSApp.activate(ignoringOtherApps: true)
                    MacNotifier.shared.onOpenParty?()
                }
            }
            complete()
        }
    }

    /// The banner's own answer, without pulling the window forward. A chat this process holds
    /// answers through its own conversation, so the open pane's card settles with the server;
    /// otherwise the backend the request came from is rebuilt and responds by name. A request
    /// somebody already answered is not asked again, and its banner goes. Failure leaves the
    /// request standing — the inbox entry still knows about it and the chat can resolve it.
    private static func decide(
        payload: String?, profileID: String?, identifier: String, approve: Bool
    ) async {
        guard let payload,
            let permission = try? JSONDecoder().decode(
                PermissionRequest.self, from: Data(payload.utf8)),
            let profileID
        else { return }
        let route = await MainActor.run {
            () -> (conversation: AgentConversation?, backend: (any CodingAgentBackend)?) in
            let held = TileRuntime.shared.heldConversation(
                LiveKey(profileID: profileID, sessionID: permission.sessionID))
            let backend = ServerDirectory.shared.profiles.first(where: { $0.id == profileID })
                .flatMap { ServerDirectory.shared.backend(for: $0) }
            return (held, backend)
        }
        guard route.conversation != nil || route.backend != nil else { return }
        do {
            _ = try await PermissionAnswer.answer(
                permission, decision: approve ? .once : .reject, through: route.conversation,
                backend: route.backend)
            ActivityInbox.withdraw([identifier])
            let center = UNUserNotificationCenter.current()
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
        } catch {
            NSLog("notification decision failed: %@", String(describing: error))
        }
    }
}
