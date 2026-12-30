import AppKit
import MidgarBoard
import MidgarBoardUI
import MidgarCore
import TailscodeCore

/// What only a window can do about a picture in the cloud: ask, sell, take words back and write to me.
extension ImageLane {
    /// Answers the studio for as long as this lane is in a window. One that is in none answers nothing, and the
    /// picture is refused in words instead of waiting for a sheet nobody will see.
    func hearCloud() {
        studio.stepHandler = { [weak self] step in
            guard let self, self.imageStage.window != nil else { return false }
            self.take(step)
            return true
        }
    }

    private var window: NSWindow? { imageStage.window }

    private func take(_ step: CloudStep) {
        switch step {
        case .consent(let then): CloudConsentSheet.present(over: window, agreed: then)
        case .more(let needs, let free, let home, let then):
            CloudBalanceSheet.present(over: window, waiting: .init(needs: needs, free: free, home: home, go: then))
        case .words(let ask):
            studio.recall(ask)
            takeWords()
        case .mistake(let ask, let refusal): askToSend(ask, refusal)
        case .look: MidgarBugBoard.open(writing: CloudReport.look)
        case .computer: useComputer()
        }
    }

    /// Leaves the cloud for a computer. Without one the first page stands again, with what it takes to have one.
    func useComputer() {
        wantsComputer = true
        studio.leaveCloud()
    }

    /// Sends me the words that were turned down, once the person said I may see them.
    private func askToSend(_ ask: ImageGenAsk, _ refusal: CloudRefusal) {
        guard let board = MidgarBugBoard.model else { return }
        MacDialogs.confirm(
            on: window, title: CloudWords.mistakeQuestion, body: CloudWords.mistakeNote,
            confirmLabel: CloudWords.reportSend, destructive: false
        ) { [weak self] in
            let ticket = board.send(MidgarBoardDraft(text: CloudReport.mistake(ask, refusal: refusal)), through: .menu)
            self?.say(ticket == nil ? CloudWords.reportFailed : CloudWords.reportSent)
        }
    }

    /// The rows a picture of the cloud has where one of a computer's is hidden: it can be reported, and as it is on
    /// this Mac and nowhere else it is deleted, never put out of sight.
    func cloudRows(for exhibit: ImageGenExhibit) -> [StudioMenuRow] {
        guard case .made(let picture) = exhibit, picture.cloud != nil else { return [] }
        var rows: [StudioMenuRow] = []
        if CloudReportSheet.isPossible {
            rows.append(
                StudioMenuRow(id: "report", title: CloudWords.reportTitle + "…", symbol: "exclamationmark.bubble") {
                    [weak self] in
                    guard let self else { return }
                    CloudReportSheet.present(picture, over: self.window) { [weak self] in self?.say(CloudWords.reportSent) }
                })
        }
        rows.append(
            StudioMenuRow(id: "delete", title: CloudWords.deleteTitle + "…", symbol: "trash", hint: CloudWords.deleteHint) {
                [weak self] in self?.askToDelete(exhibit)
            })
        return rows
    }

    func askToDelete(_ exhibit: ImageGenExhibit) {
        MacDialogs.confirm(
            on: window, title: CloudWords.deleteQuestion, body: CloudWords.deleteWarning,
            confirmLabel: CloudWords.deleteTitle
        ) { [weak self] in self?.studio.delete(exhibit) }
    }
}

/// The first page with the cloud on it, and the computer that may be setting itself up meanwhile.
extension ImageLane {
    /// Makes the first picture in the cloud. What was asked for goes there now; without that the box waits for
    /// words with the caret in it.
    func paintFirstInCloud(whileSettingUp: Bool) {
        let isAsked = FirstPictureAsk.standing(in: imageDock.text) != nil
        wantsComputer = false
        FirstPictureSteps.begin()
        studio.choose(cloud: nil)
        if whileSettingUp { followComputer() }
        if isAsked { imageDock.submit() } else { imageDock.focusWords() }
    }

    /// Looks once for a computer that became ready while the cloud painted, and stays with one that is at it.
    func lookForComputer() {
        guard studio.slot.paintsInCloud, !studio.hasMachine, meanwhile == nil else { return }
        followComputer()
    }

    /// A computer somebody has been setting up is what they wanted: once it is ready the next picture is its own.
    private func followComputer() {
        let life = PaneLifetime()
        meanwhile = life
        FirstPictureGate.desk.follow(lifetime: life) { [weak self] face in
            DispatchQueue.main.async { [weak self] in
                MainThread.call { self?.heardMeanwhile(face) }
            }
        }
    }

    private func heardMeanwhile(_ face: FirstPicture) {
        guard let meanwhile else { return }
        switch face.phase {
        case .looking, .working: return
        case .ready:
            guard let endpoint = face.endpoint else { return }
            MidgarLog.info("first picture: the computer is ready, and paints from now on", category: .ui)
            point(at: endpoint)
            studio.leaveCloud()
            say(FirstPictureWords.computerPaints(endpoint.shortName))
        case .offer, .trouble, .impossible: break
        }
        meanwhile.cancelAll()
        self.meanwhile = nil
    }
}

/// The clock of a cloud picture: nobody reports its steps, so what its tile shows moves by the time it has had.
extension ImageLane {
    func keepTime() {
        let isOut = desk.out.contains { $0.endpoint.isCloud }
        guard isOut != (ticker != nil) else { return }
        ticker?.invalidate()
        ticker = nil
        guard isOut else { return }
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainThread.call { self?.tick() }
        }
        ticker?.tolerance = 0.2
    }

    private func tick() {
        guard imageStage.window?.occlusionState.contains(.visible) == true else { return }
        tell(.progress)
    }
}
