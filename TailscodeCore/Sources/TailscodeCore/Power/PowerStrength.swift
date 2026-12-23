import Foundation

/// What turning an area up or down does to everything a design hands back, whoever designed it. At 1
/// a thing is left exactly as it was drawn. Under it light fades, lines thin and movements shrink
/// toward none; over it they grow, but never past what a client has room for or a hand can take.
enum PowerStrength {
    /// An opacity, dimmed or lifted toward whole.
    static func light(_ alpha: Double, _ strength: Double) -> Double {
        strength <= 1 ? alpha * pow(strength, 0.7) : 1 - pow(1 - min(1, alpha), 1 + 0.6 * (strength - 1))
    }

    /// How heavy a line is drawn, as a share of its own weight.
    static func weight(_ strength: Double) -> Double {
        strength <= 1 ? 0.55 + 0.45 * strength : 1 + 0.5 * (strength - 1)
    }

    /// How far a light reaches, as a share of its own reach.
    static func reach(_ strength: Double) -> Double {
        strength <= 1 ? 0.55 + 0.45 * strength : 1 + 0.6 * (strength - 1)
    }

    /// How far something moves, as a share of its own way.
    static func way(_ strength: Double) -> Double {
        strength <= 1 ? strength : 1 + 0.6 * (strength - 1)
    }

    /// `marks` as many as `strength` asks for: some of them left out, or each struck again half way
    /// round and half a beat later, within a `period` that repeats when there is one.
    static func marks(_ marks: [RingMark], _ strength: Double, period: Double? = nil) -> [RingMark] {
        guard strength != 1, !marks.isEmpty else { return marks }
        let wanted = max(1, Int((Double(marks.count) * strength).rounded()))
        if wanted <= marks.count {
            let step = Double(marks.count) / Double(wanted)
            return (0..<wanted).map { marks[Int(Double($0) * step)] }
        }
        let beat = period.map { $0 / Double(marks.count) / 2 } ?? 0.03
        return marks + marks.prefix(wanted - marks.count).map { $0.again(after: beat, within: period) }
    }
}

extension RingMark {
    /// The same mark struck half way round, `beat` seconds later.
    fileprivate func again(after beat: Double, within period: Double?) -> RingMark {
        var born = self.born + beat
        if let period, born + life > period - 0.01 { born = max(0.01, born + life - period) }
        return RingMark(born: born, at: (at + 0.47).truncatingRemainder(dividingBy: 1), figure: figure, flicker: flicker)
    }
}

extension PowerRing {
    func turned(to strength: Double) -> PowerRing {
        guard strength != 1 else { return self }
        var ring = self
        ring.strength = PowerStrength.light(self.strength, strength)
        ring.weight = weight * PowerStrength.weight(strength)
        ring.crackling = PowerStrength.marks(crackling, strength, period: period)
        ring.burst = PowerStrength.marks(burst, strength)
        return ring
    }
}

extension PowerMoment.EdgeRun {
    func turned(to strength: Double) -> PowerMoment.EdgeRun {
        guard strength != 1 else { return self }
        var run = self
        run.light = min(1, light * pow(strength, 0.7))
        run.line = line * PowerStrength.weight(strength)
        run.glowLine = glowLine * PowerStrength.weight(strength)
        run.marks = PowerStrength.marks(marks, min(1, strength))
        return run
    }
}

extension PowerMoment.Jolt {
    func turned(to strength: Double) -> PowerMoment.Jolt {
        guard strength != 1 else { return self }
        var jolt = self
        jolt.amplitude = amplitude * PowerStrength.way(strength)
        return jolt
    }
}

extension PowerMoment.Quake {
    func turned(to strength: Double) -> PowerMoment.Quake {
        guard strength != 1 else { return self }
        var quake = self
        quake.amplitude = amplitude * PowerStrength.way(strength)
        return quake
    }
}

extension PowerShift.Swell {
    func turned(to strength: Double) -> PowerShift.Swell {
        guard strength != 1 else { return self }
        var swell = self
        swell.peak = 1 + (peak - 1) * PowerStrength.way(strength)
        return swell
    }
}

extension PowerBacklight {
    func turned(to strength: Double) -> PowerBacklight {
        guard strength != 1 else { return self }
        var light = self
        light.strength = PowerStrength.light(self.strength, strength)
        light.reach = reach * PowerStrength.reach(strength)
        light.wave.light = PowerStrength.light(wave.light, strength)
        let struck = wave.sparks, wanted = Int((Double(struck.count) * min(1, strength)).rounded(.up))
        light.wave.sparks = (0..<wanted).map { struck[$0 * struck.count / wanted] }
        return light
    }
}

extension PowerFire {
    func turned(to strength: Double) -> PowerFire {
        guard strength != 1 else { return self }
        var fire = self
        fire.alpha = PowerStrength.light(alpha, strength)
        fire.reach = reach * PowerStrength.reach(strength)
        fire.bolts = bolts * strength
        return fire
    }
}

extension FaceAura {
    func turned(to strength: Double) -> FaceAura {
        guard strength != 1 else { return self }
        var aura = self
        for index in aura.glows.indices { aura.glows[index].alpha = PowerStrength.light(glows[index].alpha, strength) }
        for index in aura.behind.indices { aura.behind[index].alpha = PowerStrength.light(behind[index].alpha, strength) }
        for index in aura.front.indices { aura.front[index].alpha = PowerStrength.light(front[index].alpha, strength) }
        return aura
    }
}

extension FaceAffine {
    /// The same movement gone `strength` of the way, past its end over 1.
    func turned(to strength: Double) -> FaceAffine {
        guard strength != 1 else { return self }
        let k = PowerStrength.way(strength)
        return FaceAffine(a: 1 + (a - 1) * k, b: b * k, c: c * k, d: 1 + (d - 1) * k, tx: tx * k, ty: ty * k)
    }
}

extension Array where Element == HapticBeat {
    /// The same beats felt less, by the rule the person's own strength for every cue goes by, or
    /// pressed toward the most a hand can be given.
    func turned(to strength: Double) -> [HapticBeat] {
        guard strength != 1 else { return self }
        guard strength > 1 else { return HapticRecipe.scaled(self, strength: strength) }
        return map { beat in
            HapticBeat(
                start: beat.start, duration: beat.duration, intensity: PowerStrength.light(beat.intensity, strength),
                sharpness: beat.sharpness, floor: beat.floor)
        }
    }
}
