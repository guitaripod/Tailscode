import Foundation
import Testing
@testable import TailscodeCore

@Suite("Workflow answer")
struct WorkflowAnswerTests {
    @Test func wordsThatAreAlreadyWordsAreLeftAlone() {
        #expect(WorkflowAnswer.text("All twelve recipes passed.") == "All twelve recipes passed.")
    }

    @Test func anObjectsStringValuesReadAsTheProseTheyWereWrittenAs() {
        let result = #"{"plan":"First line\n\nSecond line","detail":"And the rest."}"#
        #expect(
            WorkflowAnswer.text(result)
                == "And the rest.\n\nFirst line\n\nSecond line")
    }

    @Test func aJSONStringIsItsText() {
        #expect(WorkflowAnswer.text(#""Said plainly.\nTwice.""#) == "Said plainly.\nTwice.")
    }

    @Test func aResultWithNoProseIsOutlinedAsTheDataItHolds() {
        let result = #"{"count":3,"names":["a","b"]}"#
        #expect(WorkflowAnswer.text(result) == "Count: 3\nNames\n  • a\n  • b")
    }

    @Test func anObjectsLabelsKeepTheirNamesAndItsListItsBullets() {
        let result = #"{"app":"tailscode","verdict":"fixed","reviewed":["one","two"]}"#
        #expect(
            WorkflowAnswer.text(result)
                == "tailscode\n  Verdict: fixed\n  Reviewed\n    • one\n    • two")
    }

    @Test func aFanOutIsOutlinedOnePartAfterAnother() {
        let result = #"""
            [
              {"app":"tailscode","result":{"verdict":"fixed","fixed":["escape"]}},
              {"app":"unrager","result":{"verdict":"pass"}}
            ]
            """#
        #expect(
            WorkflowAnswer.text(result)
                == """
                tailscode
                  Result
                    Verdict: fixed
                    Fixed
                      • escape

                unrager
                  Result
                    Verdict: pass
                """)
    }

    @Test func aSummaryTheScriptNamedLeadsTheCard() {
        let summary = "**Magic Keyboard** — 11-inch $299, 13-inch $349, with a 14-key function row."
        let result =
            #"{"product":{"product":"Magic Keyboard","markdown":"\#(summary)","variants":["11-inch","13-inch"]}}"#
        #expect(WorkflowAnswer.text(result) == summary)
        #expect(WorkflowAnswer.full(result)?.contains("Variants") == true)
        #expect(WorkflowAnswer.full(result)?.contains("• 11-inch") == true)
    }

    @Test func aJsonDocumentNeverShowsItsBraces() {
        let result = #"{"result":{"app":"App of the Dead","changedFiles":["a.swift","b.swift"]}}"#
        let text = WorkflowAnswer.text(result) ?? ""
        #expect(!text.contains("{"))
        #expect(!text.contains(#"""#))
        #expect(text.contains("Changed files"))
        #expect(text.contains("• a.swift"))
    }

    @Test func nothingToSayIsNil() {
        #expect(WorkflowAnswer.text(nil) == nil)
        #expect(WorkflowAnswer.text("   \n ") == nil)
        #expect(WorkflowAnswer.text("{}") == nil)
        #expect(WorkflowAnswer.text("[]") == nil)
    }

    @Test func aLongAnswerIsCutToWhatACardCarries() {
        let long = String(repeating: "a", count: 900)
        let text = WorkflowAnswer.text(long, limit: 600)
        #expect(text?.count == 601)
        #expect(text?.hasSuffix("…") == true)
    }

    @Test func theWholeAnswerKeepsWhatTheCardCuts() {
        let long = String(repeating: "a", count: 900)
        #expect(WorkflowAnswer.full(long)?.count == 900)
        #expect(WorkflowAnswer.text(long)?.count == 601)
    }

    @Test func theWholeAnswerIsTheProseAnObjectWasWrittenAs() {
        let result = #"{"plan":"First line\n\nSecond line","detail":"And the rest."}"#
        #expect(WorkflowAnswer.full(result) == "And the rest.\n\nFirst line\n\nSecond line")
    }

    @Test func theEnginesOwnLineIsNotPartOfTheAnswer() {
        let result =
            #"{"build":"Build complete!","notes":"Two files changed."}"#
            + "\nworkflow discovery-core: 1 agents, 0 failed, 1460.9s"
        #expect(WorkflowAnswer.text(result) == "Build complete!\n\nTwo files changed.")
    }

    @Test func aResultThatIsOnlyTheEnginesLineHasNothingToSay() {
        #expect(WorkflowAnswer.text("workflow discovery-core: 1 agents, 0 failed, 1460.9s") == nil)
    }
}
