/// Whether a node of a running turn fired between two readings of its steps.
public enum NeuralFiring {
    /// Whether a step of `steps` runs or passed that did not in `before`. A turn grows at its end,
    /// so the steps both hold are compared where they stand, and only from the first that moved
    /// are the others looked for by who they are; the same reading handed over twice is told at
    /// once.
    public static func hasFired(_ steps: [NeuralStep], since before: [NeuralStep]) -> Bool {
        if isSameStorage(steps, before) { return false }
        var index = 0
        while index < min(steps.count, before.count), steps[index].id == before[index].id {
            if fires(steps[index], was: before[index].status) { return true }
            index += 1
        }
        guard index < steps.count else { return false }
        var statuses: [String: NeuralStatus] = [:]
        for step in before[index...] { statuses[step.id] = step.status }
        return steps[index...].contains { fires($0, was: statuses[$0.id]) }
    }

    private static func fires(_ step: NeuralStep, was before: NeuralStatus?) -> Bool {
        step.status != before && (step.status == .ok || step.status == .running)
    }
}
