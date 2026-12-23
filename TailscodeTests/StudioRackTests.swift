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

/// A rack with seven tiles, given its place and its room in the order a turned screen gives them.
@MainActor
private final class Shelf: NSObject, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    let rack = StudioRack(name: "Shelf")
    private let width: NSLayoutConstraint
    private let height: NSLayoutConstraint
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1210, height: 1210))
    private let room = UIViewController()

    override init() {
        width = rack.widthAnchor.constraint(equalToConstant: 0)
        height = rack.heightAnchor.constraint(equalToConstant: 0)
        super.init()
        rack.grid.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "tile")
        rack.grid.dataSource = self
        rack.grid.delegate = self
        window.rootViewController = room
        window.isHidden = false
        room.view.addSubview(rack)
        NSLayoutConstraint.activate([
            width, height, rack.topAnchor.constraint(equalTo: room.view.topAnchor),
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

    func tile(_ index: Int) -> CGRect? {
        rack.grid.collectionViewLayout.layoutAttributesForItem(at: IndexPath(item: index, section: 0))?.frame
    }

    func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { 7 }

    func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        view.dequeueReusableCell(withReuseIdentifier: "tile", for: path)
    }

    func collectionView(
        _ view: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt path: IndexPath
    ) -> CGSize {
        rack.size(isNote: false)
    }
}
