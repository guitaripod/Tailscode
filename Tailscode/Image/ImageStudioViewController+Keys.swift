import TailscodeCore
import UIKit

/// What the keys come to on the pictures' screen.
extension ImageStudioViewController {
    /// Another of what is on the stage, whatever stands there: the same render asked for once more,
    /// one that failed tried again, a picture painted afresh, or the words when there is nothing else.
    func again() {
        switch desk.stage {
        case .making(let job, _): studio.again(job.ask)
        case .failed(let job, _): studio.retry(job)
        case .showing(let exhibit): studio.again(exhibit)
        case .empty: render(1)
        }
    }

    /// Takes what is on the stage away: a render is stopped, one that failed is put away, and a
    /// picture is hidden, which can be undone.
    func removeFromStage() {
        if let job = desk.watched {
            if !job.isOut { studio.putAway(job) } else if job.canStop { studio.stop(job) }
        } else if let exhibit = stood {
            exhibit.cloud == nil ? hide(exhibit) : askToDelete(exhibit)
        }
    }

    /// Closes the topmost thing: a rewrite being written, then the words, then the gallery, then the studio. What is
    /// being painted goes on.
    func escape() {
        if rewriting != nil { return giveBackTyped() }
        guard promptView.isFirstResponder else {
            return shelf.rack.isOpen ? shelf.rack.setOpen(false) : dismiss(animated: true)
        }
        putKeyboardAway()
        setNeedsFocusUpdate()
    }

    /// A picture from anywhere is something to start from. Words with nowhere to go go into the brief.
    func pasteAnything() {
        let isWords = !PhoneClipboard.holdsPicture(.general)
        guard !isWords || UIPasteboard.general.hasStrings else { return }
        if isWords { promptView.becomeFirstResponder() }
        promptView.paste(nil)
    }
}
