import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore

/// The person's other chats in the box (docs/chat-links.md): what a pasted session ID becomes, what a
/// chat's chip opens to, and the ring it wears while the chat works.
extension ComposerView {
    /// A paste that names one of the person's chats by its session ID goes in as that chat's chip,
    /// with the words round it kept. False for any other words, which go in as they are.
    func pasteLinksChat(_ text: String) -> Bool {
        guard leadLinksChats, ChatLinkPaste.mayName(text, among: listedChats()) else { return false }
        let chats = PeerCandidates.chats(listedChats(), servers: peerCatalogs(), asking: entry?.session.id)
        guard let pieces = ChatLinkPaste.read(text, chats: chats) else { return false }
        dismissMention()
        for (index, piece) in pieces.enumerated() {
            switch piece {
            case .words(let words): editor.insertAtCaret(words)
            case .chat(let chat):
                place(chat.chip, replacing: editor.chipTextView.selectedRange(), spaced: index == pieces.count - 1)
            }
        }
        MidgarLog.info("chat link: a pasted ID became a chip", category: .ui)
        return true
    }

    /// Whether a chat with a chip in this box started or stopped working since the lines over it were
    /// drawn, asked whenever the listing moves.
    func linkedChatsMoved() {
        guard editorChips.contains(where: { $0.chat != nil }) else { return }
        refreshPeers()
    }

    /// A chat's chip opens to the chat, or comes out of the box: there is nothing else to choose.
    func chatChipMenu(_ chip: PeerChip, chat: PeerChatRef, at location: Int) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let title = NSMenuItem(
            title: [chip.name, chip.machineMark].compactMap { $0 }.joined(separator: " · "), action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(ChipMenuItem(title: Localized.text("Open chat")) { ChatLinkDoor.open(chat.sessionID) })
        menu.addItem(
            ChipMenuItem(title: Localized.text("Remove")) { [weak self] in
                self?.editor.removeChip(at: location)
            })
        return menu
    }
}

/// The way to a chat somebody named, in the window that holds the chats.
@MainActor
enum ChatLinkDoor {
    static func open(_ sessionID: String) {
        guard !sessionID.isEmpty else { return }
        (NSApp.delegate as? AppDelegate)?.main?.openSession(withID: sessionID)
    }
}
