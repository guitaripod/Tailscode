#if DEBUG
    import Foundation
    import TailscodeCore
    import TailscodeOnDevice

    /// The setup in a build Apple hosts nothing for: on a real device the pack is the one
    /// `scripts/device-image/push.sh` left in the app, paced as a download is, and in a simulator, which has no chip to
    /// paint on, something that only says it paints stands in for the painter.
    enum DeviceSetupRehearsal {
        /// Whether the extension the system downloads with is in this build.
        static var hasDownloader: Bool {
            FileManager.default.fileExists(
                atPath: Bundle.main.bundleURL.appendingPathComponent("Extensions/TailscodeModels.appex").path)
        }

        /// `TAILSCODE_DEVICE_REHEARSE=pushed|hosted` runs the whole setup in a simulator, with the pack laid in the
        /// app's container or from wherever the system is told Apple's hosting is. `TAILSCODE_IMAGE_DEVICE` only has
        /// the device stand where it says, for a photograph.
        @MainActor
        static func install() -> Bool {
            if let posed = StudioDemo.posedDevice {
                DeviceImageGen.setStanding(posed)
                return true
            }
            guard #available(iOS 27.0, *), let how = ProcessInfo.processInfo.environment["TAILSCODE_DEVICE_REHEARSE"]
            else { return false }
            let engine = Engine()
            ImageGenQueue.shared.setDeviceEngine(engine)
            DeviceSetupDesk.shared.install(
                engine, courier: how == "hosted" ? AssetPackCourier() : Courier(), chip: "h19p")
            return true
        }

        struct Courier: DeviceModelCourier {
            private static let steps = 40

            private var pack: URL {
                DeviceImageGen.folder.deletingLastPathComponent()
                    .appendingPathComponent("pack/\(DeviceModelPack.id)", isDirectory: true)
            }

            func bring(progress: @escaping @Sendable (Double, Int?) -> Void) async throws -> URL {
                for step in 0...Self.steps {
                    progress(Double(step) / Double(Self.steps), nil)
                    try await Task.sleep(for: .milliseconds(500))
                }
                guard FileManager.default.fileExists(atPath: pack.path) else { throw CocoaError(.fileNoSuchFile) }
                return pack
            }

            func letGo() async {}
        }

        private struct Engine: DeviceImageEngine {
            var isReady: Bool {
                FileManager.default.fileExists(atPath: DeviceImageGen.folder.appendingPathComponent("words.bin").path)
            }

            func expect() {}

            func prepare(progress: @escaping @Sendable (Double) -> Void) async throws {
                for step in 1...5 {
                    try await Task.sleep(for: .milliseconds(700))
                    progress(Double(step) / 5)
                }
            }

            func paint(
                _ job: ImageGenJob, progress: @escaping @Sendable (ImageGenProgress) -> Void
            ) async throws -> Data { throw DeviceImageError.failed }
        }
    }
#endif
