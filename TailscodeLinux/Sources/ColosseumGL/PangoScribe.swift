import CColosseum
import Foundation
import TailscodeCore

/// Sets the Colosseum's words with Pango. It is asked on one thread at a time, never the
/// interface's.
public final class PangoScribe: ColosseumScribe, @unchecked Sendable {
    private let scribe: OpaquePointer

    public init(family: String = "Sans", mono: String = "Monospace") {
        scribe = tailscode_scribe_new(family, mono)
    }

    deinit { tailscode_scribe_free(scribe) }

    public func measure(_ line: ColosseumLine) -> ColosseumMeasure {
        with(line) { taken in
            let made = tailscode_scribe_measure(scribe, taken)
            return ColosseumMeasure(width: made.width, height: made.height, lines: Int(made.lines), cut: made.cut != 0)
        }
    }

    public func draw(_ line: ColosseumLine, width: Int, height: Int, scale: Double, pad: Int) -> [UInt8] {
        guard width > 0, height > 0 else { return [] }
        return with(line) { taken in
            [UInt8](unsafeUninitializedCapacity: width * height * 4) { bytes, count in
                let drawn = tailscode_scribe_draw(scribe, taken, Int32(width), Int32(height), scale, Int32(pad), bytes.baseAddress!)
                count = drawn != 0 ? width * height * 4 : 0
            }
        }
    }

    /// The line as C reads it, its texts alive for as long as `body` runs.
    private func with<Value>(_ line: ColosseumLine, _ body: (UnsafePointer<TailscodeScribeLine>) -> Value) -> Value {
        let texts = line.runs.map { strdup($0.text) }
        defer { texts.forEach { free($0) } }
        let runs = zip(line.runs, texts).map { run, text in
            TailscodeScribeRun(
                text: UnsafePointer(text),
                ink: UInt32(run.ink.red) << 24 | UInt32(run.ink.green) << 16 | UInt32(run.ink.blue) << 8 | UInt32(run.ink.alpha),
                weight: Self.weight(run.weight), mono: run.mono ? 1 : 0)
        }
        return runs.withUnsafeBufferPointer { buffer in
            var made = TailscodeScribeLine(
                runs: buffer.baseAddress, run_count: Int32(buffer.count), lines: Int32(line.lines), alignment: Int32(line.alignment.rawValue),
                edged: line.edged ? 1 : 0, size: line.size, width: line.width, tracking: line.tracking)
            return body(&made)
        }
    }

    private static func weight(_ weight: ColosseumRun.Weight) -> Int32 {
        switch weight {
        case .regular: return 400
        case .medium: return 500
        case .semibold: return 650
        case .heavy: return 850
        }
    }
}
