import AppKit
import TailscodeCore

/// The models' chips of one draft as vim holds them. The box keeps each as an attachment, and every
/// attachment stands on the same character; vim is given a letter of its own for each instead, from
/// the plane no text uses, so what it deletes, takes back or puts elsewhere is that chip and no
/// other. A letter is as long as the character it stands for, so no place in the draft moves.
@MainActor
final class PromptChipLetters {
    private var chips: [PeerChipAttachment] = []

    private static let plane: ClosedRange<UInt32> = 0xE000...0xF6FF

    static func isLetter(_ character: Character) -> Bool {
        character.unicodeScalars.first.map { plane.contains($0.value) } == true
    }

    /// Whether any chip of the draft is among these words.
    static func areAmong(_ words: String) -> Bool {
        words.unicodeScalars.contains { plane.contains($0.value) }
    }

    func forget() { chips = [] }

    func letter(for chip: PeerChipAttachment) -> String {
        let index = chips.firstIndex { $0 === chip } ?? chips.count
        if index == chips.count { chips.append(chip) }
        let scalar = Unicode.Scalar(Self.plane.lowerBound + UInt32(index % Self.plane.count))
        return scalar.map { String(Character($0)) } ?? "\u{FFFC}"
    }

    func chip(for character: Character) -> PeerChipAttachment? {
        guard Self.isLetter(character), let scalar = character.unicodeScalars.first?.value else { return nil }
        let index = Int(scalar - Self.plane.lowerBound)
        return chips.indices.contains(index) ? chips[index] : nil
    }

    /// The words as another app reads them, each chip as the `@handle` the lead reads.
    func spelledOut(_ words: String) -> String {
        guard Self.areAmong(words) else { return words }
        var placed: [PeerChipAttachment] = []
        for case let chip? in words.map({ chip(for: $0) }) where !placed.contains(where: { $0 === chip }) { placed.append(chip) }
        let handles = PeerChip.handles(placed.map(\.chip))
        return words.reduce(into: "") { out, character in
            guard Self.isLetter(character) else { return out.append(character) }
            guard let chip = chip(for: character), let index = placed.firstIndex(where: { $0 === chip }) else { return }
            out += "@" + handles[index]
        }
    }
}
