import CoreGraphics
import CoreText
import Foundation
import Metal
import TailscodeCore
import Testing

@testable import TailscodeMetal

/// The lake is drawn in the dark and its pixels are read: a page must run on from it without a seam in
/// every state, and what the hours held must be there to see.
@Suite struct LakeRendererTests {
    private static let width = 200, height = 236
    private static let grounds = [
        (PresenceRGB(red: 0, green: 0, blue: 0), true), (PresenceRGB(red: 0.949, green: 0.949, blue: 0.969), false),
        (PresenceRGB(red: 0.12, green: 0.12, blue: 0.13), true),
    ]

    private struct Drawing {
        let bytes: [UInt8]

        func color(x: Int, y: Int) -> SIMD3<Double> {
            let at = (y * LakeRendererTests.width + x) * 4
            return SIMD3(Double(bytes[at + 2]), Double(bytes[at + 1]), Double(bytes[at])) / 255
        }

        func apart(from other: Drawing) -> Double {
            zip(bytes, other.bytes).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(bytes.count) / 255
        }
    }

    private func draw(_ state: JournalDemo.State, on ground: PresenceRGB = grounds[0].0, dark: Bool = true) throws -> Drawing {
        let reading = JournalDemo.reading(state)
        let room = try #require(
            LakeDarkroom(
                width: Double(Self.width), height: Double(Self.height), scale: 1, dress: LakeDress(ground: ground, isDark: dark)))
        let weather = JournalWeather(reading.phase, hasPage: reading.page != nil)
        let lake = reading.page.map(JournalLake.init) ?? JournalLake(waiting: reading.span)
        _ = room.picture(after: 4) { director, renderer, now in
            guard now == 0 else { return }
            director.weather(weather, at: 0)
            renderer.show(lake)
            director.show(lake, isSame: false, at: 0)
        }
        return Drawing(bytes: room.pixels())
    }

    @Test func uniformsMatchTheShadersLayout() { #expect(MemoryLayout<LakeUniforms>.stride == 11 * 16) }

    @Test(.enabled(if: LakeKit.shared != nil), arguments: JournalDemo.State.allCases)
    func thePageRunsOnFromTheWaterWithoutASeam(_ state: JournalDemo.State) throws {
        for (ground, dark) in Self.grounds {
            let drawing = try draw(state, on: ground, dark: dark)
            let paper = SIMD3(ground.red, ground.green, ground.blue)
            for x in stride(from: 0, to: Self.width, by: 7) {
                let off = drawing.color(x: x, y: Self.height - 1) - paper
                #expect((off * off).sum() < 0.0012, "\(state), column \(x): \(off)")
            }
        }
    }

    @Test(.enabled(if: LakeKit.shared != nil)) func everyStateIsAWeatherOfItsOwn() throws {
        let drawings = try [JournalDemo.State.gathering, .writing, .written, .quiet, .unreachable].map { try draw($0) }
        for (index, one) in drawings.enumerated() {
            for other in drawings.dropFirst(index + 1) { #expect(one.apart(from: other) > 0.008) }
        }
    }

    @Test(.enabled(if: LakeKit.shared != nil)) func theSameLakeIsDrawnTheSameTwice() throws {
        #expect(try draw(.written).apart(from: draw(.written)) == 0)
    }
}

/// Where words stand before any of them is there.
@Suite struct InkSettingTests {
    private let style = InkStyle(
        font: CTFontCreateWithName("Georgia" as CFString, 20, nil), ink: CGColor(gray: 0, alpha: 1), dim: CGColor(gray: 0.5, alpha: 1))

    @Test(arguments: [
        "Every harbor now shows the week's tides", "どの港にも今週の潮汐が表示されます", "كل ميناء يعرض الآن مد الأسبوع",
        "Donaudampfschifffahrtsgesellschaftskapitän", "One  two\nthree",
    ])
    func everyWordStandsOnceInsideItsWidth(_ text: String) {
        for width in [90.0, 160, 400] {
            let setting = InkSetting(text, width: width, style: style)
            let letters = setting.words.map(\.text).joined()
            #expect(letters == text.filter { !$0.isWhitespace })
            for word in setting.words {
                #expect(word.box.minX >= -1 && word.box.maxX <= width + 1, "\(word.text) in \(width)")
                #expect(word.box.minY >= -1 && word.box.maxY <= setting.height + 1)
            }
        }
    }

    @Test func aWordStillBeingWrittenIsHeldBack() {
        #expect(InkSetting.whole("The map ope") == "The map ")
        #expect(InkSetting.whole("The map opens.") == "The map opens.")
        #expect(InkSetting.whole("潮汐表") == "潮汐表")
        #expect(InkSetting.whole("The") == "")
    }

    @Test func wordsAlreadyThereDoNotMoveAsMoreArrive() {
        let whole = "Every harbor now shows the week's tides at a glance"
        let full = InkSetting(whole, width: 180, style: style)
        for count in 1..<full.words.count {
            let end = NSMaxRange(full.words[count - 1].range)
            let part = InkSetting((whole as NSString).substring(to: end), width: 180, style: style)
            #expect(part.words == Array(full.words.prefix(count)))
        }
    }
}
