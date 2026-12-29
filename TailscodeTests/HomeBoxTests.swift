import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// Home's box, which is a chat's box with a row of pills over it: whatever lane it is in and however
/// narrow it is, the pills never cover each other or leave the screen, the box keeps its one line, and
/// what shows beside the pills is still the board's to press.
@MainActor
struct HomeBoxTests {
    nonisolated private static let widths: [CGFloat] = [320, 375, 402, 440, 744]

    private func bar(width: CGFloat, lane: QuickAskLane = .chat, destination: String = "pulse-server · studio") -> HomeComposerBar {
        let bar = HomeComposerBar(frame: CGRect(x: 0, y: 0, width: width, height: 120))
        bar.setLane(lane, animated: false)
        bar.setContext(icon: UIImage(systemName: "desktopcomputer"), title: destination, menu: UIMenu(children: []))
        if !lane.needsRenderer {
            bar.setDial(
                .init(
                    modelWord: "Fable", chip: nil, mark: MarkLook(.claude), effort: "medium", options: ["low", "medium", "high"],
                    choosesModel: true))
        }
        fit(bar)
        return bar
    }

    private func fit(_ bar: UIView) {
        bar.frame.size = bar.systemLayoutSizeFitting(
            CGSize(width: bar.frame.width, height: 0), withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        bar.setNeedsLayout()
        bar.layoutIfNeeded()
    }

    /// The pills that stand in the row, each where it is drawn in the bar.
    private func stood(in bar: HomeComposerBar) -> [CGRect] {
        var found: [CGRect] = []
        func walk(_ view: UIView) {
            guard !view.isHidden else { return }
            if view is ChatChip || view is ModelDialPill { return found.append(view.convert(view.bounds, to: bar)) }
            view.subviews.forEach(walk)
        }
        walk(bar.pills)
        return found.sorted { $0.minX < $1.minX }
    }

    @Test(arguments: widths) func everyPillOfAChatAndAQuestionIsInSight(width: CGFloat) {
        for lane in [QuickAskLane.chat, .ask] {
            for destination in ["studio", "pulse-server · studio", "a-rather-long-project-name · a-machine-with-a-long-name"] {
                let pills = stood(in: bar(width: width, lane: lane, destination: destination))
                #expect(pills.count == (lane == .chat ? 3 : 4))
                #expect(pills.allSatisfy { $0.minX >= 15.5 && $0.maxX <= width - 15.5 }, "\(lane) \(destination) \(pills)")
                #expect(zip(pills, pills.dropFirst()).allSatisfy { $0.maxX < $1.minX }, "\(lane) \(destination) \(pills)")
            }
        }
    }

    @Test(arguments: widths) func theBoxIsAChatsBoxInEveryLane(width: CGFloat) {
        let chat = ComposerView(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        fit(chat)
        for lane in QuickAskLane.order {
            #expect(bar(width: width, lane: lane).dictationBox.bounds.height == chat.dictationBox.bounds.height, "\(lane)")
        }
    }

    @Test func theBoardIsPressedBesideThePillsAndAPillIsPressedJustOutsideItself() {
        let bar = bar(width: 440, destination: "studio")
        let pills = stood(in: bar)
        let last = pills[pills.count - 1]
        #expect(!bar.point(inside: CGPoint(x: last.maxX + 40, y: last.midY), with: nil))
        for pill in pills {
            #expect(bar.point(inside: CGPoint(x: pill.midX, y: pill.minY - 8), with: nil))
            let hit = bar.hitTest(CGPoint(x: pill.midX, y: pill.midY), with: nil)
            #expect(hit?.isDescendant(of: bar.pills) == true)
        }
        #expect(bar.hitTest(CGPoint(x: 200, y: bar.dictationBox.frame.midY), with: nil) != nil)
    }

    @Test(arguments: [QuickAskLane.chat, .ask]) func noFingerIsLostBetweenTwoPills(lane: QuickAskLane) {
        let bar = bar(width: 420, lane: lane, destination: "macbook")
        let pills = stood(in: bar)
        #expect(pills.allSatisfy { $0.height >= 36 })
        for x in stride(from: pills[0].minX, to: pills[pills.count - 1].maxX, by: 1) {
            for y in [pills[0].minY - 7, pills[0].midY, pills[0].maxY + 7] {
                let hit = bar.hitTest(CGPoint(x: x, y: y), with: nil)
                #expect(hit is UIControl && hit?.isDescendant(of: bar.pills) == true, "\(lane) \(x) \(y)")
            }
        }
    }

    /// The bar in a window, walked through `lanes` the way a tap or a drag walks them, `pause` apart, and then
    /// left to settle.
    private func walked(through lanes: [QuickAskLane], pause: Duration) async throws -> (HomeComposerBar, UIWindow) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 400)
        let bar = bar(width: 402)
        window.addSubview(bar)
        window.isHidden = false
        window.layoutIfNeeded()
        bar.pills.image.update(slot: ImageStudio.shared.slot, sighting: nil, referenceMenu: UIMenu(children: []))
        bar.pills.video.update(board: ForgeRunner.shared.board)
        for lane in lanes {
            bar.setLane(lane, animated: true)
            if lane.needsRenderer { bar.setDial(nil) } else {
                bar.setDial(
                    .init(
                        modelWord: "Fable", chip: nil, mark: MarkLook(.claude), effort: "medium",
                        options: ["low", "medium", "high"], choosesModel: true))
            }
            try await Task.sleep(for: pause)
        }
        try await Task.sleep(for: .milliseconds(500))
        fit(bar)
        return (bar, window)
    }

