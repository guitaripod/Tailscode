import Foundation

/// The colours a picture is remembered by, for the light a portal shines in.
public enum PortalPalette {
    private static let petals = 12
    /// How far round the colour circle two of them have to be, in petals.
    private static let apart = 2
    /// Under this much colour altogether a picture is black and white, and has none to lend.
    private static let least = 0.018

    /// Up to three colours of a picture that has been made very small, the one there is most of first and no two
    /// alike. None where it has no colour to speak of.
    public static func colors(in pixels: [PresenceRGB]) -> [PresenceRGB] {
        guard !pixels.isEmpty else { return [] }
        var sums = [(weight: Double, red: Double, green: Double, blue: Double)](
            repeating: (0, 0, 0, 0), count: petals)
        var strength = 0.0
        for pixel in pixels {
            let (hue, chroma) = Contrast.hue(of: pixel)
            strength += chroma
            let petal = min(Int(hue * Double(petals)), petals - 1)
            let weight = chroma * chroma
            sums[petal].weight += weight
            sums[petal].red += pixel.red * weight
            sums[petal].green += pixel.green * weight
            sums[petal].blue += pixel.blue * weight
        }
        guard strength / Double(pixels.count) > least else { return [] }
        var taken: [Int] = []
        for petal in sums.indices.sorted(by: { (sums[$0].weight, $1) > (sums[$1].weight, $0) }) {
            guard sums[petal].weight > 0, taken.count < 3 else { break }
            let isClear = taken.allSatisfy { other in
                let gap = abs(petal - other)
                return min(gap, petals - gap) >= apart
            }
            if isClear { taken.append(petal) }
        }
        return taken.map { petal in
            let sum = sums[petal]
            return PresenceRGB(red: sum.red / sum.weight, green: sum.green / sum.weight, blue: sum.blue / sum.weight)
        }
    }
}
