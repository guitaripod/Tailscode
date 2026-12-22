import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The app tapping your shoulder. Raised only for the edges `ActivityWatch` finds and only while
/// the window is not the thing being looked at. The desktop daemon gets a painted face, the same
/// one the chat's badge raises, or the picture the turn handed back when this device already has
/// it, a sound, and words worth reading before the window is: how long the turn took and how much
/// it did, the first of what it answered, the command that wants approving, the question asked.
/// What can be answered from the notice is: an approval's own buttons, a question's options, a
/// reply that starts the next turn, and a tap that opens the chat.
/// Touched only from the GLib main context, like every other piece of window state here.
final class Notifier: @unchecked Sendable {
    static let shared = Notifier()

    private var appBits: UInt = 0
    private var watch = ActivityWatch(rules: Notifier.rules)
    /// When the next finished work is owed, as last asked of the GLib loop; main thread only.
    private var dueFire: Date?
    /// The watch is read from the main loop for listings and from the conversation hub's stream
    /// task for conversations, so its state is held under a lock; delivery always hops to main.
    private let watchLock = NSLock()
    private var onOpen: (@Sendable (String) -> Void)?
    /// What a click on a model's news does: the window, with the party open on its strip.
    var onModelNews: (@Sendable () -> Void)?
    private static let modelNewsPrefix = "modelnews."
    private var onDecision: (@Sendable (String, PermissionRequest, Bool, String) -> Void)?
    private var onReply: (@Sendable (String, String, String, String) -> Void)?
    private var onResume: (@Sendable (String, String, String) -> Void)?
    private var onAnswer: (@Sendable (String, QuestionRequest, [[String]], String) -> Void)?
    private var daemonID: [String: UInt32] = [:]
    private var standing: [UInt32: Standing] = [:]
    /// Every notice about a chat still up on the desktop, by identifier: which chat, and when it
    /// went up, so one whose chat has been read since can be taken down.
    private var raised: [String: NoticeWithdrawal.Shown] = [:]
    private let serversLock = NSLock()
    private var serverNames: [String: String] = [:]

    /// Everything an approval button needs to answer from outside the window.
    private struct DecisionPayload: Codable {
        let profileID: String
        let identifier: String
        let approve: Bool
        let permission: PermissionRequest
    }

    /// What a notice that is still up can be answered with, kept by the daemon's number for it.
    private struct Standing {
        let identifier: String
        let profileID: String?
        let sessionID: String?
        let decision: DecisionPayload?
        let question: QuestionRequest?
        let choices: [String]
        let retryPrompt: String?
        let resumable: Bool
        let rich: Bool
        let isTest: Bool
        let onPress: (@Sendable (String) -> Void)?
    }

    /// One notice as the desktop is told about it.
    private struct Outgoing {
        var title: String
        var headline: String?
        var facts: [String] = []
        var lines: [String]
        var face: AlertFace
        var picture: Data?
        var identifier: String
        var profileID: String?
        var sessionID: String?
        var origin: String?
        var decision: DecisionPayload?
        var question: QuestionRequest?
        var choices: [String] = []
        var replyPlaceholder: String?
        var retryPrompt: String?
        var resumable = false
        var rich = false
        var isTest = false
        /// The file it is about, for a desktop that shows one itself and lets it be dragged out.
        var file: String?
        /// Its own buttons, name and words, and who hears a press: of one of them by its name, or
        /// of the notice itself as ``openActionID``.
        var buttons: [(id: String, title: String)] = []
        var onPress: (@Sendable (String) -> Void)?
        var sound: String
        var category: String
        var resident: Bool
        var timeout: Int32
        var urgency: UInt8
    }

    /// What the person asked to hear about, from the settings file first: the defaults on Linux
    /// are keyed to the executable, so a reinstall would otherwise forget a muted chat.
    static var rules: NoticeRules {
        NoticeRulesKeys.read { SettingsFile.stored(forKey: $0) ?? UserDefaults.standard.object(forKey: $0) }
    }

