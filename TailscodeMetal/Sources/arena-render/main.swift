import CoreGraphics
import Foundation
import ImageIO
@preconcurrency import Metal
import TailscodeCore
import TailscodeMetal
import UniformTypeIdentifiers

/// Plays the arena's demo fight offscreen: PNGs at the asked moments, every frame of a stretch for
/// a film, and a bench of what each frame costs the CPU and the GPU.
///
///     arena-render <dir> [--size 1366x1024] [--scale 2] [--seconds 24] [--fps 120] [--shots 3,8.5]
///                        [--film 4:10] [--film-fps 60] [--theme rose-pine] [--still]
struct Options {
    var dir = URL(fileURLWithPath: ".")
    var width = 1366.0
    var height = 1024.0
    var scale = 2.0
    var seconds = 24.0
    var fps = 120.0
    var shots: [Double] = []
    var film: ClosedRange<Double>?
    var filmFPS = 60.0
    var theme = AppTheme.fallback
    var still = false

    init(_ arguments: [String]) {
        var rest = arguments.dropFirst()
        if let first = rest.first, !first.hasPrefix("--") {
            dir = URL(fileURLWithPath: first)
            rest = rest.dropFirst()
        }
        while let flag = rest.popFirst() {
            switch flag {
            case "--size":
                let parts = (rest.popFirst() ?? "").split(separator: "x").compactMap { Double($0) }
                if parts.count == 2 { (width, height) = (parts[0], parts[1]) }
            case "--scale": scale = Double(rest.popFirst() ?? "") ?? scale
            case "--seconds": seconds = Double(rest.popFirst() ?? "") ?? seconds
            case "--fps": fps = Double(rest.popFirst() ?? "") ?? fps
            case "--shots": shots = (rest.popFirst() ?? "").split(separator: ",").compactMap { Double($0) }
            case "--film":
                let parts = (rest.popFirst() ?? "").split(separator: ":").compactMap { Double($0) }
                if parts.count == 2 { film = parts[0]...parts[1] }
            case "--film-fps": filmFPS = Double(rest.popFirst() ?? "") ?? filmFPS
            case "--theme": theme = AppTheme.named(rest.popFirst())
            case "--still": still = true
            default: FileHandle.standardError.write(Data("unknown flag \(flag)\n".utf8))
            }
        }
    }
}

func save(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

func percentile(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * p))]
}

let options = Options(CommandLine.arguments)
try? FileManager.default.createDirectory(at: options.dir, withIntermediateDirectories: true)
guard let device = MTLCreateSystemDefaultDevice(), let renderer = ArenaRenderer(device: device),
    let queue = device.makeCommandQueue()
else {
    print("no Metal device")
    exit(1)
}
let wall = WallPalette.current(theme: options.theme)
let palette = options.theme.dark
let stage = ArenaStage(width: options.width, height: options.height)
let epoch = Date(timeIntervalSince1970: 1_800_000_000)
let pixelWidth = Int(options.width * options.scale), pixelHeight = Int(options.height * options.scale)
let descriptor = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .bgra8Unorm, width: pixelWidth, height: pixelHeight, mipmapped: false)
descriptor.usage = [.renderTarget]
descriptor.storageMode = .private
guard let target = device.makeTexture(descriptor: descriptor) else { exit(1) }

var rumble = ArenaRumble()
rumble.still = options.still
var scene = ArenaScene()
var beat = 0
var shots = options.shots.sorted()
var filmNext = options.film?.lowerBound ?? .infinity
var filmIndex = 0
var cpu: [Double] = []
let total = Int(options.seconds * options.fps)
let gpuBefore = renderer.gpuTally
var points = 0, draws = 0
for n in 0...total {
    let t = Double(n) / options.fps
    let began = CFAbsoluteTimeGetCurrent()
    while Double(beat) * AgentDemo.arenaBeat <= t {
        rumble.read(AgentDemo.arenaWall(now: epoch.addingTimeInterval(t), beat: beat), at: t, stage: stage)
        beat += 1
    }
    let frame = rumble.frame(at: t, stage: stage, palette: wall, now: epoch.addingTimeInterval(t))
    scene.build(frame, palette: palette, wall: wall, scale: options.scale)
    points = max(points, scene.points.count / 2)
    draws = max(draws, scene.items.count)
    var wants = false
    if let shot = shots.first, t >= shot {
        shots.removeFirst()
        wants = true
        if let image = renderer.image(of: scene, time: t, queue: queue) {
            save(image, to: options.dir.appendingPathComponent(String(format: "arena-%06.2f.png", t)))
        }
    }
    if let film = options.film, t >= filmNext, t <= film.upperBound {
        filmNext += 1 / options.filmFPS
        if let image = renderer.image(of: scene, time: t, queue: queue) {
            save(image, to: options.dir.appendingPathComponent(String(format: "film-%05d.png", filmIndex)))
            filmIndex += 1
        }
        wants = true
    }
    if !wants, let buffer = queue.makeCommandBuffer() {
        renderer.encode(scene, into: target, commandBuffer: buffer, time: t)
        buffer.commit()
        cpu.append((CFAbsoluteTimeGetCurrent() - began) * 1000)
    }
}
if let buffer = queue.makeCommandBuffer() {
    buffer.commit()
    buffer.waitUntilCompleted()
}
let gpu = renderer.gpuTally
let frames = max(1, gpu.frames - gpuBefore.frames)
let gpuMean = (gpu.total - gpuBefore.total) / Double(frames) * 1000
print(String(
    format: "ARENA_RENDER %dx%d px frames=%d cpu mean=%.3f p95=%.3f max=%.3f ms gpu mean=%.3f ms points=%d items=%d film=%d",
    pixelWidth, pixelHeight, cpu.count, cpu.reduce(0, +) / Double(max(1, cpu.count)), percentile(cpu, 0.95),
    cpu.max() ?? 0, gpuMean, points, draws, filmIndex))
