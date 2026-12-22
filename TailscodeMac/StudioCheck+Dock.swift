import AppKit
import TailscodeCore

extension StudioCheck {
    /// What a paste into the words is taken for, off a pasteboard of its own: the one everybody shares
    /// belongs to whoever copied last.
    static func pastedWords(_ expect: (Bool, String) -> Void) {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let picture = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { frame in
            NSColor.systemTeal.setFill()
            frame.fill()
            return true
        }
        let pixels = picture.tiffRepresentation ?? Data()
        func copied(_ words: NSAttributedString?) {
            board.clearContents()
            board.declareTypes([.tiff, .rtfd], owner: nil)
            board.setData(pixels, forType: .tiff)
            let whole = NSRange(location: 0, length: words?.length ?? 0)
            words.flatMap { $0.rtfd(from: whole, documentAttributes: [:]) }.map {
                _ = board.setData($0, forType: .rtfd)
            }
        }
        copied(NSAttributedString(string: "cells one and two"))
        expect(StudioDrop.isWords(board), "words copied with a picture of themselves are words")
        copied(nil)
        expect(!StudioDrop.isWords(board) && StudioDrop.accepts(board), "a picture by itself is a picture")
        let inside = FileWrapper(regularFileWithContents: pixels)
        inside.preferredFilename = "picture.tiff"
        copied(NSAttributedString(attachment: NSTextAttachment(fileWrapper: inside)))
        expect(!StudioDrop.isWords(board), "and so is one a browser wrapped in styled text with nothing written in it")
    }

    /// Another pass at a paragraph puts the last one away and has the next a moment later, while the card
    /// is still on its way out. An animation tells of its end through the main queue, which the selftest
    /// holds for as long as it runs, so the ends are said here.
    static func anotherPass(_ expect: (Bool, String) -> Void) {
        let helper = ImageGenHelper(address: "http://127.0.0.1:1", model: "check")
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 240), styleMask: .borderless,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let card = StudioRewriteCard()
        card.frame = window.contentView?.bounds ?? .zero
        window.contentView?.addSubview(card)
        card.isHidden = false
        card.show(ImageGenRewriteDraft(original: "a cat", written: "A cat on a roof.", phase: .landed, helper: helper))
        card.dismiss(animated: true)
        card.show(ImageGenRewriteDraft(original: "a cat", helper: helper))
        RunLoop.current.run(until: Date().addingTimeInterval(StudioTheme.rewriteRise + 0.25))
        card.finishLeaving()
        expect(!card.isHidden && card.alphaValue == 1, "a card asked for again while it leaves is there to be read")
        card.dismiss(animated: true)
        RunLoop.current.run(until: Date().addingTimeInterval(StudioTheme.rewriteRise + 0.25))
        expect(card.alphaValue == 0, "one nobody asked for again fades")
        card.finishLeaving()
        expect(card.isHidden && card.alphaValue == 1, "and is gone, ready for the next")
    }

    /// A pane is the same pane after a relaunch, and what it had asked for finds it by that name.
    static func paneNames(_ expect: (Bool, String) -> Void) {
        let pane = PaneID()
        let endpoint = ImageGenEndpoint(host: "127.0.0.1")
        let before = DrawSlotView(endpoint: endpoint, pane: pane).owner
        let after = DrawSlotView(endpoint: endpoint, pane: pane).owner
        expect(before == after && before == ImageGenQueue.owner(of: pane), "a pane that paints keeps its name")
        expect(
            DrawSlotView(endpoint: endpoint, pane: PaneID()).owner != before,
            "and shares it with no other")
    }
}
