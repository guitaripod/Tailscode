import Testing

@testable import TailscodeCore

@Suite("Running clocks")
struct RunningClockTests {
    @Test("A span past the hour reads in hours, never in hundreds of minutes")
    func clock() {
        #expect(Elapsed.running(42) == "42s")
        #expect(Elapsed.running(252) == "4m 12s")
        #expect(Elapsed.running(7_392) == "2h 03m")
        #expect(Elapsed.running(-5) == "0s")
    }

    @Test("A stopwatch face grows an hour column instead of a three-digit minute")
    func stopwatch() {
        #expect(Elapsed.stopwatch(81) == "1:21")
        #expect(Elapsed.stopwatch(3_599) == "59:59")
        #expect(Elapsed.stopwatch(7_392) == "2:03:12")
    }
}
