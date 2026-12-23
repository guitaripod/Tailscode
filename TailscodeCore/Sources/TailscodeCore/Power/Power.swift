import Foundation

/// Power as a person has it set: what each area wears, worked out once for every change of the
/// setting, and everything a client draws, plays or taps for it. This is the one door to the whole
/// system. A client asks it what a tier looks like where it stands (`ring`, `fire`, a face's
/// `wear`), what a level picked sets off (`shift`) and what a message sent sets off (`moment`), and
/// draws the values it is handed. It never learns which style they came from, so a style replaced,
/// or one worn in one place and another elsewhere, changes no client.
public final class Power: Sendable {
    /// Power as it is set now.
    public static var current: Power { PowerStore.current }
    /// Power as the app ships it.
    public static let standard = Power(.standard)

    public let setting: PowerSetting
    private let wears: [PowerArea: PowerWear]
    private let rings: [PowerRing?]
    private let fires: [PowerFire?]
    private let backlights: [PowerBacklight?]
    private let moments: [PowerMoment?]

    /// Power as `setting` has it, its styles looked up among `styles`.
    public init(_ setting: PowerSetting, among styles: [PowerStyle] = PowerStyle.all) {
        self.setting = setting
        let wears = Dictionary(
            uniqueKeysWithValues: PowerArea.allCases.map { area in
                let dial = setting[area]
                return (
                    area,
                    PowerWear(
                        style: setting.style(of: area, among: styles), strength: setting.isOn && dial.isOn ? dial.strength : 0)
                )
            })
        self.wears = wears
        let tiers = PowerTier.allCases
        let box = wears[.box]!, arena = wears[.arena]!, keys = wears[.keys]!
        rings = tiers.map { box.isOn ? box.style.ring.ring($0)?.turned(to: box.strength) : nil }
        fires = tiers.map { arena.isOn ? arena.style.aura.fire($0)?.turned(to: arena.strength) : nil }
        backlights = tiers.map { keys.isOn ? keys.style.keys.backlight($0)?.turned(to: keys.strength) : nil }
        moments = tiers.map { Power.moment($0, wears) }
    }

    /// What `area` wears, for a face standing in it.
    public func wear(_ area: PowerArea) -> PowerWear { wears[area]! }

    public func isOn(_ area: PowerArea) -> Bool { wear(area).isOn }

    /// The light round a prompt box at `tier`, or nil for none.
    public func ring(_ tier: PowerTier) -> PowerRing? { rings[tier.rawValue] }

    /// An agent's fire in the Colosseum at `tier`, or nil for none.
    func fire(_ tier: PowerTier) -> PowerFire? { fires[tier.rawValue] }

    /// The light `tier` burns with on the keyboard it was chosen on, or nil for none.
    public func backlight(_ tier: PowerTier) -> PowerBacklight? { backlights[tier.rawValue] }

    /// What a message sent sets off when it raises the power from `old` to `new`, or nil when nothing
    /// should: a power let down or held, or one that shows nowhere.
    public func moment(from old: PowerTier, to new: PowerTier) -> PowerMoment? {
        new > old ? moments[new.rawValue] : nil
    }

    /// What a chat's first message sets off at `tier`: that tier's own transformation, or at rest a
    /// face that only comes out, takes the chat in and flies home, and with either a tap as it lands
    /// in the title. Nil when nothing shows anywhere.
    public func arrival(at tier: PowerTier) -> PowerMoment? {
        let send = wear(.send), touch = wear(.touch)
        var move = moments[tier.rawValue]
        if move == nil, send.isOn { move = PowerMoment(tier: tier, impact: 0.45, duration: 1.2) }
        guard move?.lifts == true else { return move }
        if touch.isOn, let landing = move?.duration {
            move?.touch += [HapticBeat(start: landing, intensity: 0.55, sharpness: 0.7)].turned(to: touch.strength)
        }
        return move
    }

    /// What picking a level sets off, moving the box from `old` to `new`: a climb, a fall, a nudge
    /// when `moved` says the level changed within one tier, or nil when nothing changed or nothing
    /// shows it.
    public func shift(from old: PowerTier, to new: PowerTier, moved: Bool) -> PowerShift? {
        let pick = wear(.pick), window = wear(.window), touch = wear(.touch), box = wear(.box).style
        guard [PowerArea.pick, .window, .touch, .sound].contains(where: isOn) else { return nil }
        let drawn = pick.style.pick.shift(
            PowerPick(
                from: old, to: new, moved: moved, ring: { box.ring.ring($0) },
                moment: .drawn(new, by: pick.style, window: window.style)))
        guard var shift = drawn else { return nil }
        let told = shift.strikes
        shift.touch = touch.isOn && told ? touch.style.touch.picked(shift).turned(to: touch.strength) : []
        shift.sound = isOn(.sound) && told && shift.way == .up ? sounded(new, landingAt: shift.swellAt) : nil
        if pick.isOn {
            shift.run = shift.run?.turned(to: pick.strength)
            shift.swell = shift.swell.turned(to: pick.strength)
            shift.quake = shift.quake?.turned(to: pick.strength)
        } else {
            shift.run = nil
            shift.swell.peak = 1
            shift.quake = nil
            shift.bursts = false
        }
        shift.edge = window.isOn ? shift.edge?.turned(to: window.strength) : nil
        shift.jolt = window.isOn ? shift.jolt?.turned(to: window.strength) : nil
        return shift.isNothing ? nil : shift
    }