    static func setRules(_ rules: NoticeRules) {
        NoticeRulesKeys.write(rules) { SettingsFile.set($1, forKey: $0) }
        shared.adopt(rules)
        StoreNotice.post(NoticeRulesKeys.didChange)
    }

    static var notifyTurnComplete: Bool { rules.finish != .never }

    static var notifyNeedsYou: Bool { rules.needsYou }

    static func setNotifyNeedsYou(_ value: Bool) {
        var next = rules
        next.needsYou = value
        setRules(next)
    }

    static func isMuted(_ sessionID: String) -> Bool { rules.isMuted(sessionID) }

    static func toggleMute(_ sessionID: String, name: String? = nil) {
        setRules(rules.togglingMute(sessionID, name: name))
    }

    static func unmute(_ sessionID: String) { setRules(rules.unmuting(sessionID)) }

    static func setDeskRules(quiet: Bool? = nil, awayAfter: TimeInterval? = nil) {
        var next = rules
        if let quiet { next.quietAtDesk = quiet }
        if let awayAfter { next.awayAfter = awayAfter }
        setRules(next)
    }

    private func adopt(_ rules: NoticeRules) {
        watchLock.lock()
        watch.rules = rules
        watchLock.unlock()
        Gtk.onMain { [self] in armDue() }
    }

    static let runningLowKey = "tailscode.notify.runningLow"

    static var notifyRunningLow: Bool {
        (SettingsFile.stored(forKey: runningLowKey) as? Bool)
            ?? UserDefaults.standard.object(forKey: runningLowKey) as? Bool ?? true
    }

    static func setNotifyRunningLow(_ value: Bool) {
        SettingsFile.set(value, forKey: runningLowKey)
    }

    /// Names a server for the notices it raises, so a stack says which machine each came from.
    /// Any thread.
    func noteServer(profileID: String, name: String) {
        serversLock.lock()
        serverNames[profileID] = name
        serversLock.unlock()
    }

    private func origin(for profileID: String?) -> String? {
        guard let profileID else { return nil }
        serversLock.lock()
        defer { serversLock.unlock() }
        return serverNames[profileID]
    }

    /// Registers `app.open-session` and `app.permission-decision` and remembers the application,
    /// so a daemon that cannot take an image still routes a tap, and the freedesktop daemon's own
    /// buttons and reply field land in the same handlers.
    func attach(
        app: UnsafeMutablePointer<AdwApplication>, onOpen: @escaping @Sendable (String) -> Void,
        onDecision: @escaping @Sendable (String, PermissionRequest, Bool, String) -> Void,
        onReply: @escaping @Sendable (String, String, String, String) -> Void,
        onResume: @escaping @Sendable (String, String, String) -> Void,
        onAnswer: @escaping @Sendable (String, QuestionRequest, [[String]], String) -> Void
    ) {
        self.onOpen = onOpen
        self.onDecision = onDecision
        self.onReply = onReply
        self.onResume = onResume
        self.onAnswer = onAnswer
        let raw = UnsafeMutableRawPointer(app)
        appBits = UInt(bitPattern: raw)
        addStringAction(app: raw, name: "open-session") { value in
            Gtk.onMain { onOpen(value) }
        }
        addStringAction(app: raw, name: "permission-decision") { value in
            guard let payload = try? JSONDecoder().decode(
                DecisionPayload.self, from: Data(value.utf8))
            else { return }
            Gtk.onMain {
                onDecision(
                    payload.profileID, payload.permission, payload.approve, payload.identifier)
            }
        }
        tailscode_desktop_notify_listen(
            Self.actionInvoked, Self.noticeClosed, Self.noticeReplied, nil)
    }

    private static let actionInvoked: @convention(c) (
        UInt32, UnsafePointer<CChar>?, UnsafeMutableRawPointer?
    ) -> Void = { id, action, _ in
        let key = action.map { String(cString: $0) } ?? ""
        Gtk.onMain { Notifier.shared.handle(id: id, action: key) }
    }

    private static let noticeReplied: @convention(c) (
        UInt32, UnsafePointer<CChar>?, UnsafeMutableRawPointer?
    ) -> Void = { id, text, _ in
        let words = text.map { String(cString: $0) } ?? ""
        Gtk.onMain { Notifier.shared.handle(id: id, reply: words) }
    }

