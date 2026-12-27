import NytcHintsCore
import UIKit

/// One colored card showing a source's name and its hint for the selected color.
///
/// A withheld hint shows its placeholder and a "Show hint anyway" button. Tapping it calls `onReveal`;
/// the owner then rebuilds the card with `isRevealed` set, which shows the hidden text.
final class HintCardView: UIView {
    private let colorLabel = UILabel()
    private let hintLabel = UILabel()
    private let revealButton = UIButton(type: .system)

    init(sourceName: String, hint: Hint, isRevealed: Bool = false, onReveal: (() -> Void)? = nil) {
        super.init(frame: .zero)

        // The hidden text is read only here, and only once the reader has asked for it.
        let revealedText = isRevealed ? hint.hiddenText : nil
        let canReveal = hint.isWithheld && hint.hiddenText != nil && !isRevealed

        backgroundColor = hint.color.fillColor
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous

        colorLabel.text = sourceName.uppercased()
        colorLabel.font = .scaled(.caption1, weight: .bold)
        // 75% black keeps at least 5:1 contrast on all four tile colors (60% was 3.7:1 on purple).
        colorLabel.textColor = UIColor.black.withAlphaComponent(0.75)
        colorLabel.adjustsFontForContentSizeCategory = true

        hintLabel.text = revealedText ?? hint.text
        if hint.isWithheld, revealedText == nil {
            // Make it clear the app hid this hint, so it doesn't read as the source having none.
            hintLabel.font = .scaled(.body, weight: .regular).italic()
            hintLabel.textColor = UIColor.black.withAlphaComponent(0.75)
        } else {
            hintLabel.font = .scaled(.title2, weight: .semibold)
            hintLabel.textColor = .black
        }
        hintLabel.numberOfLines = 0
        hintLabel.adjustsFontForContentSizeCategory = true

        let stack = UIStackView(arrangedSubviews: [colorLabel, hintLabel])
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        if canReveal {
            var configuration = UIButton.Configuration.tinted()
            configuration.title = "Show hint anyway"
            configuration.baseForegroundColor = .black
            configuration.baseBackgroundColor = .white
            configuration.cornerStyle = .capsule
            configuration.buttonSize = .small
            revealButton.configuration = configuration
            revealButton.accessibilityIdentifier = "revealHint"
            revealButton.accessibilityHint = "Shows this hint even though it may give away the answers"
            revealButton.addAction(UIAction { _ in onReveal?() }, for: .touchUpInside)
            // Left-aligned at its natural size, not stretched across the card.
            let row = UIStackView(arrangedSubviews: [revealButton, UIView()])
            row.axis = .horizontal
            stack.addArrangedSubview(row)
            stack.setCustomSpacing(12, after: hintLabel)
        }

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),
        ])

        let withheldLabel = "\(hint.color.label) hint from \(sourceName) withheld: it may give away the answers"
        if canReveal {
            // The button must stay reachable, so the card can't be one combined element.
            isAccessibilityElement = false
            hintLabel.isAccessibilityElement = true
            hintLabel.accessibilityLabel = withheldLabel
            accessibilityElements = [hintLabel, revealButton]
        } else {
            isAccessibilityElement = true
            accessibilityLabel = hint.isWithheld && revealedText == nil
                ? withheldLabel
                : "\(hint.color.label) hint from \(sourceName): \(revealedText ?? hint.text)"
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

extension HintColor {
    /// The tile colors used in the NYT game.
    var fillColor: UIColor {
        switch self {
        case .yellow: UIColor(red: 0.976, green: 0.875, blue: 0.427, alpha: 1)
        case .green: UIColor(red: 0.627, green: 0.765, blue: 0.353, alpha: 1)
        case .blue: UIColor(red: 0.690, green: 0.769, blue: 0.937, alpha: 1)
        case .purple: UIColor(red: 0.729, green: 0.506, blue: 0.773, alpha: 1)
        }
    }
}

private extension UIFont {
    func italic() -> UIFont {
        fontDescriptor.withSymbolicTraits(.traitItalic).map { UIFont(descriptor: $0, size: 0) } ?? self
    }

    /// A system font at the text style's default size and the given weight, scaled with Dynamic Type.
    static func scaled(_ style: UIFont.TextStyle, weight: UIFont.Weight) -> UIFont {
        let defaultSize = preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).pointSize
        return UIFontMetrics(forTextStyle: style).scaledFont(for: .systemFont(ofSize: defaultSize, weight: weight))
    }
}
