import Foundation
import UIKit
#if canImport(FoundationModels)
import FoundationModels
import MidgarCore
#endif

/// Wraps Apple's on-device Foundation Model to turn a developer's rough draft
/// into a few sharper prompts. All Foundation Models types stay inside this
/// file, behind `#if canImport` + `@available`, so the rest of the app builds
/// and runs unchanged on the iOS 18 baseline (the framework is weak-linked).
@MainActor
final class PromptEnhancer {
    enum Availability: Equatable, Sendable {
        case available
        case unavailable(String)
    }

    /// The model's availability as last read, for the whole app. Reading it asks the system's
    /// model service, and every composer asked on each focus and each keystroke, on the main
    /// thread; the iPad logged 140–330 ms stalls right after a composer took focus. It is read once
    /// when first needed and again off the main thread whenever the app comes forward or is
    /// activated, which is when a person can have turned Apple Intelligence on or off; a hold also
    /// reads it before the deck opens, so a stale "unavailable" never outlives one hold.
    private static var known: Availability?
    private static var refreshing = false
    private static var watchingForeground = false
    /// Whether the model has been warmed since the app last came forward. Every conversation used
    /// to build and warm a session of its own on the main thread the first time its composer took
    /// focus; the model is one per device, so it is warmed once, off the main thread.
    private static var warmed = false

    var availability: Availability {
        if let known = Self.known { return known }
        let read = Self.readAvailability()
        Self.known = read
        Self.watchForeground()
        return read
    }

    /// Reads the model's availability now, off the main thread, and keeps the answer. Called when a
    /// hold is about to open the deck: the deck is the one place that can explain a refusal, so it
    /// must never be handed yesterday's.
    func refresh() async {
        let read = await Task.detached(priority: .userInitiated) {
            PromptEnhancer.readAvailability()
        }.value
        Self.known = read
        Self.watchForeground()
    }

