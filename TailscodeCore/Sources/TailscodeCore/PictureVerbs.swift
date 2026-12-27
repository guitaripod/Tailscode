import CodingAgentKit
import Foundation

/// What a picture in the transcript can be asked to do where it stands, named once.
///
/// Copying or saving a picture used to mean opening the viewer on the desktops, and on the phone a
/// strip of pictures answered a long press with the row's menu, whose Copy copied filenames. A
/// lone picture and every tile of a strip now answer alike, and a client offers the verbs its
/// platform has in the order given here.
public enum PictureVerb: String, Sendable, CaseIterable {
    case open
    case copy
    case saveToDownloads
    case saveToPhotos
    case saveToFiles
    case share
    case copyPath
    case copyLink
    case openInBrowser
    case editInStudio
    case animateInStudio

    /// What the verb takes the picture to the Studio for, or nil for one that stays where it is.
    public var errand: StudioErrand? {
        switch self {
        case .editInStudio: return .edit
        case .animateInStudio: return .animate
        default: return nil
        }
    }

    public var title: String {
        switch self {
        case .open: return Localized.text("Open")
        case .copy: return Localized.text("Copy image")
        case .saveToDownloads: return Localized.text("Save to Downloads")
        case .saveToPhotos: return Localized.text("Save to Photos")
        case .saveToFiles: return Localized.text("Save to Files")
        case .share: return Localized.text("Share")
        case .copyPath: return Localized.text("Copy path")
        case .copyLink: return Localized.text("Copy link")
        case .openInBrowser: return Localized.text("Open in browser")
        case .editInStudio: return StudioErrand.edit.title
        case .animateInStudio: return StudioErrand.animate.title
        }
    }

    /// The symbol a client with SF Symbols draws beside the verb.
    public var symbol: String {
        switch self {
        case .open: return "arrow.up.left.and.arrow.down.right"
        case .copy: return "doc.on.doc"
        case .saveToDownloads: return "arrow.down.to.line"
        case .saveToPhotos: return "square.and.arrow.down"
        case .saveToFiles: return "folder"
        case .share: return "square.and.arrow.up"
        case .copyPath: return "point.topleft.down.to.point.bottomright.curvepath"
        case .copyLink: return "link"
        case .openInBrowser: return "safari"
        case .editInStudio: return StudioErrand.edit.symbol
        case .animateInStudio: return StudioErrand.animate.symbol
        }
    }
}

public enum PictureVerbs {
    /// A desktop's menu on a picture: open it, take it, keep it, where it came from, which is
    /// the path an agent knows it by or the web address it was shown from, and what the Studio
    /// can make of it.
    public static func pointer(for picture: FileReference) -> [PictureVerb] {
        [.open, .copy, .saveToDownloads] + (picture.path != nil ? [.copyPath] : []) + web(picture) + studio
    }

    /// The phone's menu on a picture, which a tap already opens.
    public static func touch(for picture: FileReference?) -> [PictureVerb] {
        [.saveToPhotos, .copy] + (picture.map(web) ?? []) + [.saveToFiles, .share] + studio
    }

    /// The verbs that take a picture to the Studio, which a menu keeps in a section of their own.
    public static let studio: [PictureVerb] = [.editInStudio, .animateInStudio]

    private static func web(_ picture: FileReference) -> [PictureVerb] {
        WebPicture.address(of: picture) != nil ? [.copyLink, .openInBrowser] : []
    }
}
