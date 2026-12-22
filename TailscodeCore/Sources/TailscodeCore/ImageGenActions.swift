import Foundation

/// What a finished picture can be made to do. These are the reason the surface is a place rather
/// than a button: a render that lands and then needs a file manager, a browser and a terminal to
/// be worth anything is a render nobody keeps.
///
/// The order is the order a hand reaches for them: the ones that get the picture out of the app
/// first, then the ones that make another, then the ones that tidy the shelf.
public enum ImageGenAction: String, Sendable, Equatable, CaseIterable {
    case save
    case share
    case copy
    case open
    case again
    case several
    case reference
    case recall
    /// Take a picture off this device's shelf. The file is the machine's and stays there.
    case hide
    case unhide
    /// The same for a clip, whose file is the machine's too.
    case discard
    /// Put the picture on the stage without opening it — a deliberate choice, offered where a
    /// tap opens the picture instead so that tapping never decides what the next render is about.
    case stage

    /// How many pictures "more like this" asks for.
    public static let severalCount = 4

    public var title: String {
        switch self {
        case .save: return Localized.text("Save…")
        case .share: return Localized.text("Share")
        case .copy: return Localized.text("Copy")
        case .open: return Localized.text("Open")
        case .again: return Localized.text("Again")
        case .several: return Localized.text("%@ more like this", "\(Self.severalCount)")
        case .reference: return Localized.text("Use as reference")
        case .recall: return Localized.text("Use its words")
        case .hide: return Localized.text("Hide")
        case .unhide: return Localized.text("Put back on the shelf")
        case .discard: return Localized.text("Remove")
        case .stage: return Localized.text("Show on stage")
        }
    }

    /// The same verb on a phone, where saving means the photo library and the sheet says where
    /// else a picture can go.
    public var phoneTitle: String {
        switch self {
        case .save: return Localized.text("Save")
        case .reference: return Localized.text("Edit this")
        default: return title
        }
    }

    public var symbol: String {
        switch self {
        case .save: return "square.and.arrow.down"
        case .share: return "square.and.arrow.up"
        case .copy: return "doc.on.doc"
        case .open: return "arrow.up.left.and.arrow.down.right"
        case .again: return "arrow.triangle.2.circlepath"
        case .several: return "square.grid.2x2"
        case .reference: return "photo.badge.plus"
        case .recall: return "text.badge.plus"
        case .hide: return "eye.slash"
        case .unhide: return "eye"
        case .discard: return "trash"
        case .stage: return "rectangle.stack"
        }
    }

    public var glyph: String {
        switch self {
        case .save: return "↓"
        case .share: return "↗"
        case .copy: return "⧉"
        case .open: return "⤢"
        case .again: return "↻"
        case .several: return "⊞"
        case .reference: return "+"
        case .recall: return "¶"
        case .hide: return "◌"
        case .unhide: return "◉"
        case .discard: return "✕"
        case .stage: return "◧"
        }
    }

    /// What the control promises before it is pressed, which is the whole difference between a
    /// row of icons and a row of verbs somebody can trust.
    public var hint: String {
        switch self {
        case .save: return Localized.text("Write the picture somewhere of your own")
        case .share: return Localized.text("Hand the picture to another app or person")
        case .copy: return Localized.text("Put the picture on the clipboard")
        case .open: return Localized.text("See it at full size")
        case .again:
            return Localized.text("The same words, shape and starting pictures, painted afresh")
        case .several: return ImageGenJobWords.severalHint
        case .reference: return Localized.text("Start the next render from this picture")
        case .recall: return Localized.text("Put its words and settings back in the box, to change them")
        case .hide:
            return Localized.text("Take it off the shelf here. The file stays on the machine.")
        case .unhide: return Localized.text("Show it on the shelf again")
        case .discard:
            return Localized.text(
                "The clip stays on the machine. This only takes it off the stage and the shelf.")
        case .stage: return Localized.text("Put this picture on the stage without opening it")
        }
    }

    /// The one action that destroys something, which a client draws differently and never puts
    /// under a hand reaching for the ones beside it.
    public var isDestructive: Bool { self == .discard }

    /// Everything a picture can be made to do, for a menu. A picture whose file recorded no words
    /// has none to paint again or to put back; a phone opens by a tap, so opening is not a row.
    public static func offered(
        hasWords: Bool, hidden: Bool = false, sharing: Bool, tapOpens: Bool
    ) -> [ImageGenAction] {
        var actions: [ImageGenAction] = [.save]
        if sharing { actions.append(.share) }
        actions.append(.copy)
        if !tapOpens { actions.append(.open) }
        if hasWords { actions += [.again, .several] }
        actions.append(.reference)
        if hasWords { actions.append(.recall) }
        actions.append(hidden ? .unhide : .hide)
        return actions
    }

    /// The ones that are each worth a button of their own beside the picture. The rest are a menu
    /// away, because a row of nine is a row nobody reads.
    public static func buttons(
        hasWords: Bool, sharing: Bool, tapOpens: Bool
    ) -> [ImageGenAction] {
        offered(hasWords: hasWords, sharing: sharing, tapOpens: tapOpens).filter {
            switch $0 {
            case .several, .recall, .hide, .unhide: return false
            default: return true
            }
        }
    }
}

/// Where a reference can come from, in the order a hand reaches: the pictures already on the
/// device, the camera, the file system, whatever was last copied, and the machine's own gallery.
/// A client offers the ones its platform has.
public enum ImageGenReferenceSource: String, Sendable, Equatable, CaseIterable {
    case photos
    case camera
    case files
    case clipboard
    case library

    public var title: String {
        switch self {
        case .photos: return Localized.text("Photo Library")
        case .camera: return Localized.text("Take a Photo")
        case .files: return Localized.text("Choose a File")
        case .clipboard: return Localized.text("Paste")
        case .library: return Localized.text("From the Library")
        }
    }

    public var symbol: String {
        switch self {
        case .photos: return "photo.on.rectangle"
        case .camera: return "camera"
        case .files: return "folder"
        case .clipboard: return "doc.on.clipboard"
        case .library: return "photo.stack"
        }
    }
}