    private static let noticeClosed: @convention(c) (UInt32, UnsafeMutableRawPointer?) -> Void = {
        id, _ in
        Gtk.onMain { Notifier.shared.forget(id: id) }
    }

    /// The daemon numbers every app's notices from one counter, so a notice that is gone must not
    /// stay here: a later tap on somebody else's notice that reuses the number would open this
    /// one's chat, and the next alert for the same chat would ask to replace a notice that no
    /// longer exists.
    private func forget(id: UInt32) {
        guard let notice = standing.removeValue(forKey: id) else { return }
        if daemonID[notice.identifier] == id {
            daemonID[notice.identifier] = nil
            raised[notice.identifier] = nil
        }
    }

    /// Takes down every notice whose chat has been read anywhere since it went up, the phone
    /// included: the read mark travels through the servers, so this runs on every listing
    /// (`NoticeWithdrawal`).
    func withdrawRead() {
        let stale = NoticeWithdrawal.stale(
            Array(raised.values), isUnread: SessionSeenStore.unreadEvaluator())
        takeDown(stale)
    }

    /// Opening a chat answers every notice about it still up on the desktop.
    func clearNotices(sessionID: String) {
        takeDown(raised.values.filter { $0.sessionID == sessionID }.map(\.identifier))
    }

    /// "Mark all as read" says nothing is left to look at, so every notice about a chat goes down
    /// with the marks that made the press worth offering.
    func clearAllNotices() {
        takeDown(raised.values.map(\.identifier))
    }

    private func takeDown(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        for identifier in identifiers {
            raised[identifier] = nil
            if let id = daemonID.removeValue(forKey: identifier) {
                standing[id] = nil
                tailscode_desktop_notify_close(id)
            }
            if let app = application { g_application_withdraw_notification(app, identifier) }
        }
    }

    private func noteRaised(_ notice: Outgoing) {
        guard let sessionID = notice.sessionID, !sessionID.isEmpty else { return }
        raised[notice.identifier] = NoticeWithdrawal.Shown(
            identifier: notice.identifier, sessionID: sessionID, shownAt: Date())
    }

    private func handle(id: UInt32, action: String) {
        guard let notice = standing[id] else { return }
        if let onPress = notice.onPress { return onPress(action) }
        if let sessionID = notice.sessionID { DeskSense.look(sessionID) }
        switch action {
        case AlertCategory.approveActionID, AlertCategory.denyActionID:
            guard let decision = notice.decision else { return }
            onDecision?(
                decision.profileID, decision.permission,
                action == AlertCategory.approveActionID, decision.identifier)
        case Self.retryActionID:
            guard let profileID = notice.profileID, let sessionID = notice.sessionID,
                let prompt = notice.retryPrompt
            else { return }
            onReply?(profileID, sessionID, prompt, notice.identifier)
        case Self.resumeActionID:
            guard notice.resumable, let profileID = notice.profileID, let sessionID = notice.sessionID
            else { return }
            onResume?(profileID, sessionID, notice.identifier)
        case let choice where choice.hasPrefix(Self.choicePrefix):
            guard let index = Int(choice.dropFirst(Self.choicePrefix.count)),
                notice.choices.indices.contains(index), let question = notice.question,
                let profileID = notice.profileID
            else { return }
            onAnswer?(profileID, question, [[notice.choices[index]]], notice.identifier)
        default:
            if notice.identifier.hasPrefix(Self.modelNewsPrefix) {
                onModelNews?()
            } else if let sessionID = notice.sessionID, !sessionID.isEmpty {
                onOpen?(sessionID)
            }
        }
    }

    /// Words typed into the notice's reply field: the answer to the question it asks, or the next
    /// message of the chat it is about. The preferences' test notice has no chat to send to, so it
    /// shows the words back in a notice of their own, which is the whole path proved.
    private func handle(id: UInt32, reply: String) {
        let words = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, let notice = standing[id] else { return }
        if let sessionID = notice.sessionID { DeskSense.look(sessionID) }
        if notice.isTest {
            raiseEcho(words)
        } else if let question = notice.question, let profileID = notice.profileID {
            onAnswer?(profileID, question, [[words]], notice.identifier)
        } else if let profileID = notice.profileID, let sessionID = notice.sessionID {
            onReply?(profileID, sessionID, words, notice.identifier)
        }
    }

