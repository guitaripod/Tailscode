import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// What a key, a press on a tile and Delete do in an open Studio, on boards put up by hand: no
    /// machine is asked for anything, and what this device has kept is neither read nor written.
    static func checkStudioKeys(
        _ sheet: StudioSheet, expect: (Bool, String) throws -> Void
    ) throws {
        func press(_ letter: Character, control: Bool = true, shift: Bool = false) -> Bool {
            var state: UInt32 = control ? KeyChord.controlMask : 0
            if shift { state |= KeyChord.shiftMask }
            return sheet.handleKey(keyval: UInt32(letter.unicodeScalars.first!.value), state: state)
        }
        func escape() -> Bool { sheet.handleKey(keyval: Keymap.escape, state: 0) }
        try checkRewriteKeys(sheet, expect: expect, press: { press($0) }, escape: escape)
        try checkClipKeys(sheet, expect: expect, press: { press($0) }, escape: escape)
        try checkClipShelf(sheet, expect: expect)
        ForgeRunner.shared.stopDemonstrating()
    }

    /// The helper's paragraph is what stands on top, so it is what goes first.
    private static func checkRewriteKeys(
        _ sheet: StudioSheet, expect: (Bool, String) throws -> Void, press: (Character) -> Bool,
        escape: () -> Bool
    ) throws {
        sheet.show(.image)
        let studio = ImageStudio.shared
        let draft = ImageGenRewriteDraft(
            original: "a cat", written: "A cat on a roof.", phase: .landed,
            helper: ImageGenHelper(address: "http://127.0.0.1:9", model: "demo"))
        studio.draft = draft
        try expect(
            escape() && studio.draft == nil && sheet.capturesKeys,
            "Esc puts the helper's paragraph away and leaves the pictures up")
        studio.draft = draft
        try expect(
            press(".") && studio.draft == nil && sheet.capturesKeys,
            "and so does Ctrl+. with nothing being painted")
    }

    private static func checkClipKeys(
        _ sheet: StudioSheet, expect: (Bool, String) throws -> Void, press: (Character) -> Bool,
        escape: () -> Bool
    ) throws {
        sheet.show(.video)
        guard let pane = sheet.forge else { throw SelfTestFailure("studio sheet: no clips' lane") }
        let runner = ForgeRunner.shared
        pane.demonstrate("rewrite")
        try expect(
            escape() && runner.draft == nil && sheet.capturesKeys,
            "Esc puts the paragraph away in the clips' lane too")

        pane.demonstrate("running")
        try expect(runner.board.isBusy, "a staged render is out")
        try expect(!press("c") && runner.board.isBusy, "Ctrl+C is not a way to stop it")
        try expect(!press("g") && runner.board.isBusy, "and Ctrl+G does not ask for a second one")
        try expect(press("d") == false && press("m") == false, "a clip has no detail and no engine to walk")
        try expect(
            press(".") && !runner.board.isBusy && sheet.capturesKeys,
            "Ctrl+. stops it, and the Studio stays up")
    }

    /// A press on a tile and Delete, with a render out and without one.
    private static func checkClipShelf(
        _ sheet: StudioSheet, expect: (Bool, String) throws -> Void
    ) throws {
        guard let pane = sheet.forge else { throw SelfTestFailure("studio sheet: no clips' lane") }
        let runner = ForgeRunner.shared
        setenv("TAILSCODE_DEMO_FORGE_PORT", "9", 1)
        defer { unsetenv("TAILSCODE_DEMO_FORGE_PORT") }

        pane.demonstrate("running")
        let shelf = pane.shelf.tileIDs
        guard let clip = runner.board.history.first(where: \.isPlayable),
            let failed = runner.board.history.first(where: { !$0.isPlayable })
        else { throw SelfTestFailure("studio sheet: the staged shelf has a clip and one that failed") }
        try expect(shelf.first == StudioShelf.inFlightID, "the render leads the shelf")
        let words = pane.promptText
        pane.choose(tile: failed.id)
        try expect(
            pane.standing?.id == failed.id && pane.shell.cardSummary.contains(failed.detail),
            "one that made no clip says why (\(pane.shell.cardSummary))")
        try expect(pane.promptText == words, "and leaves the words that are being written alone")
        pane.choose(tile: StudioShelf.inFlightID)
        try expect(
            pane.standing == nil && pane.shell.cardSummary == "-" && runner.board.isBusy,
            "the render's own tile gives the stage back to it")
        if tailscode_mpv_available() != 0 {
            pane.choose(tile: clip.id)
            try expect(
                pane.standing?.id == clip.id && runner.board.isBusy,
                "a clip can be watched while another is made")
            pane.choose(tile: StudioShelf.inFlightID)
            try expect(pane.standing == nil, "until the render is asked for again")
        }

        pane.demonstrate("history")
        let before = pane.shelf.tileIDs
        let said = Said()
        pane.onNotice = { line, remedy in said.hear(line, remedy) }
        pane.remove(tile: clip.id)
        settle()
        try expect(!pane.shelf.tileIDs.contains(clip.id), "Delete takes a clip off the shelf")
        try expect(
            said.line == ForgeWords.removedNotice && said.remedy?.title == ImageGenWords.undoTitle,
            "with a line that says so and offers it back (\(said.line ?? "-"))")
        said.remedy?.perform()
        settle()
        try expect(pane.shelf.tileIDs == before, "Undo puts it back where it was")
    }

    /// Lets what was put off to the next turn of the main loop happen now.
    private static func settle() {
        while g_main_context_iteration(nil, 0) != 0 {}
    }

    /// The last line a lane asked to have said, for a check that presses what is offered with it.
    private final class Said: @unchecked Sendable {
        private(set) var line: String?
        private(set) var remedy: StudioRemedy?

        func hear(_ line: String, _ remedy: StudioRemedy?) {
            self.line = line
            self.remedy = remedy
        }
    }
}
