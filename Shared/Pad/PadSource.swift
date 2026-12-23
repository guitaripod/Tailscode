import CoreHaptics
import Foundation
import GameController
import MidgarCore
import TailscodeCore

/// Hands `PadHub` what the controllers the system knows say, on a queue of its own, so neither the time a
/// button is told nor the raid's next frame waits for the interface.
final class PadSource: @unchecked Sendable {
    static let shared = PadSource()

    /// One controller, for as long as it is connected. Only the queue touches it.
    private final class Pad {
        let controller: GCController
        let gamepad: GCExtendedGamepad
        let id: String
        let kind: PadKind
        let faces: [(input: GCControllerButtonInput, place: PadButton)]
        let paddles: [(input: GCControllerButtonInput, button: PadButton)]
        let share: GCControllerButtonInput?
        let haptics: PadHaptics?

        init(_ controller: GCController, _ gamepad: GCExtendedGamepad, id: String, on queue: DispatchQueue) {
            self.controller = controller
            self.gamepad = gamepad
            self.id = id
            let kind = PadSource.kind(of: controller, gamepad)
            self.kind = kind
            faces = [(gamepad.buttonA, PadButton.a), (gamepad.buttonB, .b), (gamepad.buttonX, .x), (gamepad.buttonY, .y)].map {
                ($0.0, PadSource.place(of: $0.0, on: kind) ?? $0.1)
            }
            paddles = PadSource.paddles(of: gamepad)
            share = PadSource.share(of: gamepad)
            haptics = PadHaptics(controller, on: queue)
        }

        var identity: PadIdentity {
            var buttons = PadIdentity.usual
            for paddle in paddles { buttons.set(paddle.button, true) }
            buttons.set(.share, share != nil)
            buttons.set(.options, gamepad.buttonOptions != nil)
            buttons.set(.l3, gamepad.leftThumbstickButton != nil)
            buttons.set(.r3, gamepad.rightThumbstickButton != nil)
            return PadIdentity(
                id: id, name: controller.vendorName ?? kind.title, kind: kind, buttons: buttons, battery: battery,
                canRumble: haptics != nil)
        }

        var battery: PadBattery? {
            guard let battery = controller.battery, battery.batteryState != .unknown else { return nil }
            return PadBattery(level: Double(battery.batteryLevel), isCharging: battery.batteryState != .discharging)
        }

        var reading: PadReading {
            var down: PadButtons = []
            for face in faces where face.input.isPressed { down.set(face.place, true) }
            for paddle in paddles where paddle.input.isPressed { down.set(paddle.button, true) }
            down.set(.up, gamepad.dpad.up.isPressed)
            down.set(.down, gamepad.dpad.down.isPressed)
            down.set(.left, gamepad.dpad.left.isPressed)
            down.set(.right, gamepad.dpad.right.isPressed)
            down.set(.l1, gamepad.leftShoulder.isPressed)
            down.set(.r1, gamepad.rightShoulder.isPressed)
            down.set(.l3, gamepad.leftThumbstickButton?.isPressed ?? false)
            down.set(.r3, gamepad.rightThumbstickButton?.isPressed ?? false)
            down.set(.menu, gamepad.buttonMenu.isPressed)
            down.set(.options, gamepad.buttonOptions?.isPressed ?? false)
            down.set(.share, share?.isPressed ?? false)
            return PadReading(
                down: down, l2: Double(gamepad.leftTrigger.value), r2: Double(gamepad.rightTrigger.value),
                left: PadStick(x: Double(gamepad.leftThumbstick.xAxis.value), y: Double(gamepad.leftThumbstick.yAxis.value)),
                right: PadStick(x: Double(gamepad.rightThumbstick.xAxis.value), y: Double(gamepad.rightThumbstick.yAxis.value)))
        }
    }

    private let queue = DispatchQueue(label: "com.guitaripod.tailscode.pad", qos: .userInteractive)
    private let hub = PadHub.shared
    private var pads: [ObjectIdentifier: Pad] = [:]
    private var clock: DispatchSourceTimer?
    private var batteries: DispatchSourceTimer?
    private var watchers: [any NSObjectProtocol] = []
    private var made = 0