    private func addStringAction(
        app: UnsafeMutableRawPointer, name: String, handle: @escaping @Sendable (String) -> Void
    ) {
        let type = g_variant_type_new("s")
        defer { g_variant_type_free(type) }
        guard let action = g_simple_action_new(name, type) else { return }
        let handler = Unmanaged.passRetained(StringBox(handle)).toOpaque()
        let callback:
            @convention(c) (OpaquePointer?, OpaquePointer?, UnsafeMutableRawPointer?) -> Void = {
                _, parameter, raw in
                guard let raw, let parameter else { return }
                guard let cString = g_variant_get_string(parameter, nil) else { return }
                let value = String(cString: cString)
                Unmanaged<StringBox>.fromOpaque(raw).takeUnretainedValue().handle(value)
            }
        tailscode_connect(
            UnsafeMutableRawPointer(action), "activate",
            unsafeBitCast(callback, to: GCallback.self), handler)
        g_action_map_add_action(op(app), op(UnsafeMutableRawPointer(action)))
    }

    private final class StringBox: @unchecked Sendable {
        let handle: @Sendable (String) -> Void
        init(_ handle: @escaping @Sendable (String) -> Void) { self.handle = handle }
    }

    /// Work across the listing. Main thread.
    func observeListing(_ rows: [ActivityObservation], windowActive: Bool) {
        watchLock.lock()
        let alerts = watch.observeListing(rows)
        watchLock.unlock()
        deliver(alerts, windowActive: windowActive)
        armDue()
    }

    func observeConversation(
        profileID: String, sessionID: String, title: String, state: ConversationState,
        windowActive: Bool
    ) {
        watchLock.lock()
        let (alerts, withdrawals) = watch.observeConversation(
            profileID: profileID, sessionID: sessionID, title: title, state: state)
        watchLock.unlock()
        withdraw(withdrawals)
        rememberPicture(in: state, profileID: profileID, sessionID: sessionID)
        deliver(alerts, picture: NotificationPlate.cachedPicture(in: state), windowActive: windowActive)
        armDue()
    }

    /// The same, from any thread: the conversation hub calls this once per state per
    /// conversation, and only a state that raised, withdrew or started settling something reaches
    /// the main loop, where whether a window of this app is the one being looked at is read at
    /// delivery.
    func observeConversationAnywhere(
        profileID: String, sessionID: String, title: String, state: ConversationState,
        heldQueue: Int = 0
    ) {
        watchLock.lock()
        let before = watch.nextDue
        let (alerts, withdrawals) = watch.observeConversation(
            profileID: profileID, sessionID: sessionID, title: title, state: state,
            heldQueue: heldQueue)
        let after = watch.nextDue
        watchLock.unlock()
        guard !alerts.isEmpty || !withdrawals.isEmpty || before != after else { return }
        let picture = NotificationPlate.cachedPicture(in: state)
        rememberPicture(picture, profileID: profileID, sessionID: sessionID)
        Gtk.onMain { [self] in
            withdraw(withdrawals)
            deliver(alerts, picture: picture, windowActive: Self.anyWindowActive)
            armDue()
        }
    }

    /// Lets the listing speak for a conversation nothing streams any more.
    func releaseConversation(profileID: String, sessionID: String) {
        watchLock.lock()
        watch.releaseConversation(profileID: profileID, sessionID: sessionID)
        watchLock.unlock()
        rememberPicture(nil, profileID: profileID, sessionID: sessionID)
    }

    private let picturesLock = NSLock()
    private var pictures: [String: Data] = [:]

    /// What a turn drew, kept until its work is over: finished work is raised a grace after the turn
    /// that drew it, from a state the watch no longer holds. Each reading that moves the settle
    /// replaces it, nothing included, so a later stretch never wears an earlier turn's picture, and
    /// a conversation let go of takes its picture with it.
    private func rememberPicture(_ picture: Data?, profileID: String, sessionID: String) {
        picturesLock.withLock { pictures["\(profileID)/\(sessionID)"] = picture }
    }

