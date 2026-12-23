import CoreGraphics
import Testing

@testable import Tailscode

/// A row that measures itself while a finger moves the page may only push what the reader has not
/// come to yet.
@MainActor
struct TranscriptLayoutTests {
    @Test("A row met on the way up takes what it gained above itself, taller or shorter")
    func settlesUpward() {
        #expect(TranscriptLayout.settling(rowAt: 1004, gained: 59, middle: 1400) == 59)
        #expect(TranscriptLayout.settling(rowAt: 1004, gained: -51, middle: 1400) == -51)
        #expect(TranscriptLayout.settling(rowAt: 960, gained: 143, middle: 1400) == 143)
    }

    @Test("A row met on the way down grows away from the reader")
    func growsDownward() {
        #expect(TranscriptLayout.settling(rowAt: 1750, gained: 59, middle: 1400) == 0)
    }
}
