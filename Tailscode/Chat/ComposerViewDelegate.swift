import TailscodeCore
import UIKit

@MainActor
protocol ComposerViewDelegate: AnyObject {
    func composerDidSend(_ text: String)
    func composerTextDidChange(_ text: String)
    func composerDidLongPressSend(from view: UIView)
    func composerDidPasteLargeText(_ text: String)
    /// Whether words just put in name one of the person's chats, which then stands in the box as its
    /// chip.
    func composerTakesChat(_ text: String) -> Bool
    /// Pictures and files on the pasteboard, pasted into the box. A screenshot is the commonest
    /// thing a phone has in hand, and making someone save it to Photos and pick it back up through
    /// the attach menu is a detour the clipboard already answered; a PDF copied in Files is the
    /// same.
    func composerDidPasteThings(_ providers: [NSItemProvider])
    /// Built when the attach menu opens, so it always reflects what the model
    /// selected right now can actually accept.
    func composerAttachOptions() -> [UIMenuElement]
    func composerDidTapStop()
    func composerDidBeginEditing()
    /// The caret moved without the words changing, which is enough to walk into or out of a
    /// file's name.
    func composerSelectionDidChange()
    /// The last thing this person sent here, offered back from the empty box's own menu.
    func composerLastPrompt() -> String?
    func composerDidAskForLastPrompt()
    func composerDidAcceptPrediction()
    func composerDidDismissPrediction()
    /// A model chip was placed, changed or taken out, so the lines above the box are read again.
    func composerChipsDidChange()
    /// The box is about to empty for a send; these are the models it mentioned, in order.
    func composerWillSend(chips: [PeerChip])
    /// What a tap on a chip offers: its role, its level, copies, and taking it out.
    func composerChipMenu(at index: Int) -> UIMenu?
    /// Whether the chips in the box, or a file still being fetched, hold the send back, said and
    /// shown by the delegate.
    func composerRefusesSend() -> Bool
}
