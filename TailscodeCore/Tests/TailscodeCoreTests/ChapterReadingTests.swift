import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let morning: Date = {
    var parts = DateComponents()
    parts.year = 2026
    parts.month = 11
    parts.day = 9
    parts.hour = 13
    parts.minute = 5
    return Calendar.current.date(from: parts)!
}()

private func at(_ minutes: Double) -> Date { morning.addingTimeInterval(minutes * 60) }

private func chapter(
    _ title: String, turn: Int, at minutes: Double, gist: String? = nil,
    by namer: ConversationChapter.Namer = .model, anchored: Bool = true
) -> ConversationChapter {
    ConversationChapter(
        title: title, turn: turn, messageID: anchored ? "u\(turn)" : nil, startedAt: at(minutes),
        gist: gist, namedBy: namer)
}

private let story = [
    chapter("Fix stream freeze on resume", turn: 1, at: 0, gist: "Traced the freeze to a 401 hang."),
    chapter("Bridge restarts wait for quiet", turn: 7, at: 130),
    chapter("Chat title history as chapters", turn: 13, at: 185, by: .person),
]

private func seam(_ id: String, at minutes: Double, auto: Bool = false) -> ChatMessage {
    ChatMessage(
        id: id, role: .system, agentType: .claudeCode,
        parts: [
            MessagePart(
                id: "compaction",
                kind: .compaction(
                    Compaction(
                        trigger: auto ? .auto : .manual, tokensBefore: 311_551, tokensAfter: 16_418)))
        ],
        createdAt: at(minutes))
}

private func said(_ id: String, at minutes: Double, role: MessageRole = .user) -> ChatMessage {
    ChatMessage(
        id: id, role: role, agentType: .claudeCode,
        parts: [MessagePart(id: "t", kind: .text("words"))], createdAt: at(minutes))
}

@Suite struct ChapterReadingTests {
    @Test func compactionsSitBetweenTheChaptersTheyHappenedIn() {
        let marks = CompactionMark.marks(in: [
            said("u1", at: 0), seam("c1", at: 60, auto: true), said("u7", at: 130), seam("c2", at: 200),
        ])
        let reading = ChapterReading.read(story, compactions: marks, turns: 17, now: at(240))
        #expect(reading.isShown)
        #expect(reading.lines.count == 3)
        #expect(reading.compactions.map(\.anchorID) == ["c1", "c2"])
        #expect(reading.entries.map(\.id).map { $0.hasPrefix("compaction") } == [false, true, false, false, true])
        #expect(reading.entries[1].title == "Context compacted automatically")
        #expect(reading.entries[1].span.hasPrefix("311.6k → 16.4k tokens · "))
        #expect(reading.entries[1].spoken.hasPrefix("Compaction 1 of 2, Context compacted automatically."))
        #expect(reading.entries[4].title == "Context compacted")
        #expect(!reading.entries.contains { $0.isCompaction && $0.isCurrent })
        #expect(reading.title == "Chapters")
        #expect(reading.fact == "3 chapters")
        #expect(reading.header.hasPrefix("3 chapters · 2 compactions · since "))
        #expect(reading.focusIndex == 3)
    }

    @Test func aConversationWithNoChaptersStillListsItsCompactions() {
        let marks = CompactionMark.marks(in: [said("u1", at: 0), seam("c1", at: 60)])
        let reading = ChapterReading.read([], compactions: marks, now: at(90))
        #expect(reading.isShown)
        #expect(reading.lines.isEmpty)
        #expect(reading.entries.map(\.anchorID) == ["c1"])
        #expect(reading.title == "Compactions")
        #expect(reading.fact == "1 compaction")
        #expect(reading.header.hasPrefix("1 compaction · since "))
        #expect(reading.strip == nil)
        #expect(reading.focusIndex == 0)
        let one = ChapterReading.read([story[0]], compactions: marks, now: at(90))
        #expect(one.entries.count == 1)
        #expect(!ChapterReading.read([story[0]], now: at(90)).isShown)
        #expect(ChapterReading.fact(chapters: 1, compactions: 0) == nil)
        #expect(ChapterReading.fact(chapters: 0, compactions: 3) == "3 compactions")
        #expect(ChapterReading.fact(chapters: 2, compactions: 3) == "2 chapters")
    }

