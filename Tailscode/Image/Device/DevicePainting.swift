import MidgarCore
import TailscodeCore
import TailscodeOnDevice
import UIKit

/// Says whether this device can paint by itself, and hands the Studio's queue the painter inside it where it can: told
/// when the app goes behind others and when the phone wants its memory back.
@MainActor
enum DevicePainting {
    static func install() {
        DeviceImageGen.setSymbol(DeviceWord.heroSymbol)
        #if DEBUG
            if DeviceSetupRehearsal.install() { return }
        #endif
        if let lack {
            MidgarLog.info("device painter: not on this device, \(lack)", category: .deviceImage)
            return DeviceImageGen.setStanding(.unable(lack))
        }
        #if canImport(CoreAI)
            guard #available(iOS 27.0, *) else { return }
            let painter = DevicePicturePainter(
                folder: DeviceImageGen.folder, isAway: UIApplication.shared.applicationState == .background
            ) { MidgarLog.info($0, category: .deviceImage) }
            ImageGenQueue.shared.setDeviceEngine(painter)
            DeviceSetupDesk.shared.install(painter, courier: courier, chip: DevicePicturePainter.chip)
            let hears: [(Notification.Name, @Sendable () -> Void)] = [
                (UIApplication.didEnterBackgroundNotification, painter.putDown),
                (UIApplication.didEnterBackgroundNotification, ImageGenQueue.shared.putDeviceDown),
                (UIApplication.willEnterForegroundNotification, painter.pickUp),
                (UIApplication.didBecomeActiveNotification, painter.pickUp),
                (UIApplication.didReceiveMemoryWarningNotification, painter.relieve),
            ]
            for (name, act) in hears {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in act() }
            }
            ImageGenQueue.shared.watch { event in
                if case .progressed = event { return }
                DispatchQueue.main.async { MainThread.call { stayLit() } }
            }
            #if DEBUG
                let room = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityKey])
                MidgarLog.info(
                    "device painter: \(painter.isReady ? "ready" : "no model here"), \(room?.volumeAvailableCapacity ?? 0) bytes free, \(painter.room) to map",
                    category: .deviceImage)
                paintWhatWasAsked()
            #endif
        #endif
    }

    /// What keeps this device from it. One whose system is too old to say what chip it has is asked for its graphics
    /// instead, whose generation is the one the model is compiled for.
    private static var lack: DeviceLack? {
        #if canImport(CoreAI)
            if #available(iOS 27.0, *) {
                return .first(isChipKnown: DeviceImageGen.chips.contains(DevicePicturePainter.chip), system: nil)
            }
        #endif
        let isNewEnough = MTLCreateSystemDefaultDevice()?.supportsFamily(.apple10) == true
        return .first(isChipKnown: isNewEnough, system: "\(UIDevice.current.systemName) 27")
    }

    #if canImport(CoreAI)
        /// Who brings the model: Apple, by the app's own extension. A build put on a device by hand has none, and takes
        /// the pack that was pushed there beside it.
        @available(iOS 27.0, *)
        private static var courier: any DeviceModelCourier {
            #if DEBUG
                if !DeviceSetupRehearsal.hasDownloader { return DeviceSetupRehearsal.Courier() }
            #endif
            return AssetPackCourier()
        }
    #endif

    private static let screen = UUID()

    /// The screen stays on while the device paints: a phone that locks puts the app behind, and the
    /// picture would be begun again the next time it is opened.
    private static func stayLit() {
        ColosseumAwake.want(
            screen, ImageGenQueue.shared.out.contains { $0.endpoint.isDevice && $0.phase == .painting })
    }

    #if DEBUG && canImport(CoreAI)
        /// `TAILSCODE_DEVICE_IMAGE_PROMPT` has the device paint those words once the app stands, several
        /// prompts parted by `|`, and `TAILSCODE_DEVICE_IMAGE_COUNT` how many pictures of each. The last of
        /// them starts from the picture at `TAILSCODE_DEVICE_IMAGE_FROM` in the app's container.
        /// `TAILSCODE_DEVICE_IMAGE_EXPECT=1` opens the model four seconds ahead, as writing does, and
        /// `TAILSCODE_DEVICE_IMAGE_FORGET=1` makes it the first picture ever. What each took is in the log
        /// under `deviceImage`.
        private static func paintWhatWasAsked() {
            let environment = ProcessInfo.processInfo.environment
            guard let prompts = environment["TAILSCODE_DEVICE_IMAGE_PROMPT"]?.split(separator: "|") else { return }
            let count = environment["TAILSCODE_DEVICE_IMAGE_COUNT"].flatMap(UInt64.init) ?? 1
            if #available(iOS 27.0, *), environment["TAILSCODE_DEVICE_IMAGE_FORGET"] != nil {
                try? DevicePicturePainter.forgetPreparations()
            }
            let from = environment["TAILSCODE_DEVICE_IMAGE_FROM"].map {
                ImageGenReference(path: URL.homeDirectory.appending(path: $0).path)
            }
            Task {
                try? await Task.sleep(for: .seconds(2))
                if environment["TAILSCODE_DEVICE_IMAGE_EXPECT"] != nil {
                    ImageGenQueue.shared.expect(on: DeviceImageGen.endpoint)
                }
                try? await Task.sleep(for: .seconds(4))
                for (index, prompt) in prompts.enumerated() {
                    var ask = ImageGenAsk(prompt: String(prompt))
                    if index == prompts.count - 1, let from { ask.references = [from] }
                    ImageGenQueue.shared.ask(ask, seeds: Array(1...max(1, count)), on: DeviceImageGen.endpoint)
                }
            }
        }
    #endif
}
