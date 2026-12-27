import Foundation

/// The videos of one turn as one strip of small tiles, the way its pictures are.
///
/// A lone video keeps its poster and plays where it stands. Two or more are squares the size of a
/// picture strip's tiles, each with its name under it, one row of them until a press on the last
/// tile, which counts the rest, opens every row. A press on any other tile opens that video.
public enum VideoStrip {
    /// How many videos next to each other make a strip.
    public static let fewest = 2

    /// The height of a tile's name under it, the air between the two included.
    public static let nameHeight: Double = 18

    /// The air between two rows of an opened strip.
    public static let rowGap: Double = 8

    /// The rectangles of the tiles' pictures; a tile's name stands in the `nameHeight` under its
    /// own. `hidden` is how many the last tile counts, and nothing once the strip is open.
    public static func grid(
        count: Int, side: Double, available: Double, isOpen: Bool
    ) -> PictureGalleryLayout.Arrangement {
        guard count > 0, side > 0, available > 0 else { return .empty }
        let gap = PictureGalleryLayout.stripGap
        let tile = min(PictureGalleryLayout.stripSide(for: side), available)
        let fitting = max(1, Int(((available + gap) / (tile + gap)).rounded(.down)))
        let columns = min(fitting, PictureGalleryLayout.maximumColumns)
        let shown = isOpen ? count : min(count, columns)
        let tiles = (0..<shown).map { index in
            PictureGalleryLayout.Tile(
                index: index, x: Double(index % columns) * (tile + gap),
                y: Double(index / columns) * (tile + nameHeight + rowGap), width: tile, height: tile)
        }
        return PictureGalleryLayout.Arrangement(tiles: tiles, hidden: count - shown)
    }

    /// The whole strip's height, the last row's names included.
    public static func height(of arrangement: PictureGalleryLayout.Arrangement) -> Double {
        arrangement.tiles.isEmpty ? 0 : arrangement.height + nameHeight
    }

    /// `rows` with every run of neighbouring videos made one row by `strip`, once there are enough
    /// of them. A row `video` answers nothing for stands as it is.
    public static func folded<Row, Video>(
        _ rows: [Row], video: (Row) -> Video?, strip: (Row, [Video]) -> Row
    ) -> [Row] {
        var result: [Row] = []
        result.reserveCapacity(rows.count)
        var run: [Row] = []
        var videos: [Video] = []
        func flush() {
            if let first = run.first, videos.count >= fewest {
                result.append(strip(first, videos))
            } else {
                result += run
            }
            run.removeAll(keepingCapacity: true)
            videos.removeAll(keepingCapacity: true)
        }
        for row in rows {
            if let one = video(row) {
                run.append(row)
                videos.append(one)
            } else {
                flush()
                result.append(row)
            }
        }
        flush()
        return result
    }

    /// What a screen reader hears for a tile: the video it plays, or the ones it opens.
    public static func spoken(name: String, index: Int, count: Int, hidden: Int) -> String {
        hidden > 0
            ? Localized.text("Show all %@ videos", "\(count)")
            : Localized.text("Play %1$@, video %2$@ of %3$@", name, "\(index + 1)", "\(count)")
    }
}
