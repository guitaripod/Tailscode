import TailscodeCore

/// The keys the Studio answers while it is in front, named once so the Mac's menu bar, an iPad's, the
/// handlers behind both and the checks in `--selftest` read the same table.
enum StudioKey: String, CaseIterable, Sendable {
    case generate
    case several
    case stop
    case enhance
    case again
    case imageLane
    case videoLane
    case previousTile
    case nextTile
    case save
    case editThis
    case open
    case copy
    case remove
    case close

    /// The character the key is spelled with and the modifiers it needs. The arrows are the
    /// characters AppKit names them by; UIKit has names of its own for those and for Escape.
    var chord: (key: String, command: Bool, shift: Bool) {
        switch self {
        case .generate: return ("\r", true, false)
        case .several: return ("\r", true, true)
        case .stop: return (".", true, false)
        case .enhance: return ("e", true, false)
        case .again: return ("r", true, true)
        case .imageLane: return ("1", true, false)
        case .videoLane: return ("2", true, false)
        case .previousTile: return ("\u{F702}", false, false)
        case .nextTile: return ("\u{F703}", false, false)
        case .save: return ("s", true, false)
        case .editThis: return ("e", true, true)
        case .open: return (" ", false, false)
        case .copy: return ("c", true, false)
        case .remove: return ("\u{8}", false, false)
        case .close: return ("\u{1B}", false, false)
        }
    }

    /// What it does, in the words the picture lane's own controls use.
    var title: String {
        switch self {
        case .generate: return ImageGenWords.renderTitle(mode: .generate)
        case .several: return ImageGenJobWords.several(ImageGenAction.severalCount)
        case .stop: return ImageGenWords.stopTitle
        case .enhance: return ImageGenWords.enhanceTitle
        case .again: return ImageGenAction.again.title
        case .imageLane: return Localized.text("Image")
        case .videoLane: return Localized.text("Video")
        case .previousTile: return Localized.text("Previous Picture")
        case .nextTile: return Localized.text("Next Picture")
        case .save: return ImageGenAction.save.title
        case .editThis: return ImageGenAction.reference.phoneTitle
        case .open: return ImageGenAction.open.title
        case .copy: return ImageGenAction.copy.title
        case .remove: return ImageGenAction.hide.title
        case .close: return ImageGenSurface.dismissTitle
        }
    }

    /// The same for a clip: the keys are one table, and the verb a key stands for is the lane's. Space
    /// opens a picture at full size, and plays or pauses a clip.
    var clipTitle: String {
        switch self {
        case .generate: return Localized.text("Render")
        case .previousTile: return Localized.text("Previous Clip")
        case .nextTile: return Localized.text("Next Clip")
        case .editThis: return ForgeWords.extendTitle
        case .open: return Localized.text("Play or Pause")
        case .remove: return ImageGenAction.discard.title
        default: return title
        }
    }
}