    @Test func theCompactionsOfOneTurnAreOneRowThatCountsThem() throws {
        let messages = [
            said("u1", at: 0), seam("c1", at: 20, auto: true), said("a1", at: 30, role: .assistant),
            seam("c2", at: 40, auto: true), seam("c3", at: 60, auto: true), said("u2", at: 70),
            seam("c4", at: 80, auto: true), said("u3", at: 90), seam("c5", at: 100), seam("c6", at: 100),
        ]
        let marks = CompactionMark.marks(in: messages)
        #expect(marks.map(\.promptID) == ["u1", "u1", "u1", "u2", "u3", "u3"])
        let reading = ChapterReading.read([], compactions: marks, now: at(120))
        #expect(reading.entries.map(\.anchorID) == ["c3", "c4", "c6"])
        #expect(reading.entries.map(\.title) == [
            "Context compacted 3 times", "Context compacted automatically", "Context compacted 2 times",
        ])
        let spans = reading.entries.map(\.span)
        #expect(spans[0].hasPrefix("last 311.6k → 16.4k tokens · ") && spans[0].contains("–"))
        #expect(!spans[2].contains("–"), "two at one minute say it once: \(spans[2])")
        #expect(reading.entries[0].spoken == "Context compacted 3 times. " + spans[0])
        #expect(reading.header.hasPrefix("6 compactions · since "))
        #expect(reading.fact == "6 compactions")
        #expect(Set(reading.entries.map(\.id)).count == 3)

        var tally = CompactionTally()
        for end in 1...messages.count {
            let held = Array(messages.prefix(end))
            #expect(tally.marks(in: held) == CompactionMark.marks(in: held))
        }
        let story = [chapter("Before", turn: 1, at: 0), chapter("After", turn: 2, at: 70)]
        let chapters = ChapterReading.read(story, compactions: marks, now: at(120))
        #expect(chapters.entries.map(\.isCompaction) == [false, true, false, true, true])
    }

    @Test func aJumpToACompactionACardHoldsLandsOnTheCard() {
        let messages = [
            said("u0", at: 0), said("a0", at: 1, role: .assistant), said("u1", at: 2),
            said("a1", at: 3, role: .assistant), seam("c1", at: 4), said("a2", at: 5, role: .assistant),
        ]
        #expect(ChapterLanding.cards(holding: "c1", in: messages) == ["brain:c1", "brain:a1"])
        #expect(ChapterLanding.cards(holding: "u1", in: messages).isEmpty)
        #expect(ChapterLanding.cards(holding: "gone", in: messages).isEmpty)
    }

    @Test func theTallyReadsOnlyWhatItHasNotSeen() {
        var tally = CompactionTally()
        var messages = [said("u1", at: 0), said("a1", at: 1, role: .assistant)]
        #expect(tally.marks(in: messages).isEmpty)
        messages[1].parts.append(
            MessagePart(id: "compaction", kind: .compaction(Compaction(tokensAfter: 9_000))))
        #expect(tally.marks(in: messages).map(\.messageID) == ["a1"])
        messages.append(seam("c1", at: 5))
        messages.append(said("u2", at: 6))
        #expect(tally.marks(in: messages).map(\.messageID) == ["a1", "c1"])
        #expect(tally.marks(in: messages).count == 2)
        #expect(tally.marks(in: [said("x", at: 0), seam("c9", at: 1)]).map(\.messageID) == ["c9"])
        #expect(tally.marks(in: []).isEmpty)
    }

    @Test func theBandNamesTheCompactionsWhenThereAreNoChapters() {
        var facts = StatusFacts()
        facts.compactions = 2
        #expect(facts.segments.last?.text == "§ 2 compactions")
        #expect(facts.segments.last?.action == .chapters)
        facts.chapters = 3
        #expect(facts.segments.last?.text == "§ 3 chapters")
    }

    @Test func everyChapterReadsAsALineAndTheLastIsCurrent() {
        let reading = ChapterReading.read(story, turns: 17, now: at(240))
        #expect(reading.isShown)
        #expect(reading.lines.map(\.number) == [1, 2, 3])
        #expect(reading.lines.map(\.isCurrent) == [false, false, true])
        #expect(reading.lines[0].gist == "Traced the freeze to a 401 hang.")
        #expect(reading.lines[0].span.hasPrefix("Turns 1–6 · "))
        #expect(reading.lines[1].span.hasPrefix("Turns 7–12 · "))
        #expect(reading.lines[2].span.hasPrefix("Turns 13–17 · since "))
        #expect(reading.lines[2].note == "Named by you")
        #expect(reading.lines[0].note == nil)
        #expect(reading.lines[1].anchorID == "u7")
        #expect(reading.current?.title == "Chat title history as chapters")
        #expect(reading.fact == "3 chapters")
        #expect(reading.header.hasPrefix("3 chapters · since "))
        #expect(reading.lines[2].spoken.hasPrefix("Chapter 3 of 3, Chat title history as chapters, current."))
    }

    @Test func withoutACountTheCurrentChapterSaysWhereItBegan() {
        let reading = ChapterReading.read(story, now: at(240))
        #expect(reading.lines[2].span.hasPrefix("From turn 13 · since "))
        let single = ChapterReading.read([story[0], chapter("B", turn: 2, at: 10)], turns: 2, now: at(20))
        #expect(single.lines[0].span.hasPrefix("Turn 1 · "))
        #expect(single.lines[1].span.hasPrefix("Turn 2 · since "))
    }

    @Test func oneChapterOrNoneIsNothingToShow() {
        #expect(!ChapterReading.read([story[0]]).isShown)
        #expect(!ChapterReading.read([]).isShown)
        #expect(ChapterReading.headings([story[0]]).isEmpty)
    }

    @Test func theStripIsToScaleWithAFloorAndStopsPastTwelve() throws {
        let strip = try #require(ChapterReading.read(story, turns: 17).strip)
        #expect(strip.map(\.number) == [1, 2, 3])
        #expect(abs(strip.map(\.share).reduce(0, +) - 1) < 0.0001)
        #expect(strip[0].share > strip[2].share)
        #expect(strip.last?.isCurrent == true)

        let lopsided = [chapter("A", turn: 1, at: 0), chapter("B", turn: 200, at: 10)]
        let floored = try #require(ChapterReading.read(lopsided, turns: 200).strip)
        #expect(floored[1].share >= ChapterReading.stripFloor - 1e-9)

        let slivers = (0..<11).map { chapter("S\($0)", turn: $0 + 1, at: Double($0)) }
            + [chapter("Long", turn: 12, at: 20)]
        let pinned = try #require(ChapterReading.read(slivers, turns: 1011).strip)
        #expect(pinned.allSatisfy { $0.share >= ChapterReading.stripFloor - 1e-9 })
        #expect(abs(pinned.map(\.share).reduce(0, +) - 1) < 0.0001)
        #expect(pinned.last!.share > 0.5)

        let many = (0..<13).map { chapter("C\($0)", turn: $0 * 3 + 1, at: Double($0)) }
        #expect(ChapterReading.read(many).strip == nil)
        #expect(ChapterReading.read(Array(many.prefix(12))).strip?.count == 12)
    }

    @Test func headingsGoAboveEachOpeningMessageButNeverAboveAKeptFirstName() {
        let headings = ChapterReading.headings(story, now: at(240))
        #expect(Set(headings.keys) == ["u1", "u7", "u13"])
        #expect(headings["u7"]?.label == "Chapter 2")
        #expect(headings["u7"]?.title == "Bridge restarts wait for quiet")
        #expect(headings["u13"]?.spoken == "Chapter 3: Chat title history as chapters")

        let kept = [chapter("Old name", turn: 1, at: 0, by: .kept), chapter("New topic", turn: 9, at: 60)]
        #expect(Set(ChapterReading.headings(kept).keys) == ["u9"])
        #expect(ChapterReading.read(kept).lines[0].note == "Earlier names not kept")

        let unanchored = [story[0], chapter("Lost", turn: 5, at: 30, anchored: false)]
        #expect(Set(ChapterReading.headings(unanchored).keys) == ["u1"])
    }

    @Test func aHeadingFindsItsLineForThePanel() {
        let reading = ChapterReading.read(story)
        #expect(reading.line(for: "u7")?.number == 2)
        #expect(reading.line(for: "nope") == nil)
    }

    @Test func theBandSaysHowManyChaptersOnlyFromTwoAndLast() {
        var facts = StatusFacts()
        facts.chapters = 1
        #expect(!facts.segments.contains { $0.id == "chapters" })
        facts.chapters = 3
        facts.attachments = 1
        let segments = facts.segments
        #expect(segments.last?.id == "chapters")
        #expect(segments.last?.text == "§ 3 chapters")
        #expect(segments.last?.action == .chapters)
    }

    @Test func theChaptersKeyIsBoundAndItsSequenceDoesNotShadowTheTop() {
        let set = ShortcutSet.build(overrides: [:])
        #expect(set.issues.isEmpty)
        #expect(ShortcutRegistry.all.contains { $0.id == "chat.chapters" && $0.action == .showChapters })
        #expect(set.actions[.normal]?.values.contains(.showChapters) == true)
        #expect(set.actions[.normal]?.values.contains(.scrollTop) == true)
    }
}
