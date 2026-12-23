import CGtkShim
import Foundation
import TailscodeCore

/// Hands `PadHub` what the controllers of this machine say, read through SDL3 on a thread of its own, so
/// neither the time a button is told nor the raid's next frame waits for the window.
///
/// SDL3 is found as the app runs and not when it is built: a machine without it has everything but this, and
/// Settings says what to install.
final class PadSource: @unchecked Sendable {
    static let shared = PadSource()

    enum Standing: Equatable, Sendable {
        case off
        case ready
        /// SDL3 is not installed.
        case missing
        /// It is there and would not start, in its own words.
        case refused(String)
    }

    private struct Known {
        var identity: PadIdentity
        var id: Int32
    }

    private let hub = PadHub.shared
    private let gate = NSCondition()
    private var standing = Standing.off
    private var isRunning = false
    private var isWoken = false
    private var known: [Known] = []
    private var mix = PadRumbleMix()
    private var hears: (@Sendable () -> Void)?

    /// How long the thread sleeps between looks: while a pad is being used, while one lies there, while the
    /// window is behind another, and while there is none.
    private static let quick = 0.004, calm = 0.012, behind = 0.25, alone = 0.4
    /// How long after the last press a pad still counts as being used.
    private static let settles: TimeInterval = 5
    private static let batteryTime: TimeInterval = 60

    var reading: Standing { gate.withLock { standing } }

    /// Has `hear` told, on the pad's own thread, whenever SDL3 turned out to be there or not.
    func onStanding(_ hear: (@Sendable () -> Void)?) { gate.withLock { hears = hear } }

    /// Begins to listen, or looks again on a machine that had no SDL3 when it last did.
    func start(_ setting: PadSetting) {
        hub.adopt(setting)
        guard setting.isOn else { return }
        let begins = gate.withLock { () -> Bool in
            guard !isRunning else { return false }
            isRunning = true
            return true
        }
        guard begins else { return wake() }
        Thread.detachNewThread { [self] in
            Thread.current.name = "tailscode-pad"
            listen()
            gate.withLock { isRunning = false }
        }
    }

    /// The window has lost the front, or has it again.
    func setAway(_ away: Bool) {
        hub.setAway(away)
        wake()
    }

    private func wake() {
        gate.withLock {
            isWoken = true
            gate.signal()
        }
    }

    private func stand(_ now: Standing) {
        let hear = gate.withLock { () -> (@Sendable () -> Void)? in
            standing = now
            return hears
        }
        hear?()
    }

    private func listen() {
        switch tailscode_pad_sdl_start() {
        case TAILSCODE_PAD_SDL_READY: stand(.ready)
        case TAILSCODE_PAD_SDL_MISSING:
            AppLog.write(.ui, "no controllers: SDL3 is not here, \(Self.fault)")
            return stand(.missing)
        default:
            AppLog.write(.ui, "no controllers: SDL3 would not start, \(Self.fault)")
            return stand(.refused(Self.fault))
        }
        hub.plays { [weak self] pattern, strength in
            guard let self else { return }
            gate.withLock { self.mix.play(pattern, strength: strength, at: PadClock.now) }
            wake()
        }
        var usedAt = 0.0, readAt = -Self.batteryTime
        var isFelt = false
        while true {
            let now = PadClock.now
            if tailscode_pad_sdl_poll() != 0 || now - readAt > Self.batteryTime {
                readAt = now
                meet()
            }
            for pad in known {
                var said = TailscodePadReading()
                guard tailscode_pad_sdl_read(pad.id, &said) != 0 else { continue }
                hub.feed(Self.reading(said, at: now), from: pad.identity.id)
            }
            if !hub.latest.isResting { usedAt = now }
            if hub.wantsTicks { hub.tick(at: now) }
            isFelt = feel(at: now, was: isFelt)
            rest(for: isFelt || now - usedAt < Self.settles ? Self.quick : known.isEmpty ? Self.alone : Self.calm)
        }
    }

    private func rest(for seconds: TimeInterval) {
        let seconds = hub.isHeard ? seconds : max(seconds, Self.behind)
        gate.lock()
        if !isWoken { _ = gate.wait(until: Date(timeIntervalSinceNow: seconds)) }
        isWoken = false
        gate.unlock()
    }

