import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct PlainReadingTests {
    @Test(arguments: [
        ("**Bold**, *italic*, __bold__, _italic_, ~~gone~~ and ***both***.", "Bold, italic, bold, italic, gone and both."),
        ("snake_case_name, 2 * 3 * 4 and 2 ** 3 ** 4", "snake_case_name, 2 * 3 * 4 and 2 ** 3 ** 4"),
        ("`a_b` **`x*y*z`** and ``a ` b``", "a_b x*y*z and a ` b"),
        (#"a \*star\* and C:\Users"#, #"a *star* and C:\Users"#),
        ("[the **docs**](https://example.com/a_b_c)", "the docs (https://example.com/a_b_c)"),
        ("[https://example.com](https://example.com)", "https://example.com"),
        ("[wiki](https://en.example.org/Swift_(bird))", "wiki (https://en.example.org/Swift_(bird))"),
        ("<https://example.com/_x_> or https://example.com/_y_/z", "https://example.com/_x_ or https://example.com/_y_/z"),
        ("Array<Int>, items[0](x y) and a < b", "Array<Int>, items[0](x y) and a < b"),
        ("**你好**世界 *🎉 yes*", "你好世界 🎉 yes"),
    ])
    func marksInsideALineAreTakenOff(_ written: String, _ plain: String) {
        #expect(PlainReading.words(written) == plain)
    }

    @Test func blocksKeepTheirShape() {
        let written = """
            ## What **changed**

            > A quote
            > of two lines

            * one
              - nested `x`
            1. first
            - [ ] open
            - [x] done

            ---

            #hashtag

            ```swift
            let a = **b** // _c_

              # d
            ```

            | Name | Size |
            |---|---:|
            | `a_b` | **3** |
            | c |
            """
        #expect(
            PlainReading.words(written) == """
                What changed

                A quote
                of two lines

                - one
                  - nested x
                1. first
                ☐ open
                ☑ done

                #hashtag

                let a = **b** // _c_

                  # d

                Name\tSize
                a_b\t3
                c\t
                """)
    }

    @Test func aMessageLeavesItsThoughtsOut() {
        let message = ChatMessage(
            id: "a", role: .assistant, agentType: .claudeCode,
            parts: [
                MessagePart(id: "t", kind: .text("First **part**.")),
                MessagePart(id: "r", kind: .reasoning("a thought")),
            ], createdAt: Date())
        #expect(PlainReading.words(of: message) == "First part.")
        #expect(MessageHover.verbs(for: message, isPrompt: false, canRevert: false).plain)
        #expect(!MessageHover.verbs(for: message, isPrompt: true, canRevert: false).plain)
    }

    @Test func aLongAnswerIsReadAtOnce() {
        let long = String(repeating: "A **bold** word, `code_x`, *a [link](https://example.com/x)* and _more_ **open\n", count: 5_000)
        let start = ContinuousClock.now
        let plain = PlainReading.words(long)
        #expect(plain.hasPrefix("A bold word, code_x, a link (https://example.com/x) and more **open"))
        #expect(ContinuousClock.now - start < .seconds(5))
    }
}
