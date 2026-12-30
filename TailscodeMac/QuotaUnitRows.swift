import AppKit
import TailscodeCore

/// What limits and costs are counted in, as rows of the Settings page: a list to pick from, the fields
/// of a unit of the person's own under it, and what the choice comes to in the numbers of their week.
@MainActor
final class QuotaUnitRows: NSStackView, NSTextFieldDelegate {
    private var form = QuotaUnitForm()
    private let onChange: () -> Void
    private let list = NSPopUpButton()
    private let name = NSTextField(string: "")
    private let symbol = NSTextField(string: "")
    private let week = NSTextField(string: "")
    private let left = NSSwitch()
    private let preview = QuotaUnitPreviewBlock()
    private var own: [NSView] = []
    private var leftRow = NSView()

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = MacTheme.Spacing.m
        build()
        fill()
        NotificationCenter.default.addObserver(
            self, selector: #selector(changedElsewhere), name: MoneySetting.didChange, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        list.addItems(withTitles: form.options)
        list.target = self
        list.action = #selector(picked)
        list.setAccessibilityLabel(QuotaUnitSetting.title)
        list.widthAnchor.constraint(lessThanOrEqualToConstant: SettingsRow.widestPopUp).isActive = true
        let fields = [
            (name, QuotaUnitSetting.nameTitle, 160.0), (symbol, QuotaUnitSetting.symbolTitle, 60),
            (week, QuotaUnitSetting.weekTitle, 120),
        ]
        own = fields.map { field, title, width in
            field.delegate = self
            field.setAccessibilityLabel(title)
            field.widthAnchor.constraint(equalToConstant: width).isActive = true
            return SettingsRow.make(title: title, trailing: [field])
        }
        left.controlSize = .small
        left.target = self
        left.action = #selector(leftChanged)
        left.setAccessibilityLabel(QuotaUnitSetting.leftTitle)
        leftRow = SettingsRow.make(title: QuotaUnitSetting.leftTitle, trailing: [left])
        let rows =
            [SettingsRow.make(title: QuotaUnitSetting.title, detail: QuotaUnitSetting.explanation, trailing: [list]), preview]
            + own + [leftRow]
        for row in rows {
            addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
    }

    /// Writes the unit into the rows.
    private func fill() {
        list.selectItem(at: form.selected)
        name.stringValue = form.unit.name
        symbol.stringValue = form.unit.symbol
        week.stringValue = form.weekText
        left.state = form.unit.showsLeft ? .on : .off
        own.forEach { $0.isHidden = !form.isOwn }
        leftRow.isHidden = !form.offersLeft
        preview.show(form.preview)
    }

    private func keep() {
        form.keep()
        list.selectItem(at: form.selected)
        leftRow.isHidden = !form.offersLeft
        preview.show(form.preview)
        onChange()
    }

    @objc private func picked() {
        form.pick(list.indexOfSelectedItem)
        fill()
        keep()
    }

    @objc private func leftChanged() {
        form.showsLeft(left.state == .on)
        keep()
    }

    func controlTextDidChange(_ notice: Notification) {
        guard let field = notice.object as? NSTextField else { return }
        switch field {
        case name: form.name(field.stringValue)
        case symbol: form.symbol(field.stringValue)
        default:
            guard let count = QuotaUnitForm.week(from: field.stringValue) else { return }
            form.week(count)
        }
        keep()
    }

    /// Another device chose, or the servers learned what a week is worth.
    @objc private func changedElsewhere() {
        preview.show(form.preview)
        guard QuotaUnitSetting.chosen != form.unit.settled, own.allSatisfy({ !isTyping(in: $0) }) else { return }
        form = QuotaUnitForm()
        fill()
    }

    private func isTyping(in row: NSView) -> Bool {
        guard let editor = window?.firstResponder as? NSTextView else { return false }
        return editor.isDescendant(of: row)
    }
}

/// The person's week as the usage window draws it, in the unit being made, with what a cost comes to
/// under it.
@MainActor
private final class QuotaUnitPreviewBlock: NSStackView {
    private let title = MacDialogs.detailLabel("")
    private let detail = MacDialogs.detailLabel("")
    private let amount = NSTextField(labelWithString: "")
    private let note = MacDialogs.detailLabel("", wraps: true)
    private let gauge = NSStackView()
    private var drawn: [Double?] = []

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = MacTheme.Spacing.s
        amount.font = .monospacedDigitSystemFont(ofSize: 22 * MacTheme.UIScale.factor, weight: .bold)
        amount.textColor = MacTheme.Color.label
        amount.lineBreakMode = .byTruncatingTail
        amount.setContentCompressionResistancePriority(MacTheme.Layout.belowWindowSize, for: .horizontal)
        let head = NSStackView(views: [title, RowKit.spacer(), detail])
        head.alignment = .firstBaseline
        gauge.orientation = .vertical
        for row in [head, amount, gauge, note] {
            addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ preview: QuotaUnitPreview) {
        title.stringValue = preview.title
        detail.stringValue = preview.detail
        amount.stringValue = preview.amount
        note.stringValue = preview.note ?? ""
        note.isHidden = preview.note == nil
        setAccessibilityLabel(preview.accessibilityLabel)
        draw(preview.row)
    }

    /// A bar is made for one reading, so it is made again only when the week moved.
    private func draw(_ row: PaceRow) {
        let reading = [row.fill, row.tick, row.tailEnd].map { $0.map { ($0 * 1000).rounded() } }
        guard drawn != reading else { return }
        drawn = reading
        gauge.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let bar = PaceBarView(row: row, surface: .opened, height: 6)
        gauge.addArrangedSubview(bar)
        bar.widthAnchor.constraint(equalTo: gauge.widthAnchor).isActive = true
    }
}
