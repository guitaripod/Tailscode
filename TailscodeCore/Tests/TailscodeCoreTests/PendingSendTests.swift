import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// The pending row is the only thing in a transcript that the server has never seen, so every
/// claim it makes is the client's own. These hold it to the two that matter: it goes away exactly
/// when the account it stood in for catches up, and a send that failed keeps its words.
@Suite("Pending sends")
struct PendingSendTests {
    private let epoch = Date(timeIntervalSince1970: 1_760_000_000)

    @Test("A message written is on its way and nothing more")
    func begins() {
        var ledger = PendingSendLedger()
        let send = ledger.begin(text: "run the tests", userMessages: 4, now: epoch)
        #expect(send.phase == .sending)
        #expect(send.isInFlight)
        #expect(send.acts.isEmpty)
        #expect(ledger.hasInFlight)
        #expect(ledger.count == 1)
    }

    @Test("The row retires when the server's account grows past it")
    func reconciles() {
        var ledger = PendingSendLedger()
        ledger.begin(text: "hello", userMessages: 2, now: epoch)
        let untouched = ledger.reconcile(userMessages: 2)
        #expect(untouched == false)
        #expect(ledger.count == 1)
        let caughtUp = ledger.reconcile(userMessages: 3)
        #expect(caughtUp)
        #expect(ledger.isEmpty)
    }

    @Test("A send the server took still stands until the transcript carries it")
    func acceptedStands() {
        var ledger = PendingSendLedger()
        let send = ledger.begin(text: "hello", userMessages: 2, now: epoch)
        let moved = ledger.mark(id: send.id, .accepted)
        #expect(moved)
        let again = ledger.mark(id: send.id, .accepted)
        #expect(again == false)
        let held = ledger.reconcile(userMessages: 2)
        #expect(held == false)
        #expect(ledger.send(id: send.id)?.phase == .accepted)
    }

    @Test("A failed send is never swept away by somebody else's message")
    func failureSurvivesReconcile() {
        var ledger = PendingSendLedger()
        let lost = ledger.begin(text: "the words nobody else has", userMessages: 1, now: epoch)
        ledger.mark(id: lost.id, .failed(reason: "the server didn't answer"))
        let swept = ledger.reconcile(userMessages: 9)
        #expect(swept == false)
        #expect(ledger.send(id: lost.id)?.text == "the words nobody else has")
        #expect(ledger.hasInFlight == false)
    }

    @Test("Sending again is the same row, with a fresh clock and a fresh baseline")
    func restarts() {
        var ledger = PendingSendLedger()
        let send = ledger.begin(text: "again", userMessages: 1, now: epoch)
        ledger.mark(id: send.id, .failed(reason: "offline"))
        let restarted = ledger.restart(id: send.id, userMessages: 3, now: epoch.addingTimeInterval(60))
        #expect(restarted?.id == send.id)
        #expect(ledger.count == 1)
        #expect(restarted?.phase == .sending)
        #expect(restarted?.baselineUserCount == 3)
        #expect(restarted?.startedAt == epoch.addingTimeInterval(60))
        let early = ledger.reconcile(userMessages: 3)
        #expect(early == false)
        let retired = ledger.reconcile(userMessages: 4)
        #expect(retired)
    }

    @Test("A failed row offers the words back three ways; an in-flight one offers nothing")
    func acts() {
        var ledger = PendingSendLedger()
        let send = ledger.begin(text: "x", userMessages: 0, now: epoch)
        #expect(ledger.send(id: send.id)?.acts == [])
        ledger.mark(id: send.id, .failed(reason: "no"))
        #expect(ledger.send(id: send.id)?.acts == [.retry, .edit, .discard])
    }

    @Test("Only a send still on the wire moves")
    func motionFollowsTheDoctrine() {
        let sending = PendingSend(text: "a", startedAt: epoch, baselineUserCount: 0)
        var accepted = sending
        accepted.phase = .accepted
        var failed = sending
        failed.phase = .failed(reason: "no")
        #expect(PendingSendReading.motion(sending) != .still)
        #expect(PendingSendReading.motion(accepted) == .still)
        #expect(PendingSendReading.motion(failed) == .still)
        #expect(PendingSendReading.tone(sending) == .live)
        #expect(PendingSendReading.tone(accepted) == .quiet)
        #expect(PendingSendReading.tone(failed) == .danger)
    }

