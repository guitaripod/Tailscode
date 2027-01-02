#if os(iOS) && canImport(BackgroundAssets)
    import BackgroundAssets
    import Foundation
    import Synchronization
    import System
    import TailscodeCore

    /// Brings the model from Apple, who hosts it beside the app and carries every byte of it. The system downloads it
    /// whether the app is open or not, takes up a download it was interrupted in, and checks what came.
    @available(iOS 27.0, *)
    public struct AssetPackCourier: DeviceModelCourier {
        public init() {}

        public func bring(progress: @escaping @Sendable (Double, Int?) -> Void) async throws -> URL {
            let manager = AssetPackManager.shared
            let download = Mutex<Progress?>(nil)
            return try await withTaskCancellationHandler {
                let pack = try await manager.assetPack(withID: DeviceModelPack.id)
                progress(0, pack.downloadSize)
                let follow = Task {
                    for await status in manager.statusUpdates(forAssetPackWithID: pack.id) {
                        guard case .downloading(_, let how) = status else { continue }
                        download.withLock { $0 = how }
                        if Task.isCancelled { how.cancel() }
                        progress(how.fractionCompleted, pack.downloadSize)
                    }
                }
                defer { follow.cancel() }
                do {
                    try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: false)
                } catch {
                    try Task.checkCancellation()
                    throw error
                }
                return try manager.url(for: FilePath(DeviceModelPack.id))
            } onCancel: {
                download.withLock { $0 }?.cancel()
            }
        }

        public func letGo() async {
            try? await AssetPackManager.shared.remove(assetPackWithID: DeviceModelPack.id)
        }
    }
#endif
