import Foundation
import Testing
@testable import TailscodeCore

@Suite struct ModelNeedlesTrimTests {
    @Test func trimmingIsFoundationsTrimForEveryEdge() {
        let edges: [Unicode.Scalar] = [
            " ", "\t", "\n", "\r", "\u{0B}", "\u{0C}", "\u{85}", "\u{A0}", "\u{1680}", "\u{2000}", "\u{200A}",
            "\u{200B}", "\u{2028}", "\u{2029}", "\u{202F}", "\u{205F}", "\u{3000}", "\u{FEFF}", "\u{180E}", "a", "/",
            "\u{301}", "é", "🙂",
        ]
        var seed: UInt64 = 0x7417
        for _ in 0..<4000 {
            var text = ""
            for _ in 0..<Int(seed % 6) {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                text.unicodeScalars.append(edges[Int(seed >> 33) % edges.count])
            }
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            #expect(ModelNeedles.trimmed(text) == text.trimmingCharacters(in: .whitespacesAndNewlines), "\(text.unicodeScalars.map(\.value))")
        }
        #expect(ModelNeedles.trimmed("") == "")
        #expect(ModelNeedles.trimmed("  opus  ") == "opus")
    }
}
