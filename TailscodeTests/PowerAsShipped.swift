import TailscodeCore
import Testing

/// Runs a check with the power levels as the app ships them, and puts back what the device had. A
/// simulator that was filmed on keeps the levels switched off, and a check of them would fail there.
struct PowerAsShipped: TestTrait, SuiteTrait, TestScoping {
    let isRecursive = true

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        guard testCase != nil else { return try await function() }
        let asSet = PowerStore.current.setting
        PowerStore.update { $0 = .standard }
        defer { PowerStore.update { $0 = asSet } }
        try await function()
    }
}

extension Trait where Self == PowerAsShipped {
    static var powerAsShipped: Self { Self() }
}