    @Test("The wait is admitted rather than hidden")
    func slowWaitSpeaks() {
        let send = PendingSend(text: "a", startedAt: epoch, baselineUserCount: 0)
        let quick = PendingSendReading.caption(send, now: epoch.addingTimeInterval(1))
        let slow = PendingSendReading.caption(
            send, now: epoch.addingTimeInterval(PendingSendReading.slowAfter + 1))
        #expect(quick == nil)
        #expect(slow != nil)
        #expect(PendingSendReading.ink(send) == .full)
        #expect(PendingSendReading.ink(send).opacity == 1)
        #expect(
            PendingSendReading.nextCaptionChange(send, now: epoch)
                == epoch.addingTimeInterval(PendingSendReading.slowAfter))
        var accepted = send
        accepted.phase = .accepted
        #expect(PendingSendReading.ink(accepted) == .full)
        #expect(PendingSendReading.badge(accepted) == nil)
        #expect(PendingSendReading.caption(accepted, now: epoch.addingTimeInterval(1)) == nil)
        #expect(
            PendingSendReading.caption(
                accepted, now: epoch.addingTimeInterval(PendingSendReading.quietAfter + 1)) != nil)
        #expect(PendingSendReading.state(accepted, now: epoch) == "Sent")
    }

    @Test("A failure says what the server said")
    func failureQuotesTheReason() {
        var send = PendingSend(text: "a", startedAt: epoch, baselineUserCount: 0)
        send.phase = .failed(reason: "The server didn't respond")
        #expect(PendingSendReading.caption(send, now: epoch)?.contains("The server didn't respond") == true)
        #expect(PendingSendReading.ink(send) == .failed)
        #expect(PendingSendReading.badge(send) != nil)
        send.phase = .failed(reason: "   ")
        #expect(PendingSendReading.caption(send, now: epoch) == "Not sent")
    }

    @Test("A screen reader hears the words and what became of them")
    func spoken() {
        var send = PendingSend(
            text: "look at this",
            attachments: [PromptAttachment(mime: "image/png", filename: "a.png")],
            startedAt: epoch, baselineUserCount: 0)
        send.phase = .failed(reason: "offline")
        let spoken = PendingSendReading.spoken(send, now: epoch)
        #expect(spoken.contains("look at this"))
        #expect(spoken.contains("offline"))
        #expect(spoken.contains("picture"))
    }

    @Test("A held queue does not read as a waiting one")
    func heldQueueSpeaks() {
        #expect(SendQueueReading.heldBadge != SendQueueReading.badge)
        #expect(SendQueueReading.heldHint(reason: "the tunnel dropped").contains("the tunnel dropped"))
        #expect(!SendQueueReading.heldHint(reason: nil).isEmpty)
        #expect(!SendQueueReading.heldHint(reason: "  ").contains("  ."))
    }
}

@Suite("Fresh canvas")
struct FreshCanvasTests {
    @Test("A prompt gets the room it needs and no more")
    func room() {
        // A prompt 60 tall standing at 1000 on a page that ends at 1060, in an 800 window: the
        // room is the window less the headroom and the prompt.
        #expect(FreshCanvas.room(promptTop: 1000, viewport: 800, end: 1060) == 800 - 12 - 60)
        // The same prompt with 740 of answer already under it needs nothing.
        #expect(FreshCanvas.room(promptTop: 1000, viewport: 800, end: 1800) == 0)
        #expect(FreshCanvas.holds(room: FreshCanvas.room(promptTop: 1000, viewport: 800, end: 1360)))
        #expect(!FreshCanvas.holds(room: FreshCanvas.room(promptTop: 1000, viewport: 800, end: 1960)))
    }

    @Test("The room is measured against a page that does not already hold it")
    func roomDoesNotCompound() {
        // The client subtracts the room it is holding before it asks, so asking again with the
        // room in place returns the same answer rather than that much again.
        let first = FreshCanvas.room(promptTop: 1000, viewport: 800, end: 1060)
        let withRoom = 1060 + first
        #expect(FreshCanvas.room(promptTop: 1000, viewport: 800, end: withRoom - first) == first)
        // And what the reader has not been shown does not fill the window: the same page with 400
        // of the live row still unread ends, for the reader, 400 earlier and asks for that much.
        #expect(FreshCanvas.room(promptTop: 1000, viewport: 800, end: 1800) == 0)
        #expect(FreshCanvas.room(promptTop: 1000, viewport: 800, end: 1400) == 388)
    }

    @Test("The offset lands the prompt at the top and never past the end")
    func offset() {
        #expect(FreshCanvas.offset(promptTop: 5000, contentHeight: 5800, viewport: 800) == 4988)
        #expect(FreshCanvas.offset(promptTop: 5000, contentHeight: 5200, viewport: 800) == 4400)
        #expect(FreshCanvas.offset(promptTop: 0, contentHeight: 100, viewport: 800) == 0)
    }

