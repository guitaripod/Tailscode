import AppKit
import Foundation
import TailscodeCore

extension StudioCheck {
    /// Core decides what is on the shelf; this Mac says what each tile wears.
    static func shelf(_ expect: (Bool, String) -> Void) {
        for failure in StudioShelfCheck.run() { expect(false, failure) }
        let scene = ImageGenDemo.scene(.several) { "/nonexistent/\($0).png" }
        let machine = ImageGenDemo.listing().map(\.item)
        let entries = StudioShelf.merge(desk: scene.desk, machine: machine)
        let items = entries.map { StudioShelfItem($0) { _ in nil } }
        expect(
            items.prefix(2).allSatisfy(\.isJob) && !items.dropFirst(2).contains(where: \.isJob),
            "the renders lead, and nothing else says it is one")
        expect(
            items.filter(\.isUnseen).count == 1,
            "one picture landed while another was being looked at, and only that one says so")
        expect(
            items.filter { !$0.isJob }.prefix(2).allSatisfy { !$0.words.isEmpty && $0.madeAt != nil },
            "a picture made here knows its words and when it was made before the machine has listed it")
        expect(Set(items.map(\.id)).count == items.count, "and every tile has a name of its own")

        let jobs = scene.desk.out
        let painting = jobs.first(where: \.isPainting).map { StudioTileFace($0, sketch: nil) }
        let waiting = jobs.first { !$0.isPainting }.map { StudioTileFace($0, sketch: nil) }
        expect(
            painting?.badge == "12/28" && (painting?.fraction ?? 0) > 0,
            "the one being painted wears the sampler's own count and how far it is")
        expect(waiting?.badge == nil && waiting?.symbol == "clock", "the one behind it only waits")
        let failed = ImageGenDemo.scene(.failed) { _ in nil }.desk.watched.map { StudioTileFace($0, sketch: nil) }
        expect(failed?.isFailed == true && failed?.fraction == nil, "and one that did not come says so, perfectly still")
    }

    static func stage(_ expect: (Bool, String) -> Void) {
        func read(_ state: ImageGenDemo.State) -> StudioStageState {
            StudioStageState.read(ImageGenDemo.scene(state) { "/nonexistent/\($0).png" }.desk)
        }
        expect(read(.empty) == .empty, "a desk nobody has touched is empty")
        expect(read(.drafting) == .drafting, "a picture to start from makes it a draft")
        expect(read(.done) == .done && read(.several) == .done, "one holding a picture is done, whatever else is on its way")
        guard case .painting(let line) = read(.painting) else {
            expect(false, "a render being painted is painting")
            return
        }
        expect(line.contains("12") && line.contains("28"), "in Core's words, with the sampler's own count")
        expect(read(.painting).isWorking && !read(.painting).isTrouble, "which is work and no trouble")
        guard case .failed(let reason) = read(.failed) else {
            expect(false, "one that did not arrive is a failure")
            return
        }
        expect(!reason.isEmpty && read(.failed).isTrouble, "that says why")
        if case .refused = read(.refused) {} else { expect(false, "a press the machine could not answer is a refusal") }
        expect(
            StudioStageState.waiting("Behind 1").isSamePose(as: .waiting("Behind 2"))
                && !StudioStageState.waiting("a").isSamePose(as: .painting("a")),
            "a wait whose words change is the same pose, and the start of the painting is not")

        let scene = ImageGenDemo.scene(.refused) { _ in nil }
        expect(
            StudioRemedy.refused(engine: .quality, sighting: scene.sighting).first
                == scene.sighting.readyEngines.first { $0 != .quality }.map(StudioRemedy.useEngine),
            "a machine missing one engine's files offers one it does have first")
        expect(
            StudioRemedy.refused(engine: .quality, sighting: nil) == [.missing, .wake],
            "and with nothing known about it, what is missing and another look")
        let other = StudioOtherPainter(source: .cloud, title: CloudWords.thisOne)
        let cloud = StudioRemedy.instead(other)
        expect(
            StudioRemedy.refused(engine: .quality, sighting: nil, others: [other]) == [.missing, cloud, .wake]
                && StudioRemedy.refused(engine: .quality, sighting: scene.sighting, others: [other])[1] == cloud
                && StudioRemedy.failed(others: [other]) == [.retry, cloud, .putAway]
                && !StudioRemedy.failed(by: .device).contains(.machine),
            "another painter is the second thing to do about one that could not, and never the first")
        expect(StudioRemedy.failed().first == .retry, "a render that failed is tried again before anything else")
    }

