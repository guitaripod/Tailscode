import CAdw
import CodingAgentKit
import CGtkShim
import Foundation
import TailscodeCore

extension ChatPane {
    /// The row the agent is writing into, revealed at reading speed rather than in whatever lumps
    /// the network delivered. Only the last row can be live — anything after it is proof the
    /// stream has moved on — and only the kinds that grow a character at a time qualify, so a tool
    /// call landing after a paragraph settles that paragraph rather than freezing it half-written.
    /// The link rail docked under a paragraph is not the stream moving on: it is the paragraph's
    /// own, so the last row that is not a rail is the one that counts.
    ///
    /// The row itself is held at its markdown-safe prefix, so the renderer never sees `**bold`
    /// without its closer. A code block is exempt: its punctuation is the language's rather than
    /// markdown's, and judged as markdown it is nothing but unclosed tokens, so it is handed over
    /// as it arrives. How much of what it rendered is actually on screen is the painter's
    /// business, applied to the widget after the diff has built it — and if the painter will not
    /// take the row (reduced motion, markup the parser refuses) the cut goes with it: a prefix
    /// nothing is going to reveal is just an answer with its last words missing.
    func pacedByCascade(_ rows: [TranscriptRow], running: Bool) -> [TranscriptRow] {
        cleanWriteRows = rows
        cleanWriteRunning = running
        if let abandoned, rows.contains(where: { $0.key == abandoned && $0.writesCleaned }) {
            cleanWriteDone.insert(abandoned)
        }
        let tidied = cleanWriteDone.window(ids: rows.map(\.key), writes: rows.map(\.writesCleaned))
        let window = revealsHere ? tidied : nil
        let writingIndex = window.flatMap { rows[$0.live].streamedText == nil ? nil : $0.live }
        let visible = writingIndex.map { Array(rows.prefix($0 + 1)) } ?? rows
        let liveIndex = writingIndex ?? (running && revealsHere ? visible.lastIndex(where: { !$0.isLinkRail }) : nil)
        let live = liveIndex.flatMap { visible[$0].streamedText == nil ? nil : visible[$0] }
        let released = cascade.key
        if let abandoned, abandoned != live?.key { self.abandoned = nil }
        guard let live, let liveIndex, let source = live.streamedText, live.key != abandoned else {
            if drainStrandedCascade(in: rows) { return rows }
            cascade.release()
            if let released { handOver(released, in: rows) }
            return visible
        }
        let writing = live.writesCleaned
        let safe = cascade.renderable(
            row: live.key, source, sealed: writing || !running, markdown: live.streamsMarkdown)
        let row = safe == source ? live : live.truncated(to: safe)
        var paced = visible
        if safe != source { paced[liveIndex] = row }
        guard let markup = Self.cascadeMarkup(for: row) else {
            cascade.release()
            if let released { handOver(released, in: rows) }
            return writing ? rows : visible
        }
        cascade.focus(
            row.key, markup: markup, sealed: writing || !running,
            ultracode: auraActive || ultracodeInFlight, clock: transcriptBox, write: writing)
        guard cascade.key == row.key else {
            if writing { cleanWriteDone.insert(row.key) }
            if let released { handOver(released, in: rows) }
            return rows
        }
        lastStreamedKey = row.key
        if released != row.key { Trace.mark("cascade writes \(row.key) from=\(cascade.revealed)") }
        if let released, released != cascade.key { handOver(released, in: paced) }
        return paced
    }

    /// Names the rows this pane did not see being written: the ones it opened on, the ones a read
    /// brought after the stream had been away, and the ones it showed as they came while another
    /// pane had the focus.
    func noteStandingRows(_ rows: [TranscriptRow], in state: ConversationState) {
        guard standingRows.areFound(catchUps: state.catchUps, writes: revealsHere) else { return }
        cascade.found(rows.map(\.key))
    }

    /// A tidied row the hand has finished. Its label is handed over whole and the next row of that
    /// reply, held back until now, is shown and written.
    func advanceCleanWriteIfSettled(painted: Bool) {
        guard painted, !advancingCleanWrite, let key = cascade.key, cascade.isSettled, !cascade.owes,
            cleanWriteRows.contains(where: { $0.key == key && $0.writesCleaned }),
            cleanWriteDone.insert(key)
        else { return }
        _ = settleCascade(on: key, in: cleanWriteRows)
        cascade.release()
        showNextCleanWrite()
    }

    /// Shows the next row of a tidied reply the hand just finished, and starts writing it.
    func showNextCleanWrite() {
        guard !advancingCleanWrite, !cleanWriteRows.isEmpty else { return }
        advancingCleanWrite = true
        defer { advancingCleanWrite = false }
        applyRows(pacedByCascade(cleanWriteRows, running: cleanWriteRunning))
        settleStreamedTail(in: cleanWriteRows)
        paintCascade()
    }

    /// One frame of the wave, and the moment a tidied row finishes so the next one can be written.
    func paintCascadeFrame() {
        advanceCleanWriteIfSettled(painted: paintCascade())
        liftAskCurtainIfWritten()
    }