    private func rememberPicture(in state: ConversationState, profileID: String, sessionID: String) {
        rememberPicture(
            NotificationPlate.cachedPicture(in: state), profileID: profileID, sessionID: sessionID)
    }

    /// Sleeps the GLib loop until the next finished work is owed. A timer that fires early raises
    /// nothing and arms the next one; one that fires for work that started again finds nothing due.
    /// Main thread.
    private func armDue() {
        watchLock.lock()
        let next = watch.nextDue
        watchLock.unlock()
        guard let next else { return }
        if let fire = dueFire, fire <= next, fire > Date() { return }
        dueFire = next
        let wait = max(0, next.timeIntervalSinceNow)
        Gtk.after(UInt32((wait * 1000).rounded(.up)) + 50) { [self] in fireDue() }
    }

    private func fireDue() {
        dueFire = nil
        watchLock.lock()
        let alerts = watch.due()
        watchLock.unlock()
        for alert in alerts {
            let key = "\(alert.profileID)/\(alert.sessionID)"
            let picture = picturesLock.withLock { pictures.removeValue(forKey: key) }
            deliver([alert], picture: picture, windowActive: Self.anyWindowActive)
        }
        armDue()
    }

    /// Raised and written down in one step: a notice nobody happened to be at the screen for is
    /// the whole event lost otherwise, so what goes to the desktop also goes to the list that
    /// keeps it until someone looks. An alert that knows less than the notice already standing for
    /// the same event (a listing's "finished" after the conversation's own) is dropped rather
    /// than allowed to replace it.
    private func deliver(_ alerts: [ActivityAlert], picture: Data? = nil, windowActive: Bool) {
        guard !windowActive else { return }
        var raised: [ActivityAlert] = []
        for alert in alerts {
            if alert.notice == nil, standingIsRich(alert.identifier) { continue }
            let shot = (alert.reason == .turnEnded || alert.reason == .turnFailed) ? picture : nil
            publish(outgoing(alert, picture: shot))
            raised.append(alert)
        }
        ActivityInbox.record(raised)
    }

    private func standingIsRich(_ identifier: String) -> Bool {
        guard let id = daemonID[identifier] else { return false }
        return standing[id]?.rich ?? false
    }

    private func outgoing(_ alert: ActivityAlert, picture: Data?) -> Outgoing {
        let waits = alert.reason == .needsApproval || alert.reason == .needsAnswer
        let notice = alert.notice
        let decision = alert.permission.map {
            DecisionPayload(
                profileID: alert.profileID, identifier: alert.identifier, approve: true,
                permission: $0)
        }
        return Outgoing(
            title: alert.title, headline: notice?.headline, facts: notice?.facts ?? [],
            lines: notice?.rest ?? [alert.body],
            face: alert.reason.face, picture: picture, identifier: alert.identifier,
            profileID: alert.profileID, sessionID: alert.sessionID,
            origin: origin(for: alert.profileID), decision: decision, question: alert.question,
            choices: notice?.choices ?? [], replyPlaceholder: notice?.replyPlaceholder,
            retryPrompt: notice?.retryPrompt, resumable: notice?.resumable ?? false,
            rich: notice != nil,
            sound: NotificationPlate.sound(alert.reason),
            category: NotificationPlate.category(alert.reason), resident: waits,
            timeout: waits ? 0 : -1, urgency: waits ? 2 : 1)
    }