    static func verbs(_ expect: (Bool, String) -> Void) {
        let led = StudioVerbs.faces(hasWords: true, lead: .freeMax)
        expect(
            led.map(\.id) == [StudioStageVerb.maxID, ImageGenAction.reference.rawValue, ImageGenAction.save.rawValue, StudioStageVerb.more.id],
            "what leads keeps room for its name")
        let faces = StudioVerbs.faces(hasWords: true)
        expect(
            faces.map(\.id).last == StudioStageVerb.more.id && Set(faces.map(\.id)).count == faces.count,
            "the capsule ends in the way to everything else, and names nothing twice")
        let edit = faces.firstIndex { $0.id == ImageGenAction.reference.rawValue }
        expect(
            edit.map { faces[$0 + 1].id } == StudioStageVerb.animate.id,
            "Animate sits beside the verb that starts the next render from the picture")
        expect(
            !StudioVerbs.faces(hasWords: false).contains { $0.id == ImageGenAction.again.rawValue },
            "a kept picture with no words is not offered to be asked for again")
        expect(
            StudioVerbs.working(out: 1).map(\.id) == ["stop", "more"]
                && StudioVerbs.working(out: 3).map(\.id) == ["stop", "stopall", "more"],
            "a render can be stopped, and all of them when there are several")
        expect(
            StudioStageVerb(.reference).title == ImageGenAction.reference.phoneTitle,
            "a verb keeps Core's word through the capsule's face")
    }

    static func chips(_ expect: (Bool, String) -> Void) {
        var slot = ImageGenSlot(endpoint: ImageGenEndpoint(host: "arch"))
        slot.setEngine(.quality)
        let full = StudioChips.read(slot: slot, engineBlocked: false)
        expect(
            full.map(\.kind) == [
                .field(.engine), .field(.aspect), .field(.size), .field(.detail), .cutout, .avoid, .seed,
                .reference,
            ],
            "the quality engine offers every decision, in Core's order, then the switches")
        expect(
            full.first { $0.kind == .field(.aspect) }?.value == slot.aspect.short,
            "a chip says Core's value for it")
        slot.setEngine(.fast)
        let fast = StudioChips.read(slot: slot, engineBlocked: false)
        expect(
            !fast.contains { $0.kind == .field(.detail) } && !fast.contains { $0.kind == .cutout }
                && !fast.contains { $0.kind == .avoid },
            "the fast engine offers no detail, no cutout and no avoid list")
        slot.hold(ImageGenReference(path: "/tmp/ref.png"))
        let edit = StudioChips.read(slot: slot, engineBlocked: false)
        expect(
            edit.first { $0.kind == .field(.aspect) }.map { $0.value == ImageGenWords.aspectOriginal && !$0.isEnabled } == true
                && edit.first { $0.kind == .field(.size) }?.isEnabled == false,
            "while a picture is held the size follows it and the shape and size chips stand down")
        expect(
            edit.first { $0.kind == .reference }?.isOn == true,
            "and the reference chip says one is held")
        expect(
            StudioChips.read(slot: slot, engineBlocked: true).first?.isWarning == true,
            "the engine chip wears the warning when the machine lacks its files")
        expect(
            full.allSatisfy { $0.spoken.hasPrefix($0.label) },
            "every chip is read aloud as its decision and then its value")
    }

    /// A picture made in the cloud: what of the dock speaks of it, what can still be done while one is out,
    /// and how one that did not come reads.
    static func cloud(_ expect: (Bool, String) -> Void) {
        func scene(_ state: ImageGenDemo.State) -> ImageGenDemo.Scene {
            ImageGenDemo.scene(state) { "/nonexistent/\($0).png" }
        }
        let slot = scene(.cloud).desk.slot
        let chips = StudioChips.read(slot: slot, engineBlocked: false)
        let painter = chips.first { $0.kind == .field(.engine) }
        expect(
            painter?.leavesNetwork == true && painter?.symbol == CloudWords.symbol,
            "while the cloud paints, the chip that says who paints is the one that is lit")
        expect(
            painter?.spoken.hasSuffix(CloudWords.leaves) == true,
            "and it is read aloud with what that means for the words")
        expect(
            chips.map(\.kind) == [.field(.engine), .field(.aspect), .field(.size)]
                + (slot.cutoutApplies ? [.cutout] : []) + [.reference],
            "the cloud is offered no detail, no avoid list and no seed, which it would ignore")
        expect(
            !StudioChips.read(slot: ImageGenSlot(endpoint: ImageGenEndpoint(host: "arch")), engineBlocked: false)
                .contains(where: \.leavesNetwork),
            "and nothing on a computer of one's own says it leaves the network")
        expect(
            StudioVerbs.working(canStop: false, out: 1).map(\.id) == ["more"],
            "one the cloud has cannot be taken back, so no Stop is offered for it")

        let refused = scene(.cloudRefused).desk.watched.map { StudioTileFace($0, sketch: nil) }
        expect(
            refused?.isRefused == true && refused?.symbol != "exclamationmark.triangle.fill",
            "a picture a rule stopped wears that rule's mark and not the warning of a fault")
        let failed = scene(.failed).desk.watched.map { StudioTileFace($0, sketch: nil) }
        expect(failed?.isRefused == false, "and a real failure keeps the warning")
        let resting = scene(.cloudWaiting).desk.watched.map { StudioTileFace($0, sketch: nil) }
        expect(resting?.rests == true && resting?.isFailed == false, "one that waits for tomorrow only waits")
        expect(
            StudioRemedy.instead(
                StudioOtherPainter(
                    source: .cloud, title: CloudWords.thisOne, detail: CloudWords.thisOneDetail(1, left: 5))
            ).detail == CloudWords.thisOneDetail(1, left: 5)
                && StudioRemedy.failed().allSatisfy { $0.detail == nil },
            "the one way on that takes a picture says so before it is pressed")
        press(expect)
    }

