import TailscodeCore

/// A paragraph written by the helper for a box that takes nothing until it is whole: a card on Home, and
/// the clips' page.
///
/// Each is a run of its own. The studio's own box follows its paragraph as it grows, and one that somebody
/// else asked for must neither end up in it nor keep it from asking.
@MainActor
enum StudioWriter {
    /// The words, the shape they want and who wrote them.
    struct Paragraph {
        let words: String
        let aspect: ImageGenAspect?
        let helper: ImageGenHelper
    }

    typealias Written = Result<Paragraph, ImageGenEnhancer.Failure>

    static func write(
        _ brief: String, as ask: ImageGenRewriteAsk, by writers: [ImageGenHelper],
        completion: @escaping @MainActor @Sendable (Written) -> Void
    ) {
        let rewriter = ImageGenRewriter(home: StudioPlatform.home)
        rewriter.start(
            brief: brief, ask: ask, writers: writers, on: StudioPlatform.modelPlaces,
            onChange: { draft in
                guard draft?.isWriting != true else { return }
                withExtendedLifetime(rewriter) { MainThread.call { completion(reading(draft)) } }
            })
    }

    private static func reading(_ draft: ImageGenRewriteDraft?) -> Written {
        guard let draft else {
            return .failure(YourModelStore.current() == nil ? .unreachable : .refused(ImageGenRewriteWords.nobodyWrites))
        }
        if case .failed(let reason) = draft.phase { return .failure(.refused(reason)) }
        guard draft.isUsable else { return .failure(.unreadable) }
        return .success(Paragraph(words: draft.written, aspect: draft.aspect, helper: draft.helper))
    }
}

extension ImageStudio {
    /// The brief of a picture written out for somebody who is not the studio, told what the studio's own
    /// choices are.
    func write(_ brief: String, completion: @escaping @MainActor @Sendable (StudioWriter.Written) -> Void) {
        StudioWriter.write(
            brief,
            as: ImageGenRewriteAsk(brief: brief, context: slot.rewriteContext(aspectChosen: aspectChosen)),
            by: BriefWriters.now(inCloud: slot.paintsInCloud), completion: completion)
    }
}