    /// A delegate run's notice, under the same switches a conversation's alerts answer to: a wait
    /// for a person is an approval, an end is a finished turn, and never while a window of this
    /// app is the active one, because the person is looking at it.
    func raiseDelegate(_ notice: DelegateNotice, identifier: String) {
        guard !Self.anyWindowActive else { return }
        switch notice.kind {
        case .asks: guard Self.notifyNeedsYou else { return }
        case .passed, .failed: guard Self.notifyTurnComplete else { return }
        }
        let face: AlertFace = notice.kind == .asks ? .needsApproval : notice.kind == .failed
            ? .turnFailed : .turnEnded
        let waits = notice.kind == .asks
        publish(
            Outgoing(
                title: notice.title, lines: [notice.body], face: face, picture: nil,
                identifier: identifier, sound: NotificationPlate.sound(notice.kind),
                category: NotificationPlate.category(notice.kind), resident: waits,
                timeout: waits ? 0 : -1, urgency: waits ? 2 : 1))
    }

    /// What the Studio made, or could not, while nobody was looking at it. The same identifier
    /// takes the last one's place, and only a notice that ends something makes a sound. A desktop
    /// that shows the file itself is not given a second copy of the picture to show beside it.
    func raiseStudio(
        id: String, title: String, body: String, failed: Bool, picture: Data? = nil,
        file: String? = nil, sounds: Bool, buttons: [(id: String, title: String)] = [],
        onPress: @escaping @Sendable (String) -> Void
    ) {
        let reason: ActivityAlert.Reason = failed ? .turnFailed : .turnEnded
        let shown = file != nil && tailscode_desktop_notify_takes_files() != 0
        publish(
            Outgoing(
                title: title, lines: [body], face: reason.face, picture: shown ? nil : picture,
                identifier: id, file: file, buttons: buttons, onPress: onPress,
                sound: sounds ? NotificationPlate.sound(reason) : "",
                category: NotificationPlate.category(reason), resident: false, timeout: -1,
                urgency: 1))
    }

    /// Takes down notices that are about something somebody is now looking at.
    func lower(_ identifiers: [String]) { takeDown(identifiers) }

    /// The app is going. What a press on one of the Studio's notices does is known to this process
    /// alone, and a desktop goes on showing the buttons of an app that is gone.
    func leave() { takeDown(standing.values.filter { $0.onPress != nil }.map(\.identifier)) }

    /// The one notice the range raises: a window on course to run out before it resets, in the words
    /// Core wrote. Plain, with nothing to press, and never while a window of this app is in front.
    func raiseRunningLow(_ notice: RunningLowNotice) {
        guard !Self.anyWindowActive else { return }
        publish(
            Outgoing(
                title: notice.title, lines: [notice.body], face: .needsApproval, picture: nil,
                identifier: "range.\(notice.id)", sound: "message-new-instant",
                category: "im.received", resident: false, timeout: -1, urgency: 1))
    }

    private func publish(_ notice: Outgoing) {
        let image = NotificationPlate.imagePath(
            face: notice.face, picture: notice.picture,
            name: NotificationPlate.nextName(notice.identifier))
        let words = NotificationPlate.wording(
            headline: notice.headline, facts: notice.facts, lines: notice.lines)
        let actions = Self.actions(for: notice)
        let replaces = daemonID[notice.identifier] ?? 0
        let id: UInt32
        if actions.isEmpty {
            id = tailscode_desktop_notify(
                notice.title, words.markup, words.plain, image, notice.sound, notice.category,
                DesktopIntegration.appID, notice.origin, notice.urgency, notice.resident ? 1 : 0,
                notice.timeout, replaces, nil, 0, notice.replyPlaceholder, notice.file)
        } else {
            id = notificationCStrings(actions) { pointers in
                tailscode_desktop_notify(
                    notice.title, words.markup, words.plain, image, notice.sound, notice.category,
                    DesktopIntegration.appID, notice.origin, notice.urgency,
                    notice.resident ? 1 : 0, notice.timeout, replaces, pointers,
                    Int32(actions.count), notice.replyPlaceholder, notice.file)
            }
        }
        if id != 0 {
            if replaces != 0 { standing[replaces] = nil }
            daemonID[notice.identifier] = id
            standing[id] = Standing(
                identifier: notice.identifier, profileID: notice.profileID,
                sessionID: notice.sessionID, decision: notice.decision, question: notice.question,
                choices: notice.choices, retryPrompt: notice.retryPrompt,
                resumable: notice.resumable, rich: notice.rich,
                isTest: notice.isTest, onPress: notice.onPress)
            noteRaised(notice)
            if let app = application { g_application_withdraw_notification(app, notice.identifier) }
            return
        }
        sendFallback(notice, body: words.plain, imagePath: image)
        noteRaised(notice)
    }

