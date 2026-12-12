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

    @Test func aResultWithNoProseIsStillDrawnAsLinesRatherThanEscapes() {
        let result = #"{"count":3,"names":["a","b"]}"#
        let text = WorkflowAnswer.text(result)
        #expect(text?.contains(#""count""#) == true)
        #expect(text?.contains("\n") == true)
        #expect(text?.contains(#"\n"#) == false)
    }

    @Test func nothingToSayIsNil() {
        #expect(WorkflowAnswer.text(nil) == nil)
        #expect(WorkflowAnswer.text("   \n ") == nil)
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
