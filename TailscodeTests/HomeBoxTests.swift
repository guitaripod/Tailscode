import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// Home's box, which is a chat's box with a row of pills over it: whatever lane it is in and however
/// narrow it is, the pills never cover each other or leave the screen, the box keeps its one line, and
/// what shows between the pills is still the board's to press.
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
                    modelWord: "Fable", chip: nil, mark: .claude, effort: "medium", options: ["low", "medium", "high"],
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

    @Test func theBoardIsPressedBetweenThePillsAndAPillIsPressedJustOutsideItself() {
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
