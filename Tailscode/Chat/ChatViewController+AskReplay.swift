#if DEBUG
    import AgentTestSupport
    import CodingAgentKit
    import Foundation
    import MidgarCore
    import TailscodeCore
    import UIKit

    /// `TAILSCODE_ASK_REPLAY=<seconds>` in the demo world takes the waiting ask off the page and
    /// has the agent write a sentence and ask again every so many seconds — a one-tap question, a
    /// several-answer one, one whose answers stand side by side, then an approval — so the arrival
    /// can be watched, filmed and measured on any device without a machine on the other end. Each
    /// bloom's frame pacing is logged (`AskPacing`).
    extension ChatViewController {
        func replayAsksIfAsked() {
            guard
                let gap = ProcessInfo.processInfo.environment["TAILSCODE_ASK_REPLAY"].flatMap(Double.init),
                let mock = viewModel.backend as? MockBackend
            else { return }
            let sessionID = viewModel.session.id
            let agent = viewModel.backend.agentType
            Task { [weak self] in
                var round = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(max(1, gap)))
                    guard let self else { return }
                    if let waiting = self.pendingQuestion {
                        mock.say(.questionResolved(requestID: waiting.id), in: sessionID)
                    }
                    if let waiting = self.pendingPermission {
                        mock.say(.permissionResolved(requestID: waiting.id), in: sessionID)
                    }
                    try? await Task.sleep(for: .milliseconds(700))
                    round += 1
                    mock.say(.status(.running), in: sessionID)
                    AskPacing.watch(self.collectionView, round: round)
                    guard round % (AskReplay.rounds.count + 1) != 0 else {
                        mock.say(
                            .permission(
                                PermissionRequest(
                                    id: "ask-replay-p\(round)", sessionID: sessionID,
                                    title: "rm -rf build/ && swift build -c release", toolName: "Bash")),
                            in: sessionID)
                        continue
                    }
                    let ask = AskReplay.rounds[(round - 1) % (AskReplay.rounds.count + 1)]
                    mock.say(
                        .messageUpserted(
                            ChatMessage(
                                id: "ask-replay-\(round)", role: .assistant, agentType: agent,
                                parts: [MessagePart(id: "t", kind: .text(ask.lead))], createdAt: Date()),
                            replaceParts: true),
                        in: sessionID)
                    mock.say(
                        .question(
                            QuestionRequest(
                                id: "ask-replay-q\(round)", sessionID: sessionID, questions: [ask.item])),
                        in: sessionID)
                }
            }
        }
    }

    /// How evenly a bloom is drawn: from the frame a card first shows until its bloom is over,
    /// how many frames the main thread drew, how many it missed and its longest frame, logged once
    /// per card. A frame is missed for every display refresh a callback came late by.
    @MainActor
    private final class AskPacing: NSObject {
        private static var current: AskPacing?
        private weak var list: UICollectionView?
        private let round: Int
        private let asked = CACurrentMediaTime()
        private var shown: CFTimeInterval?
        private var last: CFTimeInterval?
        private var frames = 0
        private var missed = 0
        private var worst: CFTimeInterval = 0
        private var link: CADisplayLink?

        private init(list: UICollectionView, round: Int) {
            self.list = list
            self.round = round
        }

        static func watch(_ list: UICollectionView, round: Int) {
            current?.link?.invalidate()
            let pacing = AskPacing(list: list, round: round)
            let link = CADisplayLink(target: pacing, selector: #selector(step))
            link.preferredFrameRateRange = MidgarFrameRate.follow.range()
            link.add(to: .main, forMode: .common)
            pacing.link = link
            current = pacing
        }

        @objc private func step(_ link: CADisplayLink) {
            guard let list, link.timestamp - asked < 6 else { return stop() }
            guard let shown else {
                if list.visibleCells.contains(where: { $0 is AskArrivalCell }) {
                    self.shown = link.timestamp
                    last = link.timestamp
                }
                return
            }
            if let last {
                let gap = link.timestamp - last
                let refresh = max(link.targetTimestamp - link.timestamp, 1.0 / 240)
                frames += 1
                missed += max(0, Int((gap / refresh).rounded()) - 1)
                worst = max(worst, gap)
            }
            last = link.timestamp
            guard link.timestamp - shown >= AskCurtain.Bloom.total + 0.1 else { return }
            MidgarLog.info(
                "Ask bloom \(round): \(frames) frames, \(missed) missed, longest \(Int((worst * 1000).rounded())) ms",
                category: .performance)
            stop()
        }

        private func stop() {
            link?.invalidate()
            link = nil
        }
    }

    private enum AskReplay {
        struct Round {
            let lead: String
            let item: QuestionRequest.Item
        }

        static let rounds: [Round] = [
            Round(
                lead: "The notes screen is wired up. One thing before I write the storage layer:",
                item: QuestionRequest.Item(
                    question: "Which database should the notes live in?",
                    header: "Storage",
                    options: [
                        QuestionRequest.Option(label: "SQLite", description: "One file beside the app"),
                        QuestionRequest.Option(label: "Postgres", description: "The server sync already runs"),
                    ],
                    multiple: false, custom: true)),
            Round(
                lead: "Both variants render behind the flag. One decision before I flip it on:",
                item: QuestionRequest.Item(
                    question: "Which surfaces should the experiment run on?",
                    header: "Target surfaces",
                    options: [
                        QuestionRequest.Option(label: "Web checkout", description: "Fastest read on significance"),
                        QuestionRequest.Option(label: "In-app paywall", description: "Needs an app release to change"),
                        QuestionRequest.Option(label: "Renewal reminder", description: "Mirrors the checkout variant"),
                    ],
                    multiple: true, custom: true)),
            Round(
                lead: "The migration is ready to run.",
                item: QuestionRequest.Item(
                    question: "Run it against staging first?",
                    header: "",
                    options: [
                        QuestionRequest.Option(label: "Staging first", description: ""),
                        QuestionRequest.Option(label: "Production", description: ""),
                    ],
                    multiple: false, custom: false)),
        ]
    }
#endif