    @Test(arguments: [30, 120, 500]) func pillsAnswerInTheirOwnPlaceHoweverFastTheLanesAreWalked(pause: Int) async throws {
        let around: [QuickAskLane] = [.ask, .image, .video, .chat]
        for last in around {
            let rounds = pause < 400 ? 2 : 1
            let lanes = (0..<rounds).flatMap { _ in around } + around.prefix { $0 != last } + [last]
            let (bar, window) = try await walked(through: lanes, pause: .milliseconds(pause))
            defer { window.isHidden = true }
            let pills = stood(in: bar)
            #expect(zip(pills, pills.dropFirst()).allSatisfy { $0.maxX < $1.minX }, "\(last) \(pills)")
            #expect(last.needsRenderer ? pills.count > 3 : pills.count == (last == .chat ? 3 : 4), "\(last) \(pills)")
            for pill in pills where pill.maxX < 402 {
                let hit = bar.hitTest(CGPoint(x: pill.midX, y: pill.midY), with: nil)
                #expect(hit?.isDescendant(of: bar.pills) == true && !(hit is UIScrollView), "\(last) \(pill)")
            }
        }
    }

    @Test func pillsAnswerWhileTheLaneIsStillArriving() async throws {
        let (bar, window) = try await walked(through: [], pause: .zero)
        defer { window.isHidden = true }
        bar.setLane(.ask, animated: true)
        try await Task.sleep(for: .milliseconds(60))
        for pill in stood(in: bar) {
            let at = bar.convert(CGPoint(x: pill.midX, y: pill.midY), to: window)
            #expect(window.hitTest(at, with: nil)?.isDescendant(of: bar.pills) == true, "\(pill)")
        }
    }

    @Test func aLineAboutATakeStandsInTheBoxAndOnlyGrowsItWhereWordsAre() {
        let bar = bar(width: 402)
        let status = DictationHintView()
        status.show(DictationHint(text: "Tap to stop", timer: "0:01", style: .live, isLesson: true), undoAvailable: false)
        let rest = bar.dictationBox.bounds.height
        bar.dictationShowStatus(status, shown: true, sharesLine: true)
        fit(bar)
        #expect(bar.dictationBox.bounds.height == rest)
        bar.setText("Look at the reconnect test")
        bar.dictationShowStatus(status, shown: true, sharesLine: false)
        fit(bar)
        #expect(bar.dictationBox.bounds.height > rest + 20)
        bar.dictationShowStatus(status, shown: false, sharesLine: false)
        fit(bar)
        #expect(abs(bar.dictationBox.bounds.height - rest) < 1)
    }

