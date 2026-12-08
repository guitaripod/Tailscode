import UserNotifications

#if !NOTICE_EXTENSION
    import TailscodeCore
#endif

/// Dresses a notification for a notice: its words, where it files, how loudly it may interrupt,
/// how much it matters beside the others, and the face on it.
///
/// One function, used by the app for the notices it raises itself and by the notification service
/// for the ones a bridge pushes, so a turn ending reads the same whichever machine noticed it
/// first. Everything here is a property of the content; nothing talks to the network.
enum NoticeContent {
    /// - Parameters:
    ///   - title: the chat's name, or nil to keep the title the content already has.
    ///   - category: a category other than the kind's own, for a question whose options are
    ///     buttons.
    static func dress(
        _ content: UNMutableNotificationContent, as wire: NoticeWire, title: String? = nil,
        sessionID: String? = nil, profileID: String? = nil, category: String? = nil,
        withFace: Bool = true
    ) {
        let reading = NoticeWords.reading(wire)
        let presentation = NoticePresentation.of(wire)
        if let title, !title.isEmpty { content.title = title }
        content.title = SessionTitle.plain(content.title)
        content.subtitle = reading.lead
        content.body = carriedBody(wire, keeping: content.body)
        content.categoryIdentifier = category ?? presentation.category
        content.relevanceScore = presentation.relevance
        content.interruptionLevel = level(presentation.interruption)
        if content.sound == nil { content.sound = .default }
        var userInfo = content.userInfo
        if let sessionID, !sessionID.isEmpty {
            content.threadIdentifier = sessionID
            userInfo["sessionID"] = sessionID
        }
        if let profileID { userInfo["profileID"] = profileID }
        if let value = wire.userInfoValue() { userInfo[NoticeWire.key] = value }
        content.userInfo = userInfo
        if withFace, content.attachments.isEmpty,
            let face = NoticeFace.attachment(for: presentation, glyph: wire.glyph)
        {
            content.attachments = [face]
        }
    }

    /// The line a notice wears under its lead: the wire's own words when it has them, and what the
    /// app or the bridge already wrote when it does not — never nothing.
    /// Shared with the Missed list so a row says what its banner said.
    static func carriedBody(_ wire: NoticeWire, keeping carried: String) -> String {
        let reading = NoticeWords.reading(wire)
        let rest = (reading.rest.isEmpty && !reading.touched.isEmpty ? [reading.touched] : reading.rest)
            .joined(separator: "\n")
        if !rest.isEmpty { return rest }
        if !carried.isEmpty { return carried }
        return reading.lead.isEmpty ? NoticePresentation.of(wire).hiddenBody : reading.lead
    }

    private static func level(_ interruption: NoticePresentation.Interruption)
        -> UNNotificationInterruptionLevel
    {
        switch interruption {
        case .passive: return .passive
        case .active: return .active
        case .timeSensitive: return .timeSensitive
        }
    }
}
