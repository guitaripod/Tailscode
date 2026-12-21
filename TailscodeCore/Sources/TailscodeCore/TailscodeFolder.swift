import Foundation

/// Where this device's stores live: the Tailscode folder in Application Support, which every client
/// on a machine reads. A unit test process is given a folder of its own in the temporary directory
/// instead, because a store test wipes what it wrote and the Linux app installed on the same
/// machine keeps its queue and its held messages in the real one. The test folder has one fixed
/// name, so runs reuse it rather than leaving one behind each.
public enum TailscodeFolder {
    public static let support: URL = {
        if isUnderTest {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent("tailscode-core-tests", isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Tailscode", isDirectory: true)
    }()

    /// Whether this process is a unit test run rather than an app.
    static let isUnderTest: Bool = {
        let name = ProcessInfo.processInfo.processName
        return name.hasSuffix("PackageTests") || name.hasSuffix("-test-runner") || name == "xctest"
            || name == "swiftpm-testing-helper"
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }()
}
