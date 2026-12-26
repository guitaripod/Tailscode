import UIKit

/// The list's search, standing in the bar where its title would: a field of its own row under the
/// bar cost the list a row and more on every screen it was not used on.
///
/// It is active from the first press in it until it is cancelled, so putting the keyboard down to
/// read what was found does not bring back what the search had put away.
@MainActor
final class ModelPickerSearch: NSObject, UITextFieldDelegate {
    let field = ModelSearchField()
    var onChange: (() -> Void)?
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            if isActive {
                field.becomeFirstResponder()
            } else {
                field.text = ""
                field.resignFirstResponder()
            }
            onChange?()
        }
    }

    override init() {
        super.init()
        field.delegate = self
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.smartDashesType = .no
        field.returnKeyType = .done
        field.clearButtonMode = .whileEditing
        field.addAction(UIAction { [weak self] _ in self?.onChange?() }, for: .editingChanged)
    }

    func textFieldDidBeginEditing(_ textField: UITextField) { isActive = true }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return false
    }
}

/// A search field as wide as the bar has room for and as tall as the buttons beside it.
final class ModelSearchField: UISearchTextField {
    private static let height: CGFloat = 40

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 1000, height: Self.height))
        borderStyle = .none
        backgroundColor = UIColor.label.withAlphaComponent(0.07)
        layer.cornerRadius = Self.height / 2
        layer.cornerCurve = .continuous
        clipsToBounds = true
        adjustsFontForContentSizeCategory = true
        font = Theme.Ramp.font(.rowTitle)
        maximumContentSizeCategory = .accessibilityMedium
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.layoutFittingExpandedSize.width, height: Self.height)
    }

    override func leftViewRect(forBounds bounds: CGRect) -> CGRect {
        super.leftViewRect(forBounds: bounds).offsetBy(dx: 5, dy: 0)
    }

    override func textRect(forBounds bounds: CGRect) -> CGRect { Self.inset(super.textRect(forBounds: bounds)) }

    override func editingRect(forBounds bounds: CGRect) -> CGRect { Self.inset(super.editingRect(forBounds: bounds)) }

    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { textRect(forBounds: bounds) }

    override func clearButtonRect(forBounds bounds: CGRect) -> CGRect {
        super.clearButtonRect(forBounds: bounds).offsetBy(dx: -4, dy: 0)
    }

    private static func inset(_ rect: CGRect) -> CGRect {
        rect.inset(by: UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 4))
    }
}
