import Foundation
import MidgarCore
import TailscodeCore

/// Drives on-device prompt enhancement.
///
/// Generation is strictly on demand: nothing runs while the user types — the
/// model only spins up when they hold Send (`requestNow`). The input is
/// clipped before it reaches the model, and a result is cached by its exact
/// input so re-opening the overlay for an unchanged draft is instant.
@MainActor
final class PromptEnhancementController {
    enum Status: Equatable {
        case idle
        case generating
        case ready([EnhancedPrompt])
        case failed
        case unavailable(String)
    }

    /// What the words are for. A coding brief is sharpened by the on-device model; a picture brief
    /// is written out by the helper on the machine that paints, the same one the studio's
    /// Enhance chip asks. Switching drops what was cached, because a rewrite is for one purpose.
    enum Mode: Equatable {
        case coding
        case image
        case video
    }

    var mode: Mode = .coding {
        didSet {
            guard mode != oldValue else { return }
            generationTask?.cancel()
            generatedInput = nil
            status = .idle
        }
    }

    private let enhancer = PromptEnhancer()
    private var generationTask: Task<Void, Never>?

    /// The input backing the cached `.ready` result, if any.
    private var generatedInput: String?
    /// The most recent trimmed draft the controller has seen.
    private(set) var latestInput = ""

    private(set) var status: Status = .idle {
        didSet { if status != oldValue { onStatusChange?(status) } }
    }
    var onStatusChange: ((Status) -> Void)?

    var isEnabled: Bool { AppPreferences.promptEnhancement }

    var isAvailable: Bool {
        guard isEnabled else { return false }
        if case .available = enhancer.availability { return true }
        return false
    }

    private var unavailableReason: String? {
        if case .unavailable(let reason) = enhancer.availability { return reason }
        return nil
    }

    /// True only when the cached suggestions match the current draft — used to
    /// light the composer's "hold to enhance" hint without lying about staleness.
    var hasFreshSuggestions: Bool {
        if case .ready = status { return generatedInput == latestInput }
        return false
    }

    /// Warms the model into memory the moment the composer gains focus, so the
    /// first real generation doesn't pay the cold-start cost.
    func prewarm() {
        guard mode == .coding, isEnabled else { return }
        enhancer.prewarm()
    }

    /// Reads availability again, off the main thread, before a hold opens the deck.
    func refreshAvailability() async {
        await enhancer.refresh()
    }

    /// Feeds live composer text. Never generates — it only tracks the draft
    /// and drops a cached result once the draft stops matching it. Cheap to
    /// call on every keystroke.
    func updateInput(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        latestInput = text
        guard mode == .coding, isAvailable else { return }
        guard Self.isEnhanceable(text) else {
            generationTask?.cancel()
            generatedInput = nil
            if status != .idle, unavailableReason == nil { status = .idle }
            return
        }
    }

    /// Called when the user opens the overlay: guarantees suggestions for the
    /// exact current draft, showing a visible loading state if we have to wait.
    /// Returns `false` when the draft is too short to enhance.
    @discardableResult
    func requestNow(for raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        latestInput = text
        if mode != .coding {
            if text == generatedInput, case .ready = status { return true }
            paint(text)
            return true
        }
        if let reason = unavailableReason {
            MidgarLog.info("enhance: requestNow — unavailable", category: .ui)
            status = .unavailable(reason)
            return true
        }
        guard Self.isEnhanceable(text) else {
            MidgarLog.info(
                "enhance: requestNow — draft too short (\(text.count) chars)", category: .ui)
            status = .unavailable(
                String(localized: "Add a bit more detail, then hold Send to refine it."))
            return true
        }
        if text == generatedInput, case .ready = status {
            MidgarLog.info("enhance: requestNow — serving cached suggestions", category: .ui)
            return true
        }
        MidgarLog.info("enhance: requestNow — generating", category: .ui)
        generate(text)
        return true
    }

    func retry() {
        if mode != .coding {
            guard !latestInput.isEmpty else { return }
            paint(latestInput)
            return
        }
        guard Self.isEnhanceable(latestInput) else { return }
        generate(latestInput)
    }

    /// Has the helper write the picture brief out. It answers with the paragraph and the shape it
    /// wants, which ride on the one card; no helper anywhere says so instead of offering a retry
    /// that cannot work, and a rewrite already out (the Enhance chip's) is a retry rather than a
    /// second request the studio would silently drop.
    private func paint(_ text: String) {
        generationTask?.cancel()
        let writing = mode
        let busy = writing == .video ? ForgeRunner.shared.enhancing : ImageStudio.shared.enhancing
        guard !busy else {
            status = .failed
            return
        }
        status = .generating
        let helper = writing == .video ? ForgeRunner.shared.helper : ImageStudio.shared.helper
        let handle: @MainActor @Sendable (Result<(String, ImageGenAspect?), ImageGenEnhancer.Failure>) -> Void = {
            [weak self] result in
            guard let self, self.mode == writing else { return }
            switch result {
            case .success(let written):
                guard !written.0.isEmpty else {
                    self.status = .failed
                    return
                }
                self.generatedInput = text
                self.status = .ready([
                    EnhancedPrompt(
                        id: 0,
                        label: helper?.name
                            ?? (writing == .video ? ForgeSurface.title : ImageGenSurface.title),
                        text: written.0, aspect: written.1)
                ])
            case .failure(let failure):
                self.generatedInput = nil
                switch failure {
                case .refused(let reason):
                    self.status = .unavailable(reason)
                default:
                    self.status =
                        helper == nil ? .unavailable(ImageGenWords.enhanceMissing) : .failed
                }
            }
        }
        if writing == .video {
            ForgeRunner.shared.enhance(text, completion: handle)
        } else {
            ImageStudio.shared.enhance(text, completion: handle)
        }
    }

    private func generate(_ text: String) {
        generationTask?.cancel()
        status = .generating
        generationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let prompts = try await self.enhancer.enhance(text)
                guard !Task.isCancelled else { return }
                let clean = prompts.filter {
                    !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                self.generatedInput = clean.isEmpty ? nil : text
                if clean.isEmpty {
                    MidgarLog.info("enhance: no usable suggestions returned", category: .ui)
                    self.status = .failed
                } else {
                    MidgarLog.info("enhance: ready with \(clean.count) cards", category: .ui)
                    self.status = .ready(clean)
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                MidgarLog.info("enhance: generation error surfaced", category: .ui)
                self.status = .failed
            }
        }
    }

    func cancel() {
        generationTask?.cancel()
    }

    /// Whether the draft holds enough to enhance: so many characters and so many words. Asked on
    /// every key, so it stops reading the moment both are there.
    static func isEnhanceable(_ trimmed: String) -> Bool {
        var characters = 0
        var words = 0
        var inWord = false
        for character in trimmed {
            characters += 1
            if character.isWhitespace {
                inWord = false
            } else if !inWord {
                inWord = true
                words += 1
            }
            if characters >= PromptEnhancement.minCharacters, words >= PromptEnhancement.minWords { return true }
        }
        return false
    }
}