    /// Begins to listen for controllers. Those already connected are told of at once.
    @MainActor
    func start(_ setting: PadSetting) {
        hub.adopt(setting)
        guard watchers.isEmpty else { return }
        let center = NotificationCenter.default
        watchers = [
            center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: nil) { [weak self] note in
                self?.take(note, PadSource.arrived)
            },
            center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: nil) { [weak self] note in
                self?.take(note, PadSource.left)
            },
        ]
        hub.plays { [weak self] pattern, strength in self?.play(pattern, strength) }
        for controller in GCController.controllers() { hand(controller, PadSource.arrived) }
    }

    /// The app has lost the front, or has it again. A game that asked to be heard without it goes on being so.
    func setAway(_ away: Bool) {
        GCController.shouldMonitorBackgroundEvents = hub.hearsAway
        hub.setAway(away)
    }

    /// Puts a reading in as if a pad had made it, for a script.
    func feed(_ reading: PadReading, from id: String) {
        queue.async { [self] in
            hub.feed(reading, from: id)
            keepTime()
        }
    }

    private func take(_ note: Notification, _ what: @escaping @Sendable (PadSource) -> (GCController) -> Void) {
        guard let controller = note.object as? GCController else { return }
        hand(controller, what)
    }

    private func hand(_ controller: GCController, _ what: @escaping @Sendable (PadSource) -> (GCController) -> Void) {
        nonisolated(unsafe) let controller = controller
        queue.async { [self] in what(self)(controller) }
    }

    private func arrived(_ controller: GCController) {
        let key = ObjectIdentifier(controller)
        guard pads[key] == nil, let gamepad = controller.extendedGamepad else { return }
        made += 1
        let pad = Pad(controller, gamepad, id: "gc\(made)", on: queue)
        pads[key] = pad
        controller.handlerQueue = queue
        for button in [gamepad.buttonMenu, gamepad.buttonOptions, pad.share].compactMap({ $0 }) {
            button.preferredSystemGestureState = .disabled
        }
        gamepad.valueChangedHandler = { [weak self, weak pad] _, _ in
            guard let self, let pad else { return }
            hub.feed(pad.reading, from: pad.id)
            keepTime()
        }
        hub.arrive(pad.identity)
        MidgarLog.info("controller arrived: \(pad.identity.name), \(pad.kind.rawValue), \(controller.productCategory)", category: .ui)
        watchBatteries()
    }

    private func left(_ controller: GCController) {
        guard let pad = pads.removeValue(forKey: ObjectIdentifier(controller)) else { return }
        pad.gamepad.valueChangedHandler = nil
        pad.haptics?.stop()
        hub.leave(pad.id)
        MidgarLog.info("controller left: \(pad.kind.rawValue)", category: .ui)
        watchBatteries()
    }

    private func play(_ pattern: PadRumble, _ strength: Double) {
        queue.async { [self] in
            guard let id = hub.pad?.id else { return }
            pads.values.first { $0.id == id }?.haptics?.play(pattern, strength: strength)
        }
    }

    /// Lets time pass for the hub while something is held or pushed, and stops once nothing is.
    private func keepTime() {
        guard hub.wantsTicks else {
            clock?.cancel()
            clock = nil
            return
        }
        guard clock == nil else { return }
        let clock = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        clock.schedule(deadline: .now() + .milliseconds(8), repeating: .milliseconds(8), leeway: .milliseconds(1))
        clock.setEventHandler { [weak self] in
            guard let self else { return }
            hub.tick()
            if !hub.wantsTicks { keepTime() }
        }
        self.clock = clock
        clock.resume()
    }

    /// A battery says nothing by itself, and what it says as a pad comes is often not known yet.
    private func watchBatteries() {
        guard !pads.isEmpty else {
            batteries?.cancel()
            batteries = nil
            return
        }
        guard batteries == nil else { return }
        let batteries = DispatchSource.makeTimerSource(queue: queue)
        batteries.schedule(deadline: .now() + 2, repeating: 60, leeway: .seconds(5))
        batteries.setEventHandler { [weak self] in
            guard let self else { return }
            for pad in pads.values {
                let battery = pad.battery
                hub.update(pad.id) { $0.battery = battery }
            }
        }
        self.batteries = batteries
        batteries.resume()
    }

    private static func kind(of controller: GCController, _ gamepad: GCExtendedGamepad) -> PadKind {
        if gamepad is GCDualSenseGamepad || gamepad is GCDualShockGamepad { return .playStation }
        if gamepad is GCXboxGamepad, !(controller.vendorName ?? "").lowercased().contains("kishi") { return .xbox }
        return PadKind.read(name: "\(controller.vendorName ?? "") \(controller.productCategory)")
    }

    /// Where a face button stands, by the letter the system says is printed on it: whether `buttonA` is the one
    /// at the bottom or the one that says A is not the same for every maker.
    private static func place(of input: GCControllerButtonInput, on kind: PadKind) -> PadButton? {
        guard let symbol = input.unmappedSfSymbolsName ?? input.sfSymbolsName, let letter = symbol.split(separator: ".").first,
            letter.count == 1, let button = PadButton(rawValue: String(letter)), let place = kind.place(of: button)
        else { return nil }
        switch place {
        case .south: return .a
        case .east: return .b
        case .west: return .x
        case .north: return .y
        }
    }

    private static func paddles(of gamepad: GCExtendedGamepad) -> [(GCControllerButtonInput, PadButton)] {
        let named: [(String, PadButton)] = [
            (GCInputXboxPaddleOne, .p1), (GCInputXboxPaddleThree, .p2), (GCInputXboxPaddleTwo, .p3), (GCInputXboxPaddleFour, .p4),
        ]
        return named.compactMap { name, button in gamepad.buttons[name].map { ($0, button) } }
    }

    private static func share(of gamepad: GCExtendedGamepad) -> GCControllerButtonInput? {
        if let sense = gamepad as? GCDualSenseGamepad { return sense.touchpadButton }
        if let shock = gamepad as? GCDualShockGamepad { return shock.touchpadButton }
        return gamepad.buttons[GCInputButtonShare]
    }
}