    @Test("What is under the prompt is what the reader can see, not what the layout holds")
    func roomDiscountsTheUnrevealed() {
        // The page ends at 1000 with the prompt at 0; 500 of the live row is laid out but unread,
        // so the reader's page ends at 500 and the room is measured against that.
        #expect(FreshCanvas.holds(room: FreshCanvas.room(promptTop: 0, viewport: 800, end: 500)))
        #expect(!FreshCanvas.holds(room: FreshCanvas.room(promptTop: 0, viewport: 800, end: 1000)))
    }

    @Test("Following keeps the written end at the bottom and never runs past the content")
    func followOffset() {
        #expect(FreshCanvas.visibleEnd(contentHeight: 5000, unrevealed: 320) == 4680)
        #expect(FreshCanvas.followOffset(visibleEnd: 4680, viewport: 800, contentHeight: 5000) == 3880)
        #expect(FreshCanvas.followOffset(visibleEnd: 5000, viewport: 800, contentHeight: 5000) == 4200)
        #expect(FreshCanvas.followOffset(visibleEnd: 6000, viewport: 800, contentHeight: 5000) == 4200)
        #expect(FreshCanvas.followOffset(visibleEnd: 300, viewport: 800, contentHeight: 5000) == 0)
    }

    @Test("Following eases toward the writing, lands exactly, and never moves back")
    func glide() {
        let step = FreshCanvas.glide(current: 100, target: 120, elapsed: 1.0 / 120)
        #expect(step > 100 && step < 120)
        var offset = 100.0
        for _ in 0..<120 { offset = FreshCanvas.glide(current: offset, target: 120, elapsed: 1.0 / 120) }
        #expect(offset == 120)
        #expect(FreshCanvas.glide(current: 100, target: 100.3, elapsed: 0.01) == 100.3)
        #expect(FreshCanvas.glide(current: 100, target: 80, elapsed: 0.01) == 100)
        #expect(FreshCanvas.glide(current: 100, target: 120, elapsed: 0) == 120)
    }

    @Test("The rise is checked, not assumed")
    func landing() {
        #expect(FreshCanvas.drift(promptTop: 5000, offset: 4988) == 0)
        #expect(FreshCanvas.hasLanded(promptTop: 5000, offset: 4988))
        #expect(FreshCanvas.hasLanded(promptTop: 5000, offset: 4988.5))
        #expect(!FreshCanvas.hasLanded(promptTop: 5000, offset: 4900))
        #expect(FreshCanvas.drift(promptTop: 5000, offset: 4900) == 88)
        #expect(FreshCanvas.drift(promptTop: 5000, offset: 5100) == -112)
    }

    @Test("A page tall enough to lift the prompt needs no room to do it")
    func reaches() {
        #expect(FreshCanvas.reaches(promptTop: 5000, contentHeight: 5800, viewport: 800))
        #expect(!FreshCanvas.reaches(promptTop: 5000, contentHeight: 5200, viewport: 800))
        #expect(FreshCanvas.reaches(promptTop: 0, contentHeight: 100, viewport: 800))
        // A short page reaches once the room it asked for is in it.
        let room = FreshCanvas.room(promptTop: 900, viewport: 800, end: 960)
        #expect(FreshCanvas.reaches(promptTop: 900, contentHeight: 960 + room, viewport: 800))
        #expect(FreshCanvas.reaches(promptTop: 5000, contentHeight: 9000, viewport: 800))
    }

    @Test("A reader on the last written word is at the bottom, whatever the layout holds")
    func distanceFromVisibleEnd() {
        #expect(FreshCanvas.distanceFromVisibleEnd(offset: 3880, viewport: 800, contentHeight: 5000, unrevealed: 320) == 0)
        #expect(FreshCanvas.distanceFromVisibleEnd(offset: 3880, viewport: 800, contentHeight: 5000, unrevealed: 0) == 320)
        #expect(FreshCanvas.distanceFromVisibleEnd(offset: 0, viewport: 800, contentHeight: 500, unrevealed: 0) == 0)
    }

    @Test("A reader within the box's height of the end is above it, not on it")
    func distanceFromRestingEnd() {
        func distance(_ offset: Double, content: Double = 5000, unrevealed: Double = 0) -> Double {
            FreshCanvas.distanceFromRestingEnd(
                offset: offset, viewport: 800, contentHeight: content, unrevealed: unrevealed,
                topInset: 100, bottomInset: 180)
        }
        #expect(distance(4380) == 0)
        #expect(distance(4340) == 40)
        #expect(distance(4200) == 180)
        #expect(distance(4060, unrevealed: 320) == 0)
        #expect(distance(4020, unrevealed: 320) == 40)
        #expect(distance(4380, unrevealed: 320) < 0)
        #expect(distance(-100, content: 300) == 0)
    }
}
