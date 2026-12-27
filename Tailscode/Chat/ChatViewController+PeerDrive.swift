#if DEBUG
    import MidgarCore
    import QuartzCore
    import TailscodeCore
    import UIKit

    extension ChatViewController {
        /// `TAILSCODE_PEER_DRIVE` walks the `@` list on a device with no hand on it: steps split by
        /// `|`, each a draft typed whole (`@gl`), `PICK` for the list's first row that can be
        /// picked, `TYPE:<words>` to add words after the chips, `BACK` for one backspace, or `SEND`. Each step logs how long
        /// it held the main thread and what the list or the lines above the box said, a beat
        /// apart (`TAILSCODE_PEER_DRIVE_PAUSE`, seconds) so a screenshot can land between them. A
        /// drive that never sends puts the draft it found back.
        func drivePeerMentionsIfAsked() {
            let environment = ProcessInfo.processInfo.environment
            guard let raw = environment["TAILSCODE_PEER_DRIVE"], !raw.isEmpty else { return }
            let steps = raw.split(separator: "|").map(String.init)
            let pause = Double(environment["TAILSCODE_PEER_DRIVE_PAUSE"] ?? "") ?? 2.5
            let kept = composer.rawText
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(3))
                var sent = false
                for step in steps {
                    guard let self else { return }
                    let start = CACurrentMediaTime()
                    let slowest = self.drivePeerStep(step)
                    self.view.layoutIfNeeded()
                    let held = (CACurrentMediaTime() - start) * 1000
                    sent = sent || step == "SEND"
                    self.logPeerDrive(step, heldMilliseconds: held, slowestKey: slowest)
                    if !sent { self.logPeerDriveParts() }
                    try? await Task.sleep(for: .seconds(pause))
                }
                guard let self, !sent else { return }
                self.composer.setDraft(kept, focus: false)
                MidgarLog.info("peer drive: done, draft put back", category: .ui)
            }
        }

        /// Runs one step and answers the slowest single keystroke in it, in milliseconds: a draft
        /// that extends the box's words is typed a character at a time, as fingers would.
        private func drivePeerStep(_ step: String) -> Double {
            switch step {
            case "PICK":
                let query = mentionToken?.query ?? ""
                let answer = peerAnswer(query)
                let row = (peerSections(answer) + chatSection(answer)).first?.commands.first { !$0.dimmed }
                row?.run()
                return 0
            case "SEND":
                composer.sendTapped()
                return 0
            case "BACK":
                composer.textView.deleteBackward()
                return 0
            default:
                let typed = step.hasPrefix("TYPE:") ? composer.rawText + step.dropFirst(5) : step
                guard typed.hasPrefix(composer.rawText) else {
                    composer.setDraft(step, focus: true, cursorAtEnd: true)
                    return 0
                }
                var slowest = 0.0
                for character in typed.dropFirst(composer.rawText.count) {
                    let start = CACurrentMediaTime()
                    composer.insertText(String(character))
                    view.layoutIfNeeded()
                    slowest = max(slowest, (CACurrentMediaTime() - start) * 1000)
                }
                return slowest
            }
        }

        /// What one keystroke's work costs, each piece run again on its own: the list's answer, the
        /// kept draft, the prediction, the whole palette and the layout after it.
        private func logPeerDriveParts() {
            func timed(_ work: () -> Void) -> String {
                let start = CACurrentMediaTime()
                work()
                return String(format: "%.2f", (CACurrentMediaTime() - start) * 1000)
            }
            let text = composer.rawText
            let query = mentionToken?.query ?? ""
            let sections = timed { _ = peerSections(peerAnswer(query)) }
            let draft = timed { DraftStore.record(keptComposerDraft, for: draftScope) }
            let prediction = timed { predictionBoxChanged() }
            let palette = timed { updateComposerPalette(for: text) }
            let layout = timed { view.layoutIfNeeded() }
            MidgarLog.info(
                "peer drive parts: sections \(sections) ms, draft \(draft) ms, prediction \(prediction) ms, palette \(palette) ms, layout \(layout) ms",
                category: .ui)
        }

        /// One line per step: the time it held the main thread, then the rows the list shows
        /// (title, second line, tone) or, once chips stand in the box, the lines above it.
        private func logPeerDrive(_ step: String, heldMilliseconds: Double, slowestKey: Double) {
            let held = String(format: "%.2f ms, slowest key %.2f", heldMilliseconds, slowestKey)
            if let token = mentionToken {
                let answer = PeerMention.answer(
                    token.query, in: peerCandidates, leadTakesCalls: viewModel.backend.capabilities.supportsPeers)
                let rows = answer.party.isEmpty ? answer.models : answer.party
                let shown = rows.prefix(6).map { row in
                    "\(row.candidate.title) [\(row.candidate.note())] \(row.candidate.tone)"
                }
                MidgarLog.info(
                    "peer drive: '\(step)' held \(held) ms, \(peerCandidates.count) candidates, \(rows.count) rows: \(shown.joined(separator: " | "))",
                    category: .ui)
                return
            }
            let lines = composer.holdsChips ? PeerLine.lines(composer.chips, facts: peerFacts) : []
            let words = lines.map { "\($0.kind): \($0.text)" }.joined(separator: " | ")
            MidgarLog.info(
                "peer drive: '\(step)' held \(held) ms, chips \(composer.chips.map(\.name)), shown \(peerLinesView.isHidden ? 0 : peerLinesView.arrangedSubviews.count), lines: \(words), blocks send: \(composer.holdsChips && PeerLine.blocksSend(peerFacts))",
                category: .ui)
        }
    }
#endif
