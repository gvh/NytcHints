import UIKit

/// The collector row below the board: boxes 1 to 4, then Clear. Tapping a number tags the selected words with
/// that collection; Clear removes the tags from the selected words. They're inactive while nothing is selected.
/// The owner sets the height and width so the boxes match the board's tiles.
final class SolvedBoxesView: UIView {
    enum Slot {
        case group(Int)
        case clear
    }

    /// Called when an active box is tapped.
    var onTap: ((Slot) -> Void)?

    /// Whether any words are selected. The boxes dim and ignore taps when not.
    var isActive = false {
        didSet {
            for box in boxes {
                box.isEnabled = isActive
                box.alpha = isActive ? 1 : 0.4
            }
        }
    }

    private var boxes: [UIControl] = []

    init() {
        super.init(frame: .zero)
        accessibilityIdentifier = "solvedBoxes"

        let slots: [(title: String, slot: Slot)] = (1...4).map { ("\($0)", .group($0)) } + [("Clear", .clear)]
        boxes = slots.map { entry in
            let box = Self.box(title: entry.title, isClear: entry.title == "Clear")
            box.addAction(UIAction { [weak self] _ in self?.onTap?(entry.slot) }, for: .touchUpInside)
            return box
        }
        isActive = false

        let row = UIStackView(arrangedSubviews: boxes)
        row.axis = .horizontal
        row.spacing = 8
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static func box(title: String, isClear: Bool) -> UIControl {
        let box = UIControl()
        box.layer.cornerRadius = 12
        box.layer.cornerCurve = .continuous
        box.layer.borderWidth = 2
        box.layer.borderColor = UIColor.systemGray3.cgColor

        let label = UILabel()
        label.text = title
        label.isUserInteractionEnabled = false
        label.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .systemFont(ofSize: isClear ? 14 : 20, weight: .bold))
        label.adjustsFontForContentSizeCategory = true
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        label.textColor = .label
        label.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: box.leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -2),
        ])
        box.isAccessibilityElement = true
        box.accessibilityTraits = .button
        box.accessibilityLabel = isClear ? "Clear tags" : "Group \(title)"
        box.accessibilityIdentifier = isClear ? "collector-clear" : "collector-\(title)"
        return box
    }
}
