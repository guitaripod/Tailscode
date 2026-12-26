import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

@MainActor
struct StudioRackTests {
    /// An iPad turned from upright to its side takes the shelf from a row as wide as the screen to a
    /// column of two. The column's tiles were sized for the row's width: one to a line, cut off at the edge.
    @Test func turningTheScreenGivesTheColumnTilesOfItsOwnWidth() throws {
        let shelf = Shelf()
        shelf.stand(.strip, width: 834, height: 94)
        let inRow = try #require(shelf.tile(0))
        shelf.stand(.rail, width: StudioRack.railWidth, height: 700)
        let first = try #require(shelf.tile(0))
        let second = try #require(shelf.tile(1))

        #expect(first.width < StudioRack.railWidth / 2)
        #expect(first.minY == second.minY)
        #expect(second.maxX <= StudioRack.railWidth)

        shelf.stand(.strip, width: 834, height: 94)
        #expect(shelf.tile(0) == inRow)
    }

    /// Whoever scrolls to the tile on the stage after a turn is told once the shelf has its new width.
    @Test func theShelfSaysItStandsOnlyOnceItHasItsNewWidth() {
        let shelf = Shelf()
        shelf.stand(.strip, width: 834, height: 94)
        var widths: [CGFloat] = []
        shelf.rack.onStand = { [unowned shelf] in widths.append(shelf.rack.grid.bounds.width) }
        shelf.stand(.rail, width: StudioRack.railWidth, height: 700)
        shelf.stand(nil, width: StudioRack.railWidth, height: 500)

        #expect(widths == [StudioRack.railWidth])
    }
}

/// The row pulled out into the gallery and pushed back.
@MainActor
struct StudioRackDrawerTests {
    /// A shelf at the foot of a phone's screen, with what a gallery needs over it.
    private func phone(count: Int = 90) -> Shelf {
        let shelf = Shelf(count: count, foot: 700)
        shelf.stand(.strip, width: 402, height: shelf.rack.stripHeight)
        return shelf
    }

    @Test func theGalleryBeginsWithWhatTheRowShowedAndClosesOnWhatItShowed() throws {
        let shelf = phone()
        let grid = shelf.rack.grid
        grid.contentOffset.x = 40 * 72
        shelf.rack.setOpen(true, animated: false)
        #expect(shelf.rack.isOpen)
        #expect(shelf.shown.contains(40))
        #expect(grid.contentOffset.x == 0 && grid.contentOffset.y > 0)
        #expect(grid.contentSize.height > grid.bounds.height)

        shelf.rack.marked = { IndexPath(item: 44, section: 0) }
        shelf.rack.setOpen(false, animated: false)
        #expect(!shelf.rack.isOpen)
        #expect(shelf.shown.contains(44))
        #expect(grid.contentOffset.y == 0)
        #expect(grid.isScrollEnabled)
    }

    /// The box grows over what is above it, and has to be touched there.
    @Test func theOpenGalleryIsTouchedWhereItIsSeen() {
        let shelf = phone()
        let over = CGPoint(x: 200, y: -300)
        #expect(!shelf.rack.point(inside: over, with: nil))
        shelf.rack.setOpen(true, animated: false)
        #expect(shelf.rack.point(inside: over, with: nil))
        #expect(shelf.rack.bounds.height == shelf.rack.stripHeight)
    }

    @Test func aScreenThatIsTurnedOrRunsOutOfPicturesHasTheRowAgain() {
        let shelf = phone()
        var shares: [CGFloat] = []
        shelf.rack.onOpenness = { shares.append($0) }
        shelf.rack.setOpen(true, animated: false)
        #expect(shares.last == 1)
        shelf.stand(.rail, width: StudioRack.railWidth, height: 600)
        #expect(!shelf.rack.isOpen && shares.last == 0)

        shelf.stand(.strip, width: 402, height: shelf.rack.stripHeight)
        shelf.rack.setOpen(true, animated: false)
        shelf.rack.holdsNote = true
        #expect(!shelf.rack.isOpen)
        shelf.rack.setOpen(true, animated: false)
        #expect(!shelf.rack.isOpen)
    }

    /// Hundreds of pictures cost what a screenful does.
    @Test func onlyWhatIsInSightIsLaidOut() {
        let shelf = phone(count: 2000)
        shelf.rack.setOpen(true, animated: false)
        #expect(shelf.shown.count < 60)
    }
}

/// A rack with some tiles, given its place and its room in the order a turned screen gives them.
@MainActor
private final class Shelf: NSObject, UICollectionViewDataSource {
    let rack = StudioRack(name: "Shelf")
    private let width: NSLayoutConstraint
    private let height: NSLayoutConstraint
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1210, height: 1210))
    private let room = UIViewController()
    private let count: Int

    init(count: Int = 7, foot: CGFloat? = nil) {
        self.count = count
        width = rack.widthAnchor.constraint(equalToConstant: 0)
        height = rack.heightAnchor.constraint(equalToConstant: 0)
        super.init()
        rack.grid.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "tile")
        rack.grid.dataSource = self
        window.rootViewController = room
        window.isHidden = false
        room.view.addSubview(rack)
        NSLayoutConstraint.activate([
            width, height,
            foot.map { rack.bottomAnchor.constraint(equalTo: room.view.topAnchor, constant: $0) }
                ?? rack.topAnchor.constraint(equalTo: room.view.topAnchor),
            rack.leadingAnchor.constraint(equalTo: room.view.leadingAnchor),
        ])
    }

    /// The layout is asked once at the old width, the way iOS asks it in the middle of a turn.
    func stand(_ placement: StudioShelfPlacement?, width: CGFloat, height: CGFloat) {
        if let placement {
            rack.place(placement, isSlim: false)
            _ = tile(0)
        }
        self.width.constant = width
        self.height.constant = height
        room.view.setNeedsLayout()
        window.layoutIfNeeded()
    }

    /// The tiles that have a view on the screen.
    var shown: [Int] {
        rack.grid.layoutIfNeeded()
        return rack.grid.indexPathsForVisibleItems.map(\.item).sorted()
    }

    func tile(_ index: Int) -> CGRect? {
        rack.grid.collectionViewLayout.layoutAttributesForItem(at: IndexPath(item: index, section: 0))?.frame
    }

    func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { count }

    func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        view.dequeueReusableCell(withReuseIdentifier: "tile", for: path)
    }
}
