import TailscodeCore
import UIKit

extension ChatViewController: PadHost {
    var padContext: PadContext { .chat }

    var padCan: Set<PadAction> {
        var can: Set<PadAction> = [.write, .search]
        if findVisible || facePanel != nil { can.insert(.back) }
        if composer.dictation.face.isTakeable || composer.dictation.isOpen { can.insert(.talk) }
        if composer.isEditing || padDraft != nil { can.insert(.send) }
        if viewModel.isBusy { can.insert(.stop) }
        if fabShown || pendingPermission != nil || pendingQuestion != nil { can.insert(.newest) }
        if padNeighbours.count > 1 { can.formUnion([.previous, .next]) }
        can.formUnion([.model, .moreEffort, .lessEffort])
        return can
    }

    var padHome: UIView? { composer.textView }
    var padFloor: UIView? { composer }
    var padDraft: UIView? { composer.currentText.isEmpty ? nil : composer }

    func padRun(_ action: PadAction) -> Bool {
        switch action {
        case .back:
            guard findVisible || facePanel != nil else { return false }
            return performKeyAction(.leaveInsert)
        case .write: return performKeyAction(.insert)
        case .send: composer.triggerSend()
        case .stop: return performKeyAction(.stop)
        case .search: return performKeyAction(.findInConversation)
        case .model: return performKeyAction(.modelDial)
        case .moreEffort: return performKeyAction(.effortHotter)
        case .lessEffort: return performKeyAction(.effortColder)
        case .newest: jumpToNewest()
        case .previous, .next: return stepChat(by: action == .next ? 1 : -1)
        default: return false
        }
        return true
    }

    func padBegin(_ action: PadAction) {
        guard action == .talk, !composer.dictation.isOpen else { return }
        composer.dictation.toggleFromKeyboard()
    }

    func padEnd(_ action: PadAction, _ ending: PadEnding) {
        guard action == .talk else { return }
        composer.dictation.padEnd(ending)
    }

    func padWillScroll(_ page: UIScrollView, up: Bool) {
        guard page === collectionView else { return }
        if up { userScrolledUp = true } else if isNearBottom() { userScrolledUp = false }
    }

    /// The chats of the list in the order it has them, which the shoulders step through.
    private var padNeighbours: [SessionEntry] {
        ((splitViewController as? WorkspaceSplitViewController)?.home.viewModel.entries ?? []).filter {
            !ArchivedChatStore.contains(profileID: $0.profileID, sessionID: $0.session.id)
        }
    }

    private func stepChat(by step: Int) -> Bool {
        guard let home = (splitViewController as? WorkspaceSplitViewController)?.home else { return false }
        let chats = padNeighbours
        guard let at = chats.firstIndex(where: { $0.session.id == sessionID }), chats.indices.contains(at + step) else { return false }
        home.land(on: chats[at + step])
        return true
    }
}

extension HomeViewController: PadHost {
    var padContext: PadContext { .list }

    var padCan: Set<PadAction> {
        var can: Set<PadAction> = [.model, .moreEffort, .lessEffort]
        if composerBar.dictation.face.isTakeable || composerBar.dictation.isOpen { can.insert(.talk) }
        if composerBar.isEditing || padDraft != nil { can.insert(.send) }
        return can
    }

    var padFloor: UIView? { composerBar }
    var padDraft: UIView? { composerBar.currentText.isEmpty ? nil : composerBar }

    func padRun(_ action: PadAction) -> Bool {
        switch action {
        case .send: composerBar.triggerSend()
        case .model: return performKeyAction(.modelDial)
        case .moreEffort: return performKeyAction(.effortHotter)
        case .lessEffort: return performKeyAction(.effortColder)
        default: return false
        }
        return true
    }

    func padBegin(_ action: PadAction) {
        guard action == .talk, !composerBar.dictation.isOpen else { return }
        composerBar.dictation.toggleFromKeyboard()
    }

    func padEnd(_ action: PadAction, _ ending: PadEnding) {
        guard action == .talk else { return }
        composerBar.dictation.padEnd(ending)
    }
}

extension DictationController {
    /// The button that talks came up, or another one was pressed under it.
    func padEnd(_ ending: PadEnding) {
        guard isOpen else { return }
        switch ending {
        case .released, .cut: toggleFromKeyboard()
        case .sent: _ = stopAndSend()
        case .takenBack: _ = escape()
        }
    }
}

extension PermissionCell: PadAsking {
    func padDeny() { denyTapped() }
}

extension QuestionCell: PadAsking {
    func padDeny() { skipTapped() }
}
