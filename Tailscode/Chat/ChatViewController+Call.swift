import MidgarCore
import TailscodeCore
import CodingAgentKit
import UIKit

extension ChatViewController {
    /// What the call needs of this screen and nothing else: the conversation as it stands, the same
    /// send path a typed message takes, the ordinary stop, and somewhere to present and to say
    /// things.
    var callHost: ChatCallController.Host {
        ChatCallController.Host(
            presenter: { [weak self] in self },
            state: { [weak self] in self?.viewModel.state ?? ConversationState() },
            sending: { [weak self] in self?.viewModel.optimisticThinking ?? false },
            title: { [weak self] in self?.navDisplayTitle ?? "" },
            deliver: { [weak self] text in self?.sendSpoken(text) ?? false },
            stopTurn: { [weak self] in self?.viewModel.abort() },
            toast: { [weak self] message in self?.presentToast(message, duration: 5) },
            dismissKeyboard: { [weak self] in self?.view.endEditing(true) },
            barItemsChanged: { [weak self] in self?.refreshCallBarItem() },
            seatDock: { [weak self] dock in self?.seatCallDock(dock) })
    }

    /// What the voice heard goes out exactly as typed words do — pending ink, queue, marks — with
    /// the chat's current model and effort, and leaves the draft in the composer alone.
    private func sendSpoken(_ text: String) -> Bool {
        userScrolledUp = false
        animateNextRender = true
        viewModel.send(text)
        return true
    }

    private func seatCallDock(_ dock: CallDockView) {
        composerAccessories.addArrangedSubview(dock)
        dock.widthAnchor.constraint(equalTo: composerAccessories.widthAnchor).isActive = true
    }

    private func refreshCallBarItem() {
        guard navigationItem.rightBarButtonItems != nil || toolbarItems != nil else { return }
        applyBarItems()
    }
}
