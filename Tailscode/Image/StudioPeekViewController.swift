import TailscodeCore
import UIKit

/// The whole picture behind a tile, for as long as a finger holds it: a tile is a square cut out of
/// the middle, and what is asked of a picture is better asked of all of it.
@MainActor
final class StudioPeekViewController: UIViewController {
    private let studio: ImageStudio
    private let exhibit: ImageGenExhibit
    private let picture = UIImageView()

    init(_ exhibit: ImageGenExhibit, in studio: ImageStudio) {
        self.studio = studio
        self.exhibit = exhibit
        super.init(nibName: nil, bundle: nil)
        show()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.backgroundColor = Theme.Color.codeBackground
        view = picture
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        studio.watch(self) { [weak self] _ in self?.show() }
    }

    private func show() {
        let image = studio.bitmap(for: exhibit) ?? studio.small(for: exhibit)
        if let image, picture.image?.cgImage !== image { picture.image = UIImage(cgImage: image) }
        let shape = studio.shape(of: exhibit) ?? image.map { ($0.width, $0.height) } ?? (1, 1)
        let room = CGSize(width: 420, height: 520)
        let scale = min(room.width / CGFloat(shape.0), room.height / CGFloat(shape.1))
        let size = CGSize(width: CGFloat(shape.0) * scale, height: CGFloat(shape.1) * scale)
        if preferredContentSize != size { preferredContentSize = size }
    }
}
