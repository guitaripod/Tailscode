import Foundation
import Testing

@testable import TailscodeCore

@Suite("Pro Live Activity note")
struct ProActivityNoteTests {
    private var words: [String] {
        [
            ProActivityNote.title, ProActivityNote.detail, ProActivityNote.action,
            ProActivityNote.sheetHeadline, ProActivityNote.sheetPitch,
        ]
    }

    @Test("Every line has words to show")
    func nonEmpty() {
        for word in words {
            #expect(!word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(word)")
        }
    }

    @Test("The note leaves how Pro is paid for to the plans under it")
    func namesNoPlan() {
        for word in words {
            #expect(!word.lowercased().contains("subscription"), "\(word)")
            #expect(!word.lowercased().contains("one purchase"), "\(word)")
            #expect(!word.lowercased().contains("renews"), "\(word)")
        }
    }

    @Test("The note names the free card and the one Pro adds")
    func namesTheLimit() {
        #expect(ProActivityNote.title.localizedCaseInsensitiveContains("one turn"))
        #expect(ProActivityNote.title.localizedCaseInsensitiveContains("Lock Screen"))
        #expect(ProActivityNote.detail.localizedCaseInsensitiveContains("every running turn"))
        #expect(ProActivityNote.sheetPitch.localizedCaseInsensitiveContains("every running session"))
    }

    @Test("Nothing the note says asks for support, thanks or funding")
    func givesAndNeverAsks() {
        for word in words {
            let lowered = word.lowercased()
            for asking in ["support", "fund", "thank", "tip", "donat"] {
                #expect(!lowered.contains(asking), "\(word)")
            }
        }
    }
}
