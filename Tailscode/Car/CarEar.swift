import MidgarCore
import TailscodeCore
import UIKit

/// Car mode's ear: one take on the phone's own microphone, in English, ended by a tap or by the driver going quiet. It
/// listens through the same on-device engine as the composer's dictation, so nothing said leaves the phone to be
/// understood.
@MainActor
final class CarEar {
    enum Outcome: Equatable {
        case heard(String)
        case nothing
        case unavailable(String)
    }

    /// How long the words may stand still before the take ends by itself, once something was heard.
    static let quietAfterWords: Duration = .milliseconds(1400)
    /// How long a take with nothing heard waits before it gives up.
    static let quietWithNothing: Duration = .seconds(7)

    private let engines = DictationEngines.shared
    private var session: DictationSession?
    private var follower: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var lastWords = ""
    private var continuation: CheckedContinuation<Outcome, Never>?
    var onWords: ((String) -> Void)?
    var level: Double { session?.level ?? 0 }
    var isListening: Bool { session != nil }

    /// Listens until the driver stops talking or `finish()` is called, and says what was heard.
    func listen() async -> Outcome {
        guard session == nil, let recognizer = engines.recognizer else {
            return .unavailable(Localized.text("Listening needs iOS 26."))
        }
        guard let language = await recognizer.language(for: "en-US", hint: "en-US") else {
            return .unavailable(Localized.text("English speech isn't available on this phone."))
        }
        switch await recognizer.readiness(language: language) {
        case .ready:
            break
        case .needsDownload, .downloading:
            Task {
                do {
                    for try await _ in recognizer.prepare(language: language) {}
                } catch {
                    MidgarLog.error("car ear model download failed: \(error)", category: .ui)
                }
            }
            return .unavailable(Localized.text("The speech model is downloading. Try again in a minute."))
        case .unavailable(let problem):
            MidgarLog.error("car ear unavailable: \(problem)", category: .ui)
            return .unavailable(Localized.text("Listening isn't available: check microphone access in Settings."))
        }
        let session = DictationSession(
            capture: engines.demo ? engines.capture() : AppleDictationCapture(route: .car),
            recognizer: recognizer, language: language,
            vocabulary: engines.demo ? DictationDemoRecognizer.vocabulary : Self.vocabulary, atStartOfBox: true)
        self.session = session
        lastWords = ""
        Theme.Haptics.listen()
        await session.open(mode: .handsFree)
        return await withCheckedContinuation { (done: CheckedContinuation<Outcome, Never>) in
            continuation = done
            follower = Task { [weak self] in
                for await snapshot in session.snapshots {
                    guard let self else { return }
                    let words = (snapshot.settled + " " + snapshot.heard).trimmingCharacters(in: .whitespaces)
                    if words != self.lastWords {
                        self.lastWords = words
                        self.onWords?(words)
                        self.arm(after: Self.quietAfterWords)
                    }
                    if let end = snapshot.ended, snapshot.phase == .idle {
                        MidgarLog.info("car ear ended: \(end)", category: .ui)
                        await self.finish()
                        return
                    }
                }
            }
            arm(after: Self.quietWithNothing)
        }
    }

    /// Ends the take now and keeps what was heard.
    func finish() async {
        guard let session else { return }
        self.session = nil
        watchdog?.cancel()
        follower?.cancel()
        let take = await session.finish()
        Theme.Haptics.listenEnd()
        let words = take.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let heard = words.isEmpty ? lastWords : words
        continuation?.resume(returning: heard.isEmpty ? .nothing : .heard(heard))
        continuation = nil
    }

    /// Drops the take and whatever was heard.
    func cancel() async {
        guard let session else { return }
        self.session = nil
        watchdog?.cancel()
        follower?.cancel()
        _ = await session.cancel()
        continuation?.resume(returning: .nothing)
        continuation = nil
    }

    private func arm(after quiet: Duration) {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: quiet)
            guard !Task.isCancelled else { return }
            await self?.finish()
        }
    }

    /// The phrases car mode listens for, given to the engine so a short command is heard as itself.
    private static let vocabulary = DictationVocabulary(
        terms: [], commands: ["allow", "deny", "wait", "status", "read it", "stop it", "quiet", "cancel", "next", "again"])
}
