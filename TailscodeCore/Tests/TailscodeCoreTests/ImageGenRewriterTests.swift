import Foundation
import Testing

@testable import TailscodeCore

@Suite("The helper's paragraph is told only to whoever still wants it")
struct ImageGenRewriterTests {
    /// Nothing listens there, so every rewrite is two pieces of news: it began, and it failed.
    private let nobody = ImageGenHelper(address: "http://127.0.0.1:1", model: "writer")

    private func start(_ brief: String, on rewriter: ImageGenRewriter, _ heard: Heard) {
        rewriter.start(
            brief: brief, context: ImageGenRewriteContext(), filed: nobody, near: nil,
            onHelper: { _ in }, onChange: { heard.note($0) })
    }

    @Test("One that was overtaken says nothing, not even what it had already sent on its way")
    func overtaken() async {
        let home = Doorstep()
        let heard = Heard()
        let rewriter = ImageGenRewriter(home: home.take)
        start("first", on: rewriter, heard)
        #expect(await home.holds(2))
        start("second", on: rewriter, heard)
        #expect(await home.holds(4))
        home.open()
        #expect(heard.drafts.map { $0?.original } == ["second", "second"])
        #expect(heard.drafts.first??.isWriting == true && heard.drafts.last??.isWriting == false)
    }

    @Test("One that was put away says nothing more")
    func cancelled() async {
        let home = Doorstep()
        let heard = Heard()
        let rewriter = ImageGenRewriter(home: home.take)
        start("first", on: rewriter, heard)
        #expect(await home.holds(2))
        rewriter.cancel()
        home.open()
        #expect(heard.drafts.isEmpty)
    }
}

/// Holds what is brought home until somebody opens the door, the way a busy main thread does.
private final class Doorstep: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [@Sendable () -> Void] = []

    var take: ImageGenRewriter.Home {
        { work in self.lock.withLock { self.waiting.append(work) } }
    }

    func holds(_ count: Int) async -> Bool {
        for _ in 0..<500 {
            if lock.withLock({ waiting.count }) >= count { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return false
    }

    func open() {
        for work in lock.withLock({ waiting }) { work() }
    }
}

private final class Heard: @unchecked Sendable {
    private let lock = NSLock()
    private var held: [ImageGenRewriteDraft?] = []

    var drafts: [ImageGenRewriteDraft?] { lock.withLock { held } }
    func note(_ draft: ImageGenRewriteDraft?) { lock.withLock { held.append(draft) } }
}