    static let openActionID = "default"
    private static let retryActionID = "retry"
    private static let resumeActionID = "resume"
    private static let choicePrefix = "choice:"

    /// The keys of the buttons a chat's failed-turn notice would carry, for the self-test to read
    /// without raising one.
    static func actionKeys(forFailedTurn reading: NoticeReading, sessionID: String) -> [String] {
        let notice = Outgoing(
            title: "", lines: [], face: .turnFailed, picture: nil, identifier: "selftest",
            sessionID: sessionID, replyPlaceholder: reading.replyPlaceholder,
            retryPrompt: reading.retryPrompt, resumable: reading.resumable, sound: "",
            category: "", resident: false, timeout: -1, urgency: 1)
        let pairs = actions(for: notice)
        return stride(from: 0, to: pairs.count, by: 2).map { pairs[$0] }
    }

    /// The buttons and the reply field, as the daemon is told of them: key, label, key, label.
    private static func actions(for notice: Outgoing) -> [String] {
        var actions: [String] = []
        let opens =
            notice.sessionID?.isEmpty == false || notice.onPress != nil
            || notice.identifier.hasPrefix(modelNewsPrefix)
        if opens { actions += [openActionID, Localized.text("Open")] }
        for button in notice.buttons { actions += [button.id, button.title] }
        if notice.decision != nil {
            for action in notice.face.category.actions {
                actions += [action.id, action.title]
            }
        }
        for (index, label) in notice.choices.enumerated() {
            actions += ["\(choicePrefix)\(index)", label]
        }
        if notice.retryPrompt != nil {
            actions += [retryActionID, Localized.text("Try again")]
        }
        if notice.resumable, notice.sessionID?.isEmpty == false {
            actions += [resumeActionID, Localized.text("Pick it back up")]
        }
        if notice.replyPlaceholder != nil {
            actions += ["inline-reply", Localized.text("Reply")]
        }
        return actions
    }

    private func sendFallback(_ notice: Outgoing, body: String, imagePath: String?) {
        guard let app = application else { return }
        if let previous = daemonID.removeValue(forKey: notice.identifier) {
            standing[previous] = nil
            tailscode_desktop_notify_close(previous)
        }
        let gnotification = g_notification_new(notice.title)
        g_notification_set_body(gnotification, body)
        if let imagePath, let file = g_file_new_for_path(imagePath),
            let icon = g_file_icon_new(file)
        {
            g_notification_set_icon(gnotification, op(UnsafeMutableRawPointer(icon)))
            g_object_unref(UnsafeMutableRawPointer(icon))
            g_object_unref(UnsafeMutableRawPointer(file))
        } else if let icon = g_themed_icon_new(notice.face.themedIcon) {
            g_notification_set_icon(gnotification, op(UnsafeMutableRawPointer(icon)))
            g_object_unref(UnsafeMutableRawPointer(icon))
        }
        if notice.resident { g_notification_set_priority(gnotification, G_NOTIFICATION_PRIORITY_HIGH) }
        if let sessionID = notice.sessionID, !sessionID.isEmpty {
            g_notification_set_default_action_and_target_value(
                gnotification, "app.open-session", g_variant_new_string(sessionID))
        }
        if let decision = notice.decision {
            for action in notice.face.category.actions {
                let payload = DecisionPayload(
                    profileID: decision.profileID, identifier: decision.identifier,
                    approve: action.id == AlertCategory.approveActionID,
                    permission: decision.permission)
                guard let encoded = try? JSONEncoder().encode(payload) else { continue }
                g_notification_add_button_with_target_value(
                    gnotification, action.title, "app.permission-decision",
                    g_variant_new_string(String(decoding: encoded, as: UTF8.self)))
            }
        }
        g_application_send_notification(app, notice.identifier, gnotification)
        g_object_unref(gnotification.map { UnsafeMutableRawPointer($0) })
    }