    @Test func aLessonThatHasBeenReadLeavesOnlyTheTime() {
        let status = DictationHintView()
        let hint = DictationHint(text: "Release to keep · ‹ slide to cancel", timer: "0:04", style: .live, isLesson: true)
        func reach(terse: Bool) -> CGFloat {
            status.show(hint, undoAvailable: false, terse: terse)
            status.bounds.size = CGSize(width: 400, height: 40)
            status.setNeedsLayout()
            status.layoutIfNeeded()
            return status.reach
        }
        let whole = reach(terse: false)
        #expect(reach(terse: true) < whole / 2)
        #expect(reach(terse: false) == whole)
    }
}

/// The voice across the box: a ribbon that followed a take through any frames, in time or late, shows
/// just the bars of one that is handed the same take whole, but for the one still being heard, which is
/// drawn as it opens and again as it closes.
@MainActor
struct DictationRibbonTests {
    private func ribbon(width: CGFloat = 220) -> DictationRibbon {
        let ribbon = DictationRibbon(frame: CGRect(x: 0, y: 0, width: width, height: 32))
        ribbon.translatesAutoresizingMaskIntoConstraints = true
        ribbon.setShown(true, animated: false)
        ribbon.layoutIfNeeded()
        return ribbon
    }

    private struct Bar: Hashable {
        let x: Int
        let height: Int
        let ink: String
    }

    /// Every bar laid on the strip but the one still being heard, by its place, its height and its colour.
    private func bars(of ribbon: DictationRibbon, but heard: Int? = nil) -> Set<Bar> {
        let strip = ribbon.subviews.first?.layer.sublayers?.first
        return Set((strip?.sublayers ?? []).map {
            Bar(
                x: Int(($0.position.x * 10).rounded()), height: Int(($0.bounds.height * 2).rounded()),
                ink: $0.backgroundColor.map { "\($0.components ?? [])" } ?? "-")
        }.filter { bar in heard.map { bar.x != Int(((1.5 + Double($0) * 6) * 10).rounded()) } ?? true })
    }

    @Test func aRibbonThatFollowedATakeShowsWhatOneHandedItWholeDoes() {
        let walked = ribbon()
        var wave = DictationWave()
        var time = 100.0
        for step in 0..<400 {
            time += [0.033, 0.033, 0.05, 0.017, step % 97 == 0 ? 0.7 : 0.033][step % 5]
            wave.feed(level: 0.5 + 0.5 * sin(Double(step) * 0.7), words: step / 9, at: time)
            walked.follow(wave, danger: false)
        }
        let whole = ribbon()
        whole.follow(wave, danger: false)
        #expect(bars(of: whole, but: wave.newest).count == bars(of: whole).count - 1)
        #expect(bars(of: walked, but: wave.newest) == bars(of: whole, but: wave.newest))
        #expect(!walked.follow(wave, danger: false))
        walked.follow(wave, danger: true)
        #expect(Set(bars(of: walked).map(\.ink)).count == 1)
    }

    @Test func theVoiceSinksToOneFlatLineAndARibbonPutAwayStartsOver() {
        let ribbon = ribbon()
        var wave = DictationWave()
        for step in 0..<60 { wave.feed(level: 0.9, words: 0, at: Double(step) * 0.033) }
        ribbon.follow(wave, danger: false)
        #expect(Set(bars(of: ribbon).map(\.height)).count > 1)
        ribbon.sink()
        #expect(bars(of: ribbon).allSatisfy { $0.height == Int(DictationRibbon.barWidth * 2) })
        #expect(Set(bars(of: ribbon).map(\.ink)).count == 1)
        ribbon.setShown(false, animated: false)
        #expect(ribbon.subviews.first?.layer.sublayers?.first?.animationKeys()?.contains("slide") != true)
    }
}