    /// Finishes writing a row the stream has already moved on from.
    ///
    /// The pacer trails what has arrived by design — that is the whole of the smoothing — so at the
    /// moment the agent stops writing a paragraph and goes off to run something, or the turn simply
    /// ends, there are still a couple of hundred characters owed on that row. Letting go there
    /// settles it, and settling hands every one of them over in a single frame: the answer is
    /// written beautifully right up to the seam and the last sentence of it appears at once. An
    /// agent that works calls tools several times a minute, so most of a reply arrived as a hand
    /// and every seam of it as a paste.
    ///
    /// So a row the stream has left is *sealed* rather than let go. Nothing more is coming, so the
    /// gate stops holding it against a closer that will never arrive and the buffer drains at the
    /// end-of-turn cadence; the wave comes off only once the reveal has actually reached the end,
    /// which is the ordinary release path one state later. Taking a row up and letting go of it
    /// were already two different moments — this is the other way a row stops being written, and it
    /// now obeys the same rule.
    ///
    /// Returns whether the wave is still on the row. A row that has caught up, one given up as
    /// stalled, and one the transcript no longer holds all say no, and the caller lets go exactly
    /// as before.
    private func drainStrandedCascade(in rows: [TranscriptRow]) -> Bool {
        guard revealsHere, let key = cascade.key, cascade.owes, key != abandoned,
            let row = rows.last(where: { $0.key == key })
                ?? lastFullRows.last(where: { $0.key == key }),
            let source = row.streamedText,
            let markup = Self.cascadeMarkup(for: row)
        else { return false }
        _ = cascade.renderable(row: key, source, sealed: true, markdown: row.streamsMarkdown)
        cascade.focus(
            key, markup: markup, sealed: true, ultracode: auraActive || ultracodeInFlight,
            clock: transcriptBox)
        guard cascade.key == key, cascade.owes else { return false }
        lastStreamedKey = key
        return true
    }

    /// Whether this pane runs the written-not-pasted reveal: only the focused pane does, and only
    /// while the governor's budget allows a reveal at all. Every other pane shows an answer at the
    /// granularity it arrives in, painted whole.
    var revealsHere: Bool { isFocusedPane && !isParked && CascadeBudget.reveals }

    /// Takes the wave off whatever row it holds and hands that row back whole, for a pane that
    /// stopped being the one that reveals.
    func letGoOfCascade() {
        guard let key = cascade.key else { return }
        cascade.release()
        if settleCascade(on: key, in: lastFullRows) {
            if lastStreamedKey == key { lastStreamedKey = nil }
        } else {
            scheduleTailRepair(on: key)
        }
    }

    /// A stall that is only the gate holding is not a stall in the writing.
    ///
    /// The renderer is held at the last position where no inline token is half-open, against a
    /// closer that is a few characters behind — a wait the buffer exists to absorb. But a part ends
    /// where it ends, and a marker that was going to close sometimes never does, so Core stops
    /// waiting after its patience. It only ever answers that question when a client asks it, and
    /// the one thing that has stopped happening in a stall is text arriving, so nobody asks: the
    /// row was handed over whole and then abandoned for the rest of the turn, which made every
    /// later part of that answer land as a paste too.
    ///
    /// So the stall asks. If the gate gives up and there are still characters to write, the row
    /// goes on being written. Only a row with nothing left to say is given up, which is what the
    /// give-up was always for.
    func reopenGatedCascade() -> Bool {
        guard let key = cascade.key,
            let row = lastFullRows.last(where: { $0.key == key }),
            let source = row.streamedText
        else { return false }
        let sealed = !turnOpenNow
        let safe = cascade.renderable(
            row: key, source, sealed: sealed, markdown: row.streamsMarkdown)
        let held = safe == source ? row : row.truncated(to: safe)
        guard let markup = Self.cascadeMarkup(for: held),
            let rendered = cascade.renderedText(of: markup),
            rendered.unicodeScalars.count > cascade.revealed
        else { return false }
        cascade.focus(
            key, markup: markup, sealed: sealed, ultracode: auraActive || ultracodeInFlight,
            clock: transcriptBox)
        guard cascade.key == key else { return false }
        lastStreamedKey = key
        paintCascade()
        return true
    }

    /// The wave letting go of a row, made good. A settle that could not be made here is put on the
    /// repair clock rather than dropped: this is the last state the pane will see for a turn that
    /// just ended, and the wave has already given up the frame clock it would have needed.
    private func handOver(_ key: String, in rows: [TranscriptRow]) {
        if settleCascade(on: key, in: rows) {
            if lastStreamedKey == key { lastStreamedKey = nil }
            return
        }
        scheduleTailRepair(on: key)
    }

    /// One frame of the wave, painted into the live row's own label. The markup is the one the
    /// painter was pointed at when the stream last moved, so a frame is a reveal edge and the wave's
    /// colours — never a markdown parse, never a fresh copy of the answer, never a re-layout of the
    /// paragraph and never a widget rebuild, which is what lets a selection survive the sentence it
    /// is in being written.
    ///
    /// Returns whether the words are where the row says they are. Painting in place is a promise
    /// made to the diff — the row is marked rendered and left alone — so every reason this can fail
    /// (the row is gone, its widget with it, the label is not where a row of that kind keeps its
    /// words) is a promise the pane has to know it cannot keep.
    ///
    /// The row is found by its key rather than taken to be the last one. It usually is the last
    /// one — only the last row can be *taken up* — but a row the stream has moved on from goes on
    /// being written while a tool call sits below it, and assuming the bottom of the transcript
    /// would refuse every one of those frames and leave the drain to the watchdog.
    @discardableResult
    func paintCascade() -> Bool {
        guard let key = cascade.key, !placeholderShown, !renderedRows.isEmpty,
            let index = renderedRows.lastIndex(where: { $0.key == key })
        else { return false }
        guard index < rowWidgets.count,
            let raw = UnsafeMutableRawPointer(bitPattern: rowWidgets[index]),
            let label = Self.streamedLabel(in: ptr(raw), kind: renderedRows[index].kind)
        else { return false }
        var landed = false
        Soak.timePaint { landed = cascade.paint(label) }
        guard landed else { return false }
        if canvasPromptKey != nil {
            settleFreshCanvas()
        } else if followsBottom {
            pinToBottom()
        }
        return true
    }
}
