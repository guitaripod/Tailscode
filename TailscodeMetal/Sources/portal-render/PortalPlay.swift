#if os(macOS)
    import AppKit
    import Foundation
    import TailscodeCore
    import TailscodeMetal

    /// A whole render played through a portal with nobody there: it waits, words are written, they are sent off,
    /// the picture is painted in ten steps and comes through, and then one fails.
    struct PortalPlay {
        let width: Double
        let height: Double
        let scale: Double
        let seed: UInt64
        let isDark: Bool
        let accent: String?
        let ground: String?
        let picture: CGImage?

        static func load(_ path: String) -> CGImage? {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }

        /// What the client says at `time`, and the picture's own rectangle for it.
        private func reading(at time: Double) -> PortalReading {
            let aspect = picture.map { Double($0.width) / Double($0.height) } ?? 2.0 / 3
            let room = ColosseumRect(x: 0, y: height * 0.12, width: width, height: height * 0.52)
            func fit(_ margin: Double) -> ColosseumRect {
                let most = (width - margin * 2, height * 0.66 - margin)
                let wide = min(most.0, most.1 * aspect)
                return ColosseumRect(x: (width - wide) / 2, y: max(margin, height * 0.38 - wide / aspect / 2), width: wide, height: wide / aspect)
            }
            var reading = PortalReading(
                seed: seed, frame: fit(26), corner: 30, room: room, well: ColosseumPoint(x: width / 2, y: height * 0.84),
                width: width, height: height)
            switch time {
            case ..<4: reading.phase = .calling
            case ..<5: reading.phase = .framed
            case ..<7.5:
                reading.phase = .summoning
                reading.progress = (time - 5) / 2.5
                reading.others = 3
            case ..<12.5:
                reading.phase = .painting
                reading.step = Int((time - 7.5) / 0.5)
                reading.progress = Double(reading.step) / 10
            case ..<13: reading.phase = .ripening
            case ..<20:
                reading.phase = .holding
                reading.frame = fit(0)
                reading.corner = 0
            default: reading.phase = .spent
            }
            return reading
        }

        private func inks(_ temper: PortalTemper) -> PortalInks {
            PortalInks(
                accent: PresenceRGB(hex: accent ?? (isDark ? "#3478f6" : "#3478f6"))!,
                ground: PresenceRGB(hex: ground ?? (isDark ? "#000000" : "#f2f2f7"))!, isDark: isDark,
                ember: PresenceRGB(hex: "#ff453a")!, temper: temper)
        }

        /// The machine's sketch after `step` steps of ten: as few pixels as it has made out by then.
        private func sketch(_ step: Int) -> PortalPicture? {
            picture.flatMap { PortalPicture($0, side: 10 + step * step * 3) }
        }

        func shots(at moments: [Double]) -> [CGImage] {
            guard let room = PortalDarkroom(width: Int(width * scale), height: Int(height * scale)) else { return [] }
            var director = PortalDirector(seed: seed &* 97 &+ 1), step = -1, hasLanded = false, shots: [CGImage] = []
            var time = 0.0, wanted = moments[...]
            room.renderer.finish(picture.flatMap { PortalPicture($0, side: 2048, shrinks: true) })
            if let picture { room.renderer.behind(PortalPicture(picture, side: 12)) }
            while let next = wanted.first {
                let now = reading(at: time)
                if now.phase == .holding, !hasLanded {
                    hasLanded = true
                    director.land(at: time)
                }
                director.read(now, at: time)
                if now.phase == .painting, now.step != step {
                    step = now.step
                    if step > 0 { room.renderer.sketch(sketch(step)) }
                }
                room.renderer.paint(inks(director.temper))
                let due = time + 0.0001 >= next
                room.expose(director.frame(at: time), read: due)
                if due {
                    wanted = wanted.dropFirst()
                    if let shot = room.image() { shots.append(shot) }
                }
                time += 1.0 / 120
            }
            return shots
        }

        /// What a frame takes the GPU in each state, with nothing to wait for.
        func bench() {
            guard let room = PortalDarkroom(width: Int(width * scale), height: Int(height * scale)) else { return }
            var director = PortalDirector(seed: 5), time = 0.0
            for (name, until) in [("calling", 4.0), ("framed", 5.0), ("summoning", 7.5), ("painting", 12.5), ("landing", 14.3)] {
                let began = Date(), before = room.worked
                var frames = 0
                while time < until {
                    let now = reading(at: time)
                    if now.phase == .holding, !director.isLanding(at: time), frames == 0 { director.land(at: time) }
                    director.read(now, at: time)
                    room.renderer.paint(inks(director.temper))
                    room.expose(director.frame(at: time), read: time + 1.0 / 120 >= until)
                    frames += 1
                    time += 1.0 / 120
                }
                print(String(
                    format: "%@ %d frames  gpu %.2f ms  wall %.2f ms", name, frames, (room.worked - before) / Double(frames) * 1000,
                    Date().timeIntervalSince(began) / Double(frames) * 1000))
            }
        }

        static func row(_ shots: [CGImage]) -> CGImage {
            let gap = 8, width = shots.reduce(0) { $0 + $1.width + gap } - gap, height = shots.map(\.height).max() ?? 1
            let context = CGContext(
                data: nil, width: max(width, 1), height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
            context.setFillColor(CGColor(red: 0.5, green: 0, blue: 0.5, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            var x = 0
            for shot in shots {
                context.draw(shot, in: CGRect(x: x, y: height - shot.height, width: shot.width, height: shot.height))
                x += shot.width + gap
            }
            return context.makeImage()!
        }

        static func write(_ image: CGImage, to path: String) {
            let bitmap = NSBitmapImageRep(cgImage: image)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
#endif
