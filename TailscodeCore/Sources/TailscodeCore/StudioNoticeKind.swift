import Foundation

/// The kinds of notice the Studio raises, told apart by what each can answer. An Apple device files
/// them once, so a notice there still has its buttons after the app that raised it was closed; a Linux
/// desktop asks the app that raised one, which takes its notices down as it goes.
///
/// They have a file of their own because a phone's notification service files the same set the app does,
/// and is built from a handful of Core's files rather than from all of it.
public enum StudioNoticeKind: String, Sendable, CaseIterable {
    case picture = "tailscode.studio.picture"
    case pictures = "tailscode.studio.pictures"
    case failed = "tailscode.studio.failed"
    case clip = "tailscode.studio.clip"
    /// One the cloud painted. It offers no other like it: that would be counted, and a notice is no place to say so.
    case cloud = "tailscode.studio.cloud"
    /// One the cloud will not make as it is asked for, or not now, which asking again changes nothing about.
    case refused = "tailscode.studio.refused"

    public var answers: [Answer] {
        switch self {
        case .picture: return [.save, .again, .edit]
        case .failed: return [.retry]
        case .cloud: return [.save, .edit]
        case .pictures, .clip, .refused: return []
        }
    }

    /// What it says where the words themselves are kept from view, as on the lock screen of a phone set
    /// to hide them.
    public var hidden: String {
        switch self {
        case .picture, .pictures, .cloud: return Localized.text("Picture ready")
        case .failed, .refused: return Localized.text("A picture did not arrive")
        case .clip: return Localized.text("Clip ready")
        }
    }

    /// What a notice offers without the app being opened first. One about a single picture offers what a
    /// hand reaches for next; one about several does not say which, so it only opens.
    public enum Answer: String, Sendable, CaseIterable {
        case save
        case again
        case edit
        case retry

        public var title: String {
            switch self {
            case .save: return Localized.text("Save")
            case .again: return Localized.text("Again")
            case .edit: return Localized.text("Edit this")
            case .retry: return Localized.text("Try again")
            }
        }

        public var symbol: String {
            switch self {
            case .save: return "square.and.arrow.down"
            case .again, .retry: return "arrow.triangle.2.circlepath"
            case .edit: return "photo.badge.plus"
            }
        }

        /// Whether pressing it is a way of opening the app: the brief has to be in front of somebody who
        /// is about to change it.
        public var opensApp: Bool { self == .edit }
    }
}