    /// How the keyboard answers a level chosen on it, moving the box from `old` to `new`. It lands with
    /// the blow the pick was drawn to land with, whether or not anything else shows it, so its row turned
    /// up while the box is turned off is still thrown, gathers and lands as its style meant.
    public func press(from old: PowerTier, to new: PowerTier, moved: Bool) -> PowerPress {
        let pick = wear(.pick), window = wear(.window), box = wear(.box).style, isLit = isOn(.keys)
        let drawn = pick.style.pick.shift(
            PowerPick(
                from: old, to: new, moved: moved, ring: { box.ring.ring($0) },
                moment: .drawn(new, by: pick.style, window: window.style)))
        let isClimb = new > old
        return PowerPress(
            way: isClimb ? .up : new < old ? .down : .across, tier: new, lands: isLit && isClimb ? drawn?.swellAt ?? 0 : 0,
            quake: isLit && isClimb ? drawn?.quake?.turned(to: wear(.keys).strength) : nil,
            jolt: isClimb && window.isOn ? drawn?.jolt?.turned(to: window.strength) : nil, breaks: isLit && isClimb)
    }

    /// What `tier` is called where a level is chosen, or nil at rest and where names are not wanted.
    public func title(_ tier: PowerTier) -> String? { isOn(.names) ? wear(.names).style.title(tier) : nil }

    /// `tier`'s name as it is called out on the blow, in the light of the transformation it lands in,
    /// or nil when it is not.
    public func callout(_ tier: PowerTier, dark: Bool) -> PowerCallout? {
        guard let title = title(tier) else { return nil }
        let light = wear(.send).style.aura.light(tier)
        return PowerCallout(
            title: title, lettering: wear(.names).style.lettering,
            ink: dark ? light.glow.mixed(with: .white, 0.35) : light.edge.light, glow: light.glow)
    }

    /// `tier`'s sound at the volume that is set, whether or not sounds are on, for a person trying it.
    public func sounded(_ tier: PowerTier) -> PowerSoundCue {
        PowerSoundCue(key: Power.key(tier, wears), start: 0, gain: PowerSound.gain(volume: setting[.sound].strength))
    }

    /// The same joined as far in as it takes for its blow to be heard `time` seconds from now, a
    /// moment early to give a player time to open.
    private func sounded(_ tier: PowerTier, landingAt time: Double) -> PowerSoundCue {
        let cue = sounded(tier)
        return cue.from(max(0, (cue.key.move?.impact ?? 0) - time - 0.04))
    }

    /// A power going up as the hand feels it, as strong as that is set and whether or not it is on,
    /// for a person trying the cue that stands for it among the others.
    var powerUp: [HapticBeat] {
        let impact = PowerMoment.drawn(.one, by: wear(.send).style, window: wear(.window).style)?.impact ?? 0
        return wear(.touch).style.touch.landing(.one, at: impact).turned(to: setting[.touch].strength)
    }

    private static func key(_ tier: PowerTier, _ wears: [PowerArea: PowerWear]) -> PowerSoundCue.Key {
        PowerSoundCue.Key(
            tier: tier, voice: wears[.sound]!.style, pace: wears[.send]!.style, window: wears[.window]!.style)
    }

    /// The transformation into `tier` as every area has it.
    private static func moment(_ tier: PowerTier, _ wears: [PowerArea: PowerWear]) -> PowerMoment? {
        let send = wears[.send]!, window = wears[.window]!, touch = wears[.touch]!, sound = wears[.sound]!
        guard var move = PowerMoment.drawn(tier, by: send.style, window: window.style) else { return nil }
        move.touch = touch.isOn ? touch.style.touch.landing(tier, at: move.impact).turned(to: touch.strength) : []
        move.sound =
            sound.isOn ? PowerSoundCue(key: key(tier, wears), start: 0, gain: PowerSound.gain(volume: sound.strength)) : nil
        move.lifts = send.isOn
        move.quake = send.isOn ? move.quake?.turned(to: send.strength) : nil
        move.edge = window.isOn ? move.edge?.turned(to: window.strength) : nil
        move.jolt = window.isOn ? move.jolt?.turned(to: window.strength) : nil
        return move.isNothing ? nil : move
    }
}

/// A tier's name called out on the blow: the word in its style's lettering and its own light, deep
/// enough to read on a light canvas, and the glow it throws.
public struct PowerCallout: Sendable, Equatable {
    public let title: String
    public let lettering: PowerLettering
    public let ink: FaceRGB
    public let glow: FaceRGB
}

extension PowerTier {
    /// What the tier is called where a level is chosen, or nil at rest and where names are not wanted.
    public var title: String? { Power.current.title(self) }
}