    /// Generate says what a press takes, as much of it as the button has room for.
    private static func press(_ expect: (Bool, String) -> Void) {
        let button = StudioGoButton()
        let bare = button.intrinsicContentSize
        button.cost = StudioGoButton.Cost(short: CloudWords.uses(2), long: CloudWords.uses(2, of: 34))
        expect(
            button.intrinsicContentSize.height == bare.height,
            "the line under Generate does not move the dock")
        button.cost = nil
        expect(button.intrinsicContentSize == bare, "and leaves nothing behind when a computer paints again")
    }

    static func folding(_ expect: (Bool, String) -> Void) {
        func arrange(
            _ width: Double, _ height: Double, dock: Double = 140, isBare: Bool = false
        ) -> StudioArrangement {
            StudioFolding.arrange(width: width, height: height, chrome: 60, dock: dock, isBare: isBare)
        }
        expect(arrange(959, 800).shelf == .strip, "under 960 points the shelf is a strip")
        expect(arrange(960, 800).shelf == .rail, "at 960 it is a rail")
        expect(
            [400, 700, 1200].allSatisfy { arrange($0, 500).chips == .row },
            "the chips stay in view in a low window, where folding them would free nothing")
        expect(arrange(700, 460).shelf == .away, "a strip that would leave no picture worth showing stands aside")
        expect(arrange(1200, 460).shelf == .rail, "and a rail never does")
        expect(arrange(700, 560, dock: 260).shelf == .away, "nor is there room for one over a dock full of words")
        expect(
            arrange(700, 800, isBare: true).shelf == .away && arrange(1200, 800, isBare: true).shelf == .rail,
            "a strip with nothing on it leaves its room to the stage, a rail keeps its place")
        invitation(expect)
    }

    /// An empty stage offers whole rows of ideas, as many as it has room for.
    private static func invitation(_ expect: (Bool, String) -> Void) {
        let view = StudioInvitationView()
        view.show(ImageGenBrief.starters)
        func shown(_ width: CGFloat, _ height: CGFloat) -> (cards: Int, fits: Bool) {
            view.frame = NSRect(origin: .zero, size: view.fitting(NSSize(width: width, height: height)))
            view.layoutSubtreeIfNeeded()
            let cards = all(StudioStarterCard.self, in: view).filter { !$0.isHidden }
            return (cards.count, view.frame.height <= height && cards.allSatisfy { $0.frame.maxY <= view.frame.height })
        }
        expect(shown(620, 400) == (4, true), "a wide stage offers all four ideas in two columns")
        expect(shown(289, 330) == (3, true), "a narrow one offers the rows it has room for")
        expect(shown(289, 90) == (0, true), "and a very small one only its words")
    }

    static func keys(_ expect: (Bool, String) -> Void) {
        func key(_ code: UInt16, _ character: String = "", command: Bool = false, shift: Bool = false, editing: Bool = false) -> StudioKey? {
            StudioKeys.match(
                keyCode: code, character: character, command: command, shift: shift, other: false,
                editing: editing)
        }
        expect(key(36, command: true) == .generate, "⌘↩ generates")
        expect(key(76, command: true) == .generate, "and so does the keypad's")
        expect(key(36) == nil, "↩ alone is a new line in the words")
        expect(key(36, command: true, shift: true) == .several, "⇧⌘↩ asks for several")
        expect(key(53) == .close && key(53, editing: true) == .close, "⎋ is the way out, wherever the keyboard is")
        expect(key(47, ".", command: true) == .stop, "⌘. stops")
        expect(key(51) == .remove && key(117) == .remove, "Delete takes what is on the stage away")
        expect(key(51, editing: true) == nil, "and is a delete in the words")
        expect(key(14, "e", command: true) == .enhance, "⌘E enhances")
        expect(key(14, "e", command: true, shift: true) == .editThis, "⌘⇧E edits this")
        expect(key(15, "r", command: true, shift: true) == .again, "⌘⇧R rolls again")
        expect(key(18, "1", command: true) == .imageLane, "⌘1 is the image lane")
        expect(key(19, "2", command: true) == .videoLane, "⌘2 is the video lane")
        expect(key(1, "s", command: true) == .save, "⌘S saves")
        expect(key(123) == .previousTile && key(124) == .nextTile, "the arrows walk the shelf")
        expect(
            key(123, editing: true) == nil && key(124, editing: true) == nil,
            "but not while words are being edited")
        expect(key(49) == .open, "Space opens the picture full size")
        expect(key(49, editing: true) == nil, "and is a space in the words")
        expect(
            StudioKeys.match(
                keyCode: 36, character: "", command: true, shift: false, other: true, editing: false)
                == nil,
            "a chord with option or control in it is never the Studio's")
        let chords = StudioKey.allCases.filter { $0.chord.command }
        expect(
            Set(chords.map { "\($0.chord.key)\($0.chord.shift)" }).count == chords.count,
            "no two Studio chords are the same")
    }
}
