import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// The person's other chats in the box (docs/chat-links.md): what the `@` list offers, what a pasted
/// session ID becomes, and what a chat's chip opens to.
extension ChatViewController {
    /// Every chat this device lists, with who is working where a server said so.
    nonisolated static var listedChats: [SessionEntry] { SessionListCache.live ?? SessionListCache.load() }

    /// The chats section of the `@` list for the letters typed.
    func chatSection(_ answer: PeerMentionAnswer) -> [SlashCommandSection] {
        guard !answer.chats.isEmpty else { return [] }
        return [SlashCommandSection(title: String(localized: "CHATS"), commands: answer.chats.map(chatCommand))]
    }

    private func chatCommand(_ row: PeerMentionRow) -> SlashCommand {
        let candidate = row.candidate
        let chip = candidate.chip
        let pickable = candidate.pickable
        return SlashCommand(
            id: "chat:\(chip.server.id):\(chip.chat?.sessionID ?? "")", keywords: [], title: candidate.title,
            subtitle: candidate.note(), symbol: "bubble.left.fill", highlight: row.highlight,
            tint: Theme.Color.modelIdentity(PeerReading.chip(chip)), dimmed: !pickable,
            face: MarkLook.maker(id: chip.model, name: chip.faceName), working: candidate.standing?.working == true
        ) { [weak self] in
            guard pickable else {
                self?.presentToast(candidate.note())
                return
            }
            self?.acceptPeer(candidate)
        }
    }

    /// A paste that names one of the person's chats by its session ID goes in as that chat's chip,
    /// with the words round it kept. False for any other words, which go in as they are.
    func composerTakesChat(_ text: String) -> Bool {
        guard viewModel.backend.capabilities.supportsChatLinks, ChatLinkPaste.mayName(text, among: Self.listedChats)
        else { return false }
        let chats = PeerCandidates.chats(Self.listedChats, servers: peerServers(), asking: viewModel.session.id)
        guard let pieces = ChatLinkPaste.read(text, chats: chats) else { return false }
        composer.deleteSelection()
        for (index, piece) in pieces.enumerated() {
            switch piece {
            case .words(let words): composer.insertText(words)
            case .chat(let chat):
                composer.placeChip(
                    chat.chip, replacing: composer.textView.selectedRange, spaced: index == pieces.count - 1)
            }
        }
        Theme.Haptics.selection()
        MidgarLog.info("chat link: a pasted ID became a chip", category: .ui)
        return true
    }

    /// A chat's chip opens to the chat, or comes out of the box: there is nothing else to choose.
    func chatChipMenu(_ chip: PeerChip, chat: PeerChatRef, at index: Int) -> UIMenu {
        UIMenu(
            title: [chip.name, chip.machineMark].compactMap { $0 }.joined(separator: " · "),
            children: [
                UIAction(title: String(localized: "Open chat"), image: UIImage(systemName: "bubble.left.and.bubble.right")) {
                    [weak self] _ in self?.openLinkedChat(chat.sessionID)
                },
                UIAction(title: String(localized: "Remove"), image: UIImage(systemName: "xmark"), attributes: .destructive) {
                    [weak self] _ in self?.composer.removeChip(at: index)
                },
            ])
    }

    /// A chat somewhere started or stopped working: the ring on its chip and the line over the box
    /// say so while they stand there.
    @objc func linkedChatsMoved() {
        guard composer.chips.contains(where: { $0.chat != nil }) else { return }
        refreshPeerLines()
    }

    func openLinkedChat(_ sessionID: String?) {
        guard let url = sessionID.flatMap(SceneRouting.sessionURL) else { return }
        PendingRoute.deliver(url)
    }
}
