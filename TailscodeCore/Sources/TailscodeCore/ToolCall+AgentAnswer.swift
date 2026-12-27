import CodingAgentKit

extension ToolCall {
    /// How the harness opens the receipt it answers a call with when it sends the agent off to work
    /// in the background: a sentence for the model, with an id, a file and a request never to show
    /// any of it.
    private static let receiptOpening = "Async agent launched"

    /// What the agent this call sent came back with, or nil while there is no word from it.
    ///
    /// An agent sent into the background answers its call at once with a receipt, and what it found
    /// lands minutes later beside the call. So that is the answer once it is there, a receipt is
    /// none, and only an agent that was waited for answers in the call's own output.
    public var agentAnswer: String? { answer(summary) }

    /// What a row shows as having come back from this call, whose summary it already holds: the
    /// agent's answer where the call sent one, and the tool's own words everywhere else.
    public func shownOutput(_ summary: ToolCallSummary) -> String? {
        spawnsSubagent ? answer(summary) : summary.displayOutput
    }

    /// The call for a reader that shows any call's output: one that sent an agent into the background
    /// carries what the agent came back with in the place of the receipt, and nothing until then.
    var withoutReceipt: ToolCall {
        guard background != nil || output?.hasPrefix(Self.receiptOpening) == true else { return self }
        var call = self
        call.output = agentAnswer
        return call
    }

    private func answer(_ summary: @autoclosure () -> ToolCallSummary) -> String? {
        if let background { return background.answer.map(AgentMarkup.strip) }
        guard let said = summary().displayOutput ?? sanitizedOutput, !said.hasPrefix(Self.receiptOpening)
        else { return nil }
        return said
    }
}
