import UIKit

/// One word on the board. Tapping it toggles selection (the board decides whether a selection is allowed).
/// A group tag, 1 to 4, shows in the top-left corner: the corner where a playing card prints its index, which
/// the centered word never reaches and which a thumb tapping the tile doesn't cover.
final class WordTileView: UIControl {
    let word: String

    /// The collection (1 to 4) this word was sorted into, or nil.
    var group: Int? {
        didSet {
            groupLabel.text = group.map(String.init)
            accessibilityValue = group.map { "Group \($0)" }
        }
    }

    override var isSelected: Bool { didSet { updateAppearance() } }
    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.7 : 1 } }

    override var accessibilityTraits: UIAccessibilityTraits {
        get { isSelected ? [.button, .selected] : .button }
        set {}
    }

    private let wordLabel = UILabel()
    private let groupLabel = UILabel()

    init(word: String, onTap: @escaping (WordTileView) -> Void) {
        self.word = word
        super.init(frame: .zero)
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous

        wordLabel.text = word
        wordLabel.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15, weight: .bold))
        wordLabel.adjustsFontForContentSizeCategory = true
        wordLabel.adjustsFontSizeToFitWidth = true
        wordLabel.minimumScaleFactor = 0.5
        wordLabel.numberOfLines = 2
        wordLabel.textAlignment = .center
        wordLabel.textColor = .label

        groupLabel.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: 13, weight: .heavy))
        groupLabel.adjustsFontForContentSizeCategory = true
        groupLabel.textColor = .label

        for label in [wordLabel, groupLabel] {
            label.isUserInteractionEnabled = false
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            wordLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            wordLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            wordLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            groupLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            groupLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
        ])

        addAction(UIAction { [unowned self] _ in onTap(self) }, for: .touchUpInside)
        isAccessibilityElement = true
        accessibilityLabel = word
        updateAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Selected tiles get a darker fill and a heavy outline, so selection never depends on color alone.
    private func updateAppearance() {
        backgroundColor = isSelected ? .systemGray3 : .systemGray5
        layer.borderColor = UIColor.label.cgColor
        layer.borderWidth = isSelected ? 3 : 0
    }
}