    /// Turns the motors of the pad in hand as hard as what is being played says, and lets them stop.
    private func feel(at now: TimeInterval, was isFelt: Bool) -> Bool {
        let (plays, force) = gate.withLock { () -> (Bool, (deep: Double, sharp: Double)) in
            let force = mix.force(at: now)
            return (mix.isPlaying, force)
        }
        guard plays || isFelt, let held = hub.pad?.id, let pad = known.first(where: { $0.identity.id == held }) else { return false }
        tailscode_pad_sdl_rumble(pad.id, force.deep, force.sharp, plays ? 60 : 0)
        return plays
    }

    /// Takes in which pads there are, and what is left in their batteries.
    private func meet() {
        var devices = [TailscodePadDevice](repeating: TailscodePadDevice(), count: 8)
        let count = Int(tailscode_pad_sdl_devices(&devices, Int32(devices.count)))
        let now = devices.prefix(count).map { Known(identity: Self.identity($0), id: $0.id) }
        for gone in known where !now.contains(where: { $0.identity.id == gone.identity.id }) { hub.leave(gone.identity.id) }
        for pad in now {
            if known.contains(where: { $0.identity.id == pad.identity.id }) {
                hub.update(pad.identity.id) { $0.battery = pad.identity.battery }
            } else {
                hub.arrive(pad.identity)
                AppLog.write(.ui, "controller arrived: \(pad.identity.name), \(pad.identity.kind.rawValue)")
            }
        }
        known = now
    }

    private static var fault: String { tailscode_pad_sdl_error().map { String(cString: $0) } ?? "" }

    private static let bits: [(UInt32, PadButton)] = {
        let known: [(TailscodePadBit, PadButton)] = [
            (TAILSCODE_PAD_SOUTH, .a), (TAILSCODE_PAD_EAST, .b), (TAILSCODE_PAD_WEST, .x), (TAILSCODE_PAD_NORTH, .y), (TAILSCODE_PAD_UP, .up),
            (TAILSCODE_PAD_DOWN, .down), (TAILSCODE_PAD_LEFT, .left), (TAILSCODE_PAD_RIGHT, .right), (TAILSCODE_PAD_L1, .l1),
            (TAILSCODE_PAD_R1, .r1), (TAILSCODE_PAD_L3, .l3), (TAILSCODE_PAD_R3, .r3), (TAILSCODE_PAD_START, .menu),
            (TAILSCODE_PAD_BACK, .options), (TAILSCODE_PAD_SHARE, .share), (TAILSCODE_PAD_P1, .p1), (TAILSCODE_PAD_P2, .p2),
            (TAILSCODE_PAD_P3, .p3), (TAILSCODE_PAD_P4, .p4),
        ]
        return known.map { (UInt32($0.rawValue), $1) }
    }()

    private static func buttons(_ said: UInt32) -> PadButtons { PadButtons(bits.filter { said & $0.0 != 0 }.map(\.1)) }

    private static func reading(_ said: TailscodePadReading, at time: TimeInterval) -> PadReading {
        PadReading(
            time: time, down: buttons(said.down), l2: said.l2, r2: said.r2, left: PadStick(x: said.left_x, y: said.left_y),
            right: PadStick(x: said.right_x, y: said.right_y))
    }

    private static func identity(_ device: TailscodePadDevice) -> PadIdentity {
        var room = device.name
        let name = withUnsafeBytes(of: &room) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let kind = kind(name, vendor: Int(device.vendor), product: Int(device.product))
        return PadIdentity(
            id: "sdl\(device.id)", name: name.isEmpty ? kind.title : name, kind: kind, buttons: buttons(device.has).union(PadButtons([.l2, .r2])),
            battery: device.battery < 0 ? nil : PadBattery(level: Double(device.battery) / 100, isCharging: device.charging != 0),
            canRumble: device.rumbles != 0)
    }

    /// Steam stands between a Deck's own controls and everything that runs under it, and calls what it hands on
    /// an Xbox pad or its own.
    private static func kind(_ name: String, vendor: Int, product: Int) -> PadKind {
        let isSteams = vendor == 0x28DE || name.localizedCaseInsensitiveContains("X-Box 360 pad") || name.localizedCaseInsensitiveContains("Steam Virtual")
        return isDeck && isSteams ? .steamDeck : PadKind.read(name: name, vendor: vendor, product: product)
    }

    /// Whether this machine is a Steam Deck.
    static let isDeck: Bool = {
        let made = (try? String(contentsOfFile: "/sys/devices/virtual/dmi/id/product_name", encoding: .utf8)) ?? ""
        return ["Jupiter", "Galileo"].contains(made.trimmingCharacters(in: .whitespacesAndNewlines))
    }()
}
