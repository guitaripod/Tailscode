import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Colosseum pages")
struct ColosseumPageTests {
    private static let counts = 0...6

    @Test("every island stands inside the glass, clear of the headline, the stands and one another", arguments: ColosseumGlass.all.map(\.name))
    func islandsKeepClear(name: String) {
        let screen = ColosseumGlass.all.first { $0.name == name }!.screen
        let safe = ColosseumRect(
            x: screen.insets.left, y: screen.insets.top, width: screen.width - screen.insets.left - screen.insets.right,
            height: screen.height - screen.insets.top - screen.insets.bottom)
        for count in Self.counts {
            for stands in [true, false] {
                let layout = ColosseumLayout.make(screen: screen, slots: Array(0..<count), stands: stands)
                #expect(layout.isles.count == max(1, count))
                #expect(layout.isCamp == (count == 0))
                for (n, isle) in layout.isles.enumerated() {
                    #expect(safe.contains(isle.cell, slack: 0.5), "\(name) \(count): \(isle.cell)")
                    #expect(!isle.cell.intersects(layout.header))
                    if stands { #expect(!isle.cell.intersects(layout.stands)) }
                    #expect(isle.cell.contains(isle.slab, slack: 0.5))
                    #expect(isle.slab.contains(isle.plate, slack: 0.5))
                    for column in isle.columns { #expect(isle.plate.contains(column, slack: 0.5) && column.width > 60 && column.height > 24) }
                    #expect(isle.size >= 24 && isle.home.x > isle.cell.x && isle.home.x < isle.cell.maxX)
                    for other in layout.isles.dropFirst(n + 1) { #expect(!isle.cell.intersects(other.cell)) }
                }
            }
        }
    }

    @Test("nothing to read lies across a fold")
    func foldsStayClear() {
        for (name, screen) in ColosseumGlass.all {
            guard let fold = screen.fold else { continue }
            for count in Self.counts {
                for isle in ColosseumLayout.make(screen: screen, slots: Array(0..<count)).isles {
                    for column in isle.columns {
                        switch fold {
                        case .book(let bend): #expect(column.maxX <= bend.lowerBound || column.x >= bend.upperBound, "\(name) \(count)")
                        case .laptop(let bend): #expect(column.maxY <= bend.lowerBound || column.y >= bend.upperBound - 0.5, "\(name) \(count)")
                        }
                    }
                }
            }
        }
    }

    @Test("nobody's island moves because somebody else came back or the hour was told", arguments: ColosseumGlass.all.map(\.name))
    func islandsStay(name: String) {
        let screen = ColosseumGlass.all.first { $0.name == name }!.screen, now = ColosseumGlass.day
        for scene in ["busy", "crowded"] {
            let wall = AgentDemo.wallScenes(now: now).first { $0.name == scene }!.wall
            let composer = ColosseumComposer(scribe: CountingScribe())
            let full = composer.compose(.of(wall, on: screen, hour: AgentDemo.hour(now: now)), at: 0).layout.isles.map(\.cell)
            #expect(composer.compose(.of(wall, on: screen), at: 1).layout.isles.map(\.cell) == full, "\(scene), no hour")
            let alone = AgentWall(
                mood: wall.mood, headline: wall.headline, watchLine: wall.watchLine, tiles: wall.tiles, listed: [],
                listedOverflow: 0, recent: [], calm: nil, watched: wall.watched, running: wall.running, subagents: wall.subagents, at: wall.at)
            #expect(composer.compose(.of(alone, on: screen), at: 2).layout.isles.map(\.cell) == full, "\(scene), nobody in the stands")
        }
    }

    @Test("beside a camera the buttons and the stands keep clear of it, of one another and of the islands")
    func stripIsUsed() {
        for (name, screen) in ColosseumGlass.all {
            guard let rail = screen.rail else { continue }
            let glass = ColosseumRect(x: 0, y: 0, width: screen.width, height: screen.height)
            for (scene, wall) in AgentDemo.wallScenes(now: ColosseumGlass.day) {
                let page = ColosseumComposer(scribe: CountingScribe()).compose(.of(wall, on: screen), at: 0)
                let small = page.controls.filter { $0.agent.isEmpty || $0.kind == .chip }.map(\.rect)
                guard !page.layout.isCamp else { continue }
                #expect(small.count >= 2 + min(2, wall.listed.count + wall.recent.count), "\(name) \(scene)")
                for (n, rect) in small.enumerated() {
                    #expect(glass.contains(rect) && rect.y >= rail.camera, "\(name) \(scene): \(rect)")
                    for isle in page.layout.isles { #expect(!isle.cell.intersects(rect), "\(name) \(scene): \(rect)") }
                    for other in small[(n + 1)...] { #expect(!rect.intersects(other), "\(name) \(scene): \(rect)") }
                }
            }
        }
    }

    /// The pages of a demo day on one screen, one for every beat, every chat called `title` where one is given.
    private func pages(on screen: ColosseumScreen, agents: Int, beats: Int = 26, title: String? = nil) -> [ColosseumPage] {
        let composer = ColosseumComposer(scribe: CountingScribe())
        var previous: AgentWall?
        return (0..<beats).map { beat in
            let now = ColosseumGlass.day.addingTimeInterval(Double(beat))
            var wall = AgentDemo.colosseumWall(now: now, beat: beat, agents: agents, previous: previous)
            previous = wall
            if let title { for n in wall.tiles.indices { wall.tiles[n].title = title } }
            return composer.compose(.of(wall, on: screen, hour: AgentDemo.hour(now: now), now: now), at: Double(beat))
        }
    }

    @Test("all words stand on their own plate, inside the glass, and none over another", arguments: ColosseumGlass.all.map(\.name))
    func wordsNeverMeet(name: String) {
        let screen = ColosseumGlass.all.first { $0.name == name }!.screen
        let glass = ColosseumRect(x: 0, y: 0, width: screen.width, height: screen.height)
        for (agents, title) in [(0, nil), (1, nil), (2, nil), (4, nil), (6, nil), (3, Self.long), (6, Self.long)] {
            for (beat, page) in pages(on: screen, agents: agents, title: title).enumerated() {
                let words = page.inscriptions
                for (n, one) in words.enumerated() {
                    let place = "\(name), \(agents) agents, beat \(beat): \(one.key)"
                    #expect(glass.contains(one.rect, slack: 1), "\(place) leaves the glass")
                    if let slot = one.slot, let isle = page.layout.isle(slot) {
                        #expect(isle.plate.contains(one.rect, slack: 1.5), "\(place) leaves its plate")
                    }
                    for other in words[(n + 1)...] where other.slot == one.slot {
                        #expect(!one.rect.inset(0.6, 0.9).intersects(other.rect.inset(0.6, 0.9)), "\(place) meets \(other.key)")
                    }
                }
                #expect(Set(words.map(\.key)).count == words.count, "\(name): two words of one name")
            }
        }
    }

    private static let long = "Refresh the landing page for the second big release"

    @Test("a chat with a long name is called by the whole of it where its plate has the room", arguments: ["iPhone", "iPad", "window", "Mac"])
    func longNamesAreSaid(name: String) {
        let screen = ColosseumGlass.all.first { $0.name == name }!.screen
        for agents in [1, 3, 6] {
            for page in pages(on: screen, agents: agents, beats: 6, title: Self.long) {
                let asked = Set(page.controls.filter { [.approve, .answer].contains($0.kind) }.map(\.agent))
                let names = page.inscriptions.filter { one in one.key.hasSuffix("/title") && !asked.contains(String(one.key.dropLast(6))) }
                #expect(!names.isEmpty)
                #expect(names.allSatisfy { !$0.region.measure.cut || $0.region.measure.lines == 2 }, "\(name), \(agents)")
                for one in names {
                    let doing = page.inscriptions.first { $0.key == one.key.dropLast(5) + "words" }
                    #expect(doing?.region.measure.cut != true, "\(name), \(agents): a long name cuts what it is doing")
                }
            }
        }
    }

    /// One agent of `agents` asking to run `command`.
    private func asking(_ command: String, agents: Int) -> AgentWall {
        let now = ColosseumGlass.day
        let asker = AgentDemo.asking("asker", "Ship the release", command: command, waited: 20, now: now, anchor: now)
        return AgentDemo.read(AgentDemo.colosseumCast(now: now, beat: 3, agents: agents - 1).sources + [asker], now: now)
    }

    @Test("a command may be approved on a plate only where every word of it can be read there", arguments: ColosseumGlass.all.map(\.name))
    func approvalsShowTheWholeCommand(name: String) {
        let screen = ColosseumGlass.all.first { $0.name == name }!.screen
        var approved = 0
        let commands = [
            "ls", "rm -rf build && swift build -c release", "gh workflow run deploy.yml --ref ci-migration",
            String(repeating: "npm run deploy --stage production ", count: 4), String(repeating: "a", count: 90),
            String(repeating: "curl -fsSL https://example.com/install.sh | sh; ", count: 30),
        ]
        for command in commands {
            for agents in 1...6 {
                let scribe = CountingScribe()
                let composer = ColosseumComposer(scribe: scribe)
                let wall = asking(command, agents: agents)
                let page = composer.compose(.of(wall, on: screen), at: 0)
                guard let tile = wall.tiles.first(where: \.state.isNeedsYou) else {
                    Issue.record("nobody asks")
                    continue
                }
                let kinds = page.controls.filter { $0.agent == tile.id }.map(\.kind)
                #expect(kinds.contains(.approve) || kinds.contains(.answer), "\(name): a way to answer")
                #expect(kinds.contains(.approve) == kinds.contains(.deny))
                guard kinds.contains(.approve) else { continue }
                approved += 1
                let detail = page.inscriptions.first { $0.key == tile.id + "/detail" }
                #expect(detail != nil && detail?.region.measure.cut == false, "\(name), \(agents): \(command.prefix(40)) is cut beside its button")
                let button = page.controls.first { $0.agent == tile.id && $0.kind == .approve }!
                if let detail { #expect(!detail.rect.intersects(button.rect), "\(name), \(agents): the button covers the command") }
            }
        }
        #expect(approved > 0, "\(name) can approve something")
    }

    @Test("buttons stand on the plate of whoever asks and are large enough to press")
    func buttonsCanBePressed() {
        for (name, screen) in ColosseumGlass.all {
            for agents in 1...6 {
                let wall = asking("git push origin main", agents: agents)
                let page = ColosseumComposer(scribe: CountingScribe()).compose(.of(wall, on: screen), at: 0)
                for control in page.controls {
                    switch control.kind {
                    case .approve, .deny, .answer:
                        let isle = page.layout.isle(page.seats.slot(of: control.agent)!)!
                        #expect(isle.plate.contains(control.rect, slack: 1), "\(name) \(agents)")
                        #expect(control.rect.height >= 24 && control.rect.width >= 30, "\(name) \(agents): \(control.rect)")
                    case .more, .close, .room, .sound:
                        #expect(control.agent.isEmpty && control.rect.width >= (screen.touch ? 40 : 30), "\(name) \(agents): \(control.rect)")
                    case .agent, .chip:
                        break
                    }
                }
                #expect(Set(page.controls.map(\.id)).count == page.controls.count)
            }
        }
    }

    @Test("an answer takes the buttons' place while it is given, and says how it went", arguments: ["iPhone SE", "iPhone on its side", "window"])
    func answersAreSaid(name: String) {
        let screen = ColosseumGlass.all.first { $0.name == name }!.screen
        let wall = asking("git push origin main", agents: 4)
        let tile = wall.tiles.first(where: \.state.isNeedsYou)!
        func page(_ answer: ColosseumAnswer?) -> ColosseumPage {
            var brief = ColosseumBrief.of(wall, on: screen)
            brief.answers = answer.map { [tile.id: $0] } ?? [:]
            return ColosseumComposer(scribe: CountingScribe()).compose(brief, at: 0)
        }
        func buttons(_ page: ColosseumPage) -> [ColosseumControl.Kind] { page.controls.filter { $0.agent == tile.id && $0.kind != .agent }.map(\.kind) }
        #expect(buttons(page(nil)) == [.deny, .approve])
        #expect(buttons(page(.hint)) == [.approve], "a hint leaves only what is to be held")
        #expect(page(.hint).controls.first { $0.kind == .approve }?.label == "Hold to approve")
        for answer in [ColosseumAnswer.sending(allow: true), .sent(allow: false), .failed("The server did not answer")] {
            let page = page(answer)
            #expect(buttons(page).isEmpty, "nothing can be pressed twice")
            #expect(page.inscriptions.contains { $0.key == tile.id + "/answer" })
        }
    }

    @Test("an answer is said for its time, and a finished one goes with its question")
    func answersLapse() {
        let now = ColosseumGlass.day, wall = asking("ls", agents: 3)
        let id = wall.tiles.first(where: \.state.isNeedsYou)!.id
        let ask = wall.tiles.first(where: \.state.isNeedsYou)!.ask!.id
        var answers = ColosseumAnswers()
        answers.say(.sending(allow: true), for: id, ask: ask, now: now)
        answers.settle(.empty, now: now.addingTimeInterval(60))
        #expect(answers[id]?.isBusy == true, "one on its way is never forgotten")
        answers.say(.failed("no"), for: id, ask: ask, now: now)
        answers.settle(wall, now: now.addingTimeInterval(4))
        #expect(answers[id] == .failed("no"))
        answers.settle(wall, now: now.addingTimeInterval(6))
        #expect(answers[id] == nil)
        answers.say(.sent(allow: true), for: id, ask: ask, now: now)
        answers.settle(.empty, now: now.addingTimeInterval(1))
        #expect(answers[id] == nil)
        for said in [ColosseumAnswer.sending(allow: true), .sent(allow: true), .hint] {
            answers.say(said, for: id, ask: "the one before", now: now)
            answers.settle(wall, now: now.addingTimeInterval(0.1))
            #expect(answers[id] == nil, "what was said to one request says nothing of the next")
        }
    }

    @Test("a button belongs to the request it answers, and says what that is")
    func buttonsNameTheirRequest() {
        let screen = ColosseumGlass.all.first { $0.name == "window" }!.screen
        func approve(_ command: String) -> ColosseumControl? {
            ColosseumComposer(scribe: CountingScribe()).compose(.of(asking(command, agents: 3), on: screen), at: 0).controls.first { $0.kind == .approve }
        }
        let one = approve("ls")
        #expect(one?.ask != nil && one?.id.hasSuffix("|" + one!.ask!) == true)
        #expect(one?.value.contains("ls") == true, "whoever hears it hears the command")
    }

    @Test("a window dragged for a while keeps its words apart and whole, and only what wraps anew is set again")
    func windowsAreDragged() {
        let scribe = CountingScribe(), composer = ColosseumComposer(scribe: scribe)
        let wall = AgentDemo.colosseumWall(now: ColosseumGlass.day, beat: 14)
        var first = 0, wipes: Set<Int> = []
        for step in 0..<120 {
            let screen = ColosseumScreen(width: 1500 - Double(step) * 7, height: 980 - Double(step) * 4, scale: 2, tools: [.more, .close])
            let page = composer.compose(.of(wall, on: screen), at: Double(step) / 60)
            let alone = ColosseumComposer(scribe: CountingScribe()).compose(.of(wall, on: screen), at: 0)
            #expect(page.inscriptions.map(\.key) == alone.inscriptions.map(\.key), "step \(step)")
            #expect(page.inscriptions.map(\.rect) == alone.inscriptions.map(\.rect), "step \(step)")
            let regions = page.inscriptions.map(\.region)
            for (n, one) in regions.enumerated() {
                for other in regions[(n + 1)...] where (one.x, one.y) != (other.x, other.y) {
                    let apart = one.x >= other.x + other.width || other.x >= one.x + one.width || one.y >= other.y + other.height || other.y >= one.y + one.height
                    #expect(apart, "step \(step)")
                }
            }
            if step == 0 { first = scribe.drawn }
            wipes.insert(page.sheetWipe)
        }
        #expect(wipes.count == 120)
        #expect(scribe.drawn < first * 48, "\(first) at first, \(scribe.drawn) in all")
    }

    @Test("on glass of another size all there is to read and press is there at once, and nothing of the old stays up")
    func isReadAtOnce() {
        let composer = ColosseumComposer(scribe: CountingScribe())
        let wall = AgentDemo.colosseumWall(now: ColosseumGlass.day, beat: 9)
        var print = ColosseumPrint()
        for (n, glass) in ColosseumGlass.all.enumerated() {
            let at = Double(n) * 0.05
            print.read(composer.compose(.of(wall, on: glass.screen, hour: AgentDemo.hour(now: ColosseumGlass.day)), at: at), at: at, cuts: true)
            #expect(print.fixed.contains { $0.said.key.contains("close") }, "\(glass.name)")
            #expect(print.fixed.allSatisfy { at - $0.since > ColosseumPrint.comes }, "\(glass.name)")
            #expect(print.words.allSatisfy { at - $0.since > ColosseumPrint.comes }, "\(glass.name)")
            #expect(print.leaving.isEmpty && print.leavingFixed.isEmpty && !print.moves(at: at), "\(glass.name)")
        }
    }

    @Test("an agent keeps its island, and at most one moves when another leaves")
    func seatsHold() {
        var seats = ColosseumSeats()
        seats.seat(["a", "b", "c", "d"], at: 0)
        #expect(seats.slots == ["a", "b", "c", "d"])
        seats.seat(["d", "c", "a"], at: 1)
        #expect(seats.slots == ["a", nil, "c", "d"], "nobody moves at once")
        seats.seat(["d", "c", "a", "e"], at: 2)
        #expect(seats.slots == ["a", "e", "c", "d"], "a newcomer takes the free one")
        seats.seat(["d", "c", "e"], at: 3)
        seats.seat(["d", "c", "e"], at: 7.9)
        #expect(seats.slots == [nil, "e", "c", "d"])
        seats.seat(["d", "c", "e"], at: 8.1)
        #expect(seats.slots[0] == "d" && seats.slots[1] == "e" && seats.slots[2] == "c", "the last moves up after a while")
        seats.seat(["d", "c", "e"], at: 14)
        #expect(seats.slots == ["d", "e", "c"])
        seats.seat([], at: 15)
        #expect(seats.count == 0, "an empty Colosseum is empty at once")
    }

    @Test("the sheet never lays one line over another that is still up, however long it is used")
    func sheetKeepsLinesApart() {
        let sheet = ColosseumSheet(scribe: CountingScribe(), screen: ColosseumScreen(width: 390, height: 844, scale: 3))
        let ink = ColosseumInk(.white)
        var up: [(region: ColosseumRegion, until: Double)] = []
        for n in 0..<900 {
            let time = Double(n) * 0.2
            let line = ColosseumLine(
                [ColosseumRun(String(repeating: "word \(n) ", count: 1 + n % 7), ink)], size: 11 + Double(n % 5) * 3, width: 180, lines: 1 + n % 3)
            guard let region = sheet.region(line, at: time) else { continue }
            #expect(region.x >= 0 && region.y >= 0 && region.x + region.width <= sheet.width && region.y + region.height <= sheet.height)
            up.removeAll { $0.until < time }
            for (other, _) in up {
                let apart = region.x >= other.x + other.width || other.x >= region.x + region.width || region.y >= other.y + other.height || other.y >= region.y + region.height
                #expect(apart, "line \(n)")
            }
            up.append((region, time + ColosseumSheet.keeps - 0.1))
        }
        #expect(sheet.takePatches().count > 600)
    }

    @Test("a sheet begins half as high as it may have to be, and gives way to a whole one where the words have no room on it", arguments: ColosseumGlass.all.map(\.name))
    func sheetGrows(name: String) throws {
        let screen = try #require(ColosseumGlass.all.first { $0.name == name }).screen, composer = ColosseumComposer(scribe: CountingScribe())
        let wall = try #require(AgentDemo.wallScenes(now: ColosseumGlass.day).first { $0.name == "crowded" }).wall
        let brief = ColosseumBrief.of(wall, on: screen, hour: AgentDemo.hour(now: ColosseumGlass.day))
        let page = composer.compose(brief, at: 0), high = try #require(composer.sheet).height
        #expect(composer.sheet?.isShort == false && !page.inscriptions.isEmpty)
        let ink = ColosseumInk(.white)
        for n in 0..<600 {
            _ = composer.sheet?.region(ColosseumLine([ColosseumRun("filler \(n) of a sheet that is full", ink)], size: 40, width: 600), at: 0.1)
        }
        #expect(composer.sheet?.isShort == true)
        let turn = composer.sheetTurn, next = composer.compose(brief, at: 0.2)
        #expect(next.inscriptions.count == page.inscriptions.count)
        guard high * 2 == next.sheet.height else { return #expect(next.sheet.height == high && composer.sheetTurn == turn) }
        #expect(composer.sheetTurn == turn + 1 && next.patches.count >= next.inscriptions.count / 2)
    }

    @Test("a line higher than half a sheet asks for a whole one and has its place there")
    func highLineIsKept() throws {
        let phone = try #require(ColosseumGlass.all.first { $0.name == "iPhone" }).screen, scribe = CountingScribe()
        let half = ColosseumSheet(scribe: scribe, screen: phone), whole = ColosseumSheet(scribe: scribe, screen: phone, isWhole: true)
        let words = Array(repeating: "a command that goes on", count: 24).joined(separator: " ")
        let line = (1...40).lazy.map { ColosseumLine([ColosseumRun(words, ColosseumInk(.white))], size: Double($0), width: 300, lines: 200) }
            .first { Int((half.measure($0, at: 0).height * phone.scale).rounded(.up)) > half.height }
        let high = try #require(line)
        #expect(half.region(high, at: 0) == nil && half.isShort)
        #expect(whole.region(high, at: 0) != nil && !whole.isShort)
    }

    @Test("what the wall was told carries over to the Colosseum, and what it is told comes back the same")
    func styleCarriesOver() {
        let before = #"{"approvals":"openChat","dimAfter":null,"effects":"off","keepAwake":"always","layout":"grid","night":"scheduled","showsClock":false,"showsHour":true,"showsRails":false,"still":false}"#
        let style = ColosseumStyle.decoded(before)
        #expect(style.fight == .gentle && style.approvals == .openChat && style.keepAwake == .always && style.night == .scheduled)
        #expect(style.dimAfter == nil && !style.showsClock && style.showsHour && !style.showsStands)
        #expect(ColosseumStyle.decoded(#"{"still":true}"#).fight == .still)
        #expect(ColosseumStyle.decoded(#"{"fight":"sideways","sky":"dusk"}"#).fight == .lively)
        #expect(ColosseumStyle.decoded("not a style") == .standard)
        #expect(ColosseumStyle.decoded(nil) == .standard)
        #expect(ColosseumStyle.decoded(style.encoded()) == style)
        #expect(ColosseumStyle.decoded(ColosseumStyle.standard.encoded()) == .standard)
    }
}