    static var anyWindowActive: Bool {
        guard let list = gtk_window_list_toplevels() else { return false }
        defer { g_list_free(list) }
        var node: UnsafeMutablePointer<GList>? = list
        while let current = node {
            if let raw = current.pointee.data, gtk_window_is_active(ptr(raw)) != 0 { return true }
            node = current.pointee.next
        }
        return false
    }

    /// An approval or question notice left standing after it was answered is a lie the user
    /// taps into and finds nothing.
    func withdraw(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        ActivityInbox.withdraw(identifiers)
        for identifier in identifiers {
            raised[identifier] = nil
            if let id = daemonID.removeValue(forKey: identifier) {
                standing[id] = nil
                tailscode_desktop_notify_close(id)
            }
        }
        guard let app = application else { return }
        for identifier in identifiers {
            g_application_withdraw_notification(app, identifier)
        }
    }

    /// A time the person asked to be told about. It is theirs from the moment they set it, so it
    /// is raised whether or not a window of this app is in front, and under neither switch.
    func raiseClockAlarm(id: String, title: String, body: String) {
        publish(
            Outgoing(
                title: title, lines: [body], face: .turnEnded, picture: nil,
                identifier: "clock.\(id)", sound: NotificationPlate.sound(.turnEnded),
                category: NotificationPlate.category(.turnEnded), resident: false, timeout: -1,
                urgency: 1))
    }

    /// A model a server just published on a line the person uses, or one they hold that it stopped
    /// offering. It answers to neither notification switch: it is raised once per line, only while
    /// the window is not in front, and a click opens the party on the line.
    func raiseModelNews(_ item: ModelNewsItem, server: String) {
        let words = item.notice(server: server)
        publish(
            Outgoing(
                title: words.title, lines: [words.body],
                face: item.kind == .gone ? .turnFailed : .turnEnded, picture: nil,
                identifier: Self.modelNewsPrefix + item.id, sound: NotificationPlate.sound(.turnEnded),
                category: NotificationPlate.category(.turnEnded), resident: false, timeout: -1,
                urgency: 1))
    }

    /// What went wrong when words typed into a notice could not be sent, with the words, so the
    /// person has them back to send again.
    func reportUnsent(title: String, words: String) {
        publish(
            Outgoing(
                title: title, headline: Localized.text("Couldn't send"), lines: [words],
                face: .turnFailed, picture: nil, identifier: "unsent", sound: "dialog-warning",
                category: "device.error", resident: false, timeout: -1, urgency: 1))
    }

    /// The words typed into the test notice, shown back: proof that a reply made it from the
    /// desktop's field to this app.
    private func raiseEcho(_ words: String) {
        publish(
            Outgoing(
                title: "Tailscode", lines: [words], face: .turnEnded, picture: nil,
                identifier: "test-reply", sound: NotificationPlate.sound(.turnEnded),
                category: NotificationPlate.category(.turnEnded), resident: false, timeout: -1,
                urgency: 1))
    }

    /// Proves the whole delivery path from Preferences (daemon, face, sound, body, the reply
    /// field), which is otherwise only observable by backgrounding the window and waiting for a
    /// real turn.
    func sendTest() {
        let reading = NoticeReading(
            headline: NoticeReader.sentence(Localized.text("finished")),
            facts: ["12s", Localized.text("%lld tools", 3), "+24 −6"],
            excerpt: Localized.text(
                "Notifications are working. This is what a finished turn looks like."),
            replyPlaceholder: Localized.text("Message your agent…"))
        publish(
            Outgoing(
                title: "Tailscode", headline: reading.headline, facts: reading.facts,
                lines: reading.rest, face: .turnEnded, picture: nil, identifier: "test",
                replyPlaceholder: reading.replyPlaceholder, isTest: true,
                sound: NotificationPlate.sound(.turnEnded),
                category: NotificationPlate.category(.turnEnded), resident: false, timeout: -1,
                urgency: 1))
    }

    private var application: UnsafeMutablePointer<GApplication>? {
        guard let raw = UnsafeMutableRawPointer(bitPattern: appBits) else { return nil }
        return ptr(raw)
    }
}
