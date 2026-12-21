import Foundation

/// What some work costs on the processor clock of the thread doing it, the cheapest of several
/// runs: a full test run shares the machine with thousands of tests, which preempt a run or move
/// it to an efficiency core, and neither is what the work costs.
enum Bench {
    static func threadTime() -> Duration {
        var spec = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &spec)
        return .seconds(Int64(spec.tv_sec)) + .nanoseconds(Int64(spec.tv_nsec))
    }

    static func cost(_ work: () throws -> Void) rethrows -> Duration {
        let began = threadTime()
        try work()
        return threadTime() - began
    }

    static func cheapest(of runs: Int, _ work: () throws -> Void) rethrows -> Duration {
        var best = Duration.seconds(Int64.max / 2)
        for _ in 0..<runs { best = min(best, try cost(work)) }
        return best
    }
}

extension Duration {
    var milliseconds: Double {
        Double(components.seconds) * 1e3 + Double(components.attoseconds) / 1e15
    }
}