    private static func watchForeground() {
        guard !watchingForeground else { return }
        watchingForeground = true
        for name in [
            UIApplication.willEnterForegroundNotification,
            UIApplication.didBecomeActiveNotification,
        ] {
            NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    PromptEnhancer.warmed = false
                    PromptEnhancer.refreshAvailability()
                }
            }
        }
    }

    private static func refreshAvailability() {
        guard !refreshing else { return }
        refreshing = true
        Task.detached(priority: .utility) {
            let read = PromptEnhancer.readAvailability()
            await MainActor.run {
                PromptEnhancer.known = read
                PromptEnhancer.refreshing = false
            }
        }
    }

    nonisolated private static func readAvailability() -> Availability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard SystemLanguageModel.default.supportsLocale(Locale.current) else {
                return .unavailable(
                    String(localized: "Apple Intelligence doesn't support this language yet."))
            }
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible:
                    return .unavailable(
                        String(localized: "This device doesn't support Apple Intelligence."))
                case .appleIntelligenceNotEnabled:
                    return .unavailable(
                        String(
                            localized:
                                "Turn on Apple Intelligence in Settings to enhance prompts."))
                case .modelNotReady:
                    return .unavailable(
                        String(
                            localized:
                                "The on-device model is still preparing — try again in a moment."))
                @unknown default:
                    return .unavailable(
                        String(localized: "Prompt enhancement isn't available right now."))
                }
            }
        }
        #endif
        return .unavailable(
            String(localized: "Prompt enhancement needs Apple Intelligence on iOS 26."))
    }

    /// Loads the model into memory once, on the first focus since the app came forward, so the
    /// first real generation doesn't pay the cold-start cost.
    func prewarm() {
        guard !Self.warmed else { return }
        guard let state = Self.known else {
            Task {
                await refresh()
                prewarm()
            }
            return
        }
        switch state {
        case .available: MidgarLog.info("enhance: prewarm — model available", category: .ui)
        case .unavailable(let reason): MidgarLog.info(
            "enhance: prewarm — unavailable: \(reason)",
            category: .ui
        )
        }
        guard case .available = state else { return }
        Self.warmed = true
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let instructions = Self.instructions
            Task.detached(priority: .utility) { await ModelWarmth.shared.warm(instructions: instructions) }
        }
        #endif
    }

    /// Produces `PromptEnhancement.suggestionCount` distinct rewrites via guided
    /// generation. A fresh session per call keeps each refine independent (no
    /// transcript accumulation, no cross-talk between drafts).
    func enhance(_ input: String) async throws -> [EnhancedPrompt] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let clipped = String(input.prefix(PromptEnhancement.maxInputCharacters))
            MidgarLog.info("enhance: generating for \(clipped.count) chars…", category: .ui)
            let started = Date()
            let session = LanguageModelSession(instructions: Self.instructions)
            let options = GenerationOptions(temperature: 0.7, maximumResponseTokens: 700)
            do {
                let result: [EnhancedPrompt]
                do {
                    let response = try await session.respond(
                        to: Self.userPrompt(for: clipped),
                        generating: EnhancementSet.self,
                        options: options)
                    result = response.content.suggestions.enumerated().map { index, item in
                        EnhancedPrompt(
                            id: index,
                            label: item.label.trimmingCharacters(in: .whitespacesAndNewlines),
                            text: item.prompt.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                } catch where Self.isRefusal(error) {
                    MidgarLog.info("enhance: guided rewrite refused, retrying as text: \(error.localizedDescription)", category: .ui)
                    result = try await Self.permissiveRewrite(clipped, options: options)
                }
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                MidgarLog.info(
                    "enhance: got \(result.count) suggestions in \(ms)ms — labels=\(result.map(\.label))", category: .ui)
                return result
            } catch {
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                MidgarLog.error("enhance: generation failed after \(ms)ms: \(error)", category: .ui)
                throw error
            }
        }
        #endif
        throw Unavailable()
    }

    private struct Unavailable: Error {}

    #if canImport(FoundationModels)
    /// Whether the system turned the draft down rather than failed at it. iOS 27 throws
    /// `LanguageModelError` where iOS 26 threw the session's own `GenerationError`, and an app
    /// built with either SDK meets both.
    @available(iOS 26.0, *)
    nonisolated private static func isRefusal(_ error: any Error) -> Bool {
        if #available(iOS 27.0, *), let error = error as? LanguageModelError {
            switch error {
            case .guardrailViolation, .refusal: return true
            default: return false
            }
        }
        switch error as? LanguageModelSession.GenerationError {
        case .guardrailViolation, .refusal: return true
        default: return false
        }
    }

    /// Rewrites the draft as plain text under Apple's permissive transformation guardrails. The
    /// default guardrails refuse ordinary coding drafts as "sensitive", and the permissive ones
    /// apply only to text output, so guided generation cannot use them.
    @available(iOS 26.0, *)
    private static func permissiveRewrite(
        _ draft: String, options: GenerationOptions
    ) async throws -> [EnhancedPrompt] {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions)
        let response = try await session.respond(to: textPrompt(for: draft), options: options)
        return parseRewrites(response.content)
    }

    /// Reads `Label :: prompt` lines; a reply that ignores the format becomes one card.
    nonisolated static func parseRewrites(_ text: String) -> [EnhancedPrompt] {
        let lines = text.split(whereSeparator: \.isNewline).compactMap { line -> (String, String)? in
            let parts = line.components(separatedBy: "::")
            guard parts.count >= 2 else { return nil }
            let label = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "-*•0123456789. ").union(.whitespaces))
            let body = parts.dropFirst().joined(separator: "::").trimmingCharacters(in: .whitespaces)
            return body.isEmpty ? nil : (label, body)
        }
        if lines.isEmpty {
            let whole = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return whole.isEmpty ? [] : [EnhancedPrompt(id: 0, label: String(localized: "Refined"), text: whole)]
        }
        return lines.prefix(PromptEnhancement.suggestionCount).enumerated().map { index, item in
            EnhancedPrompt(id: index, label: item.0.isEmpty ? String(localized: "Refined") : item.0, text: item.1)
        }
    }

    private static func textPrompt(for draft: String) -> String {
        """
        Rewrite the following coding request in three distinctly different ways. Answer with \
        exactly three lines and nothing else, each written as a 2 to 4 word label naming its \
        angle, then " :: ", then the rewritten prompt on the same line.

        Request:
        \(draft)
        """
    }
    #endif

    private static let instructions = """
        You are a prompt engineer. Rewrite a developer's rough request into a prompt optimized \
        for an AI coding agent (a large language model with access to the codebase). \
        An optimized prompt: states the task as a direct imperative; names the goal and the \
        desired end state so the agent can verify when it is done; includes every concrete \
        detail the developer gave — file names, symbols, error messages, versions, numbers — \
        verbatim; makes implicit constraints explicit (what must not change, edge cases to \
        handle); and contains no greetings, politeness, filler, or meta-commentary about \
        prompting. Never answer the request, write the code, or invent requirements or details \
        the developer didn't imply. Keep each rewrite tight: a few sentences at most, with no \
        preamble.
        """

    private static func userPrompt(for draft: String) -> String {
        """
        Rewrite the following coding request in three distinctly different ways, and give each a \
        short label naming its angle (for example "More specific", "Adds constraints", or "Step by \
        step"). Preserve the meaning — just make each one a stronger prompt for a coding agent.

        Request:
        \(draft)
        """
    }
}

#if canImport(FoundationModels)
/// Holds the one warmed session, so the model it loaded stays resident until the system lets it
/// go, without the main thread building or warming it.
@available(iOS 26.0, *)
private actor ModelWarmth {
    static let shared = ModelWarmth()
    private var session: LanguageModelSession?

    func warm(instructions: String) {
        let session = LanguageModelSession(instructions: instructions)
        session.prewarm()
        self.session = session
    }
}

@available(iOS 26.0, *)
@Generable
private struct EnhancementSet {
    @Guide(description: "Exactly three rewrites of the request, each taking a clearly different angle", .count(3))
    var suggestions: [EnhancementItem]
}

@available(iOS 26.0, *)
@Generable
private struct EnhancementItem {
    @Guide(description: "A 2 to 4 word label naming this rewrite's angle, e.g. 'More specific' or 'Adds constraints'")
    var label: String

    @Guide(description: "The rewritten prompt: clearer and more specific, preserving the developer's intent and every concrete detail")
    var prompt: String
}
#endif
