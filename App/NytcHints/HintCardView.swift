import NytcHintsCore
import UIKit

/// One colored card: a caption (a source name, or "ANSWERS") and its text.
///
/// A card can start hidden: it shows a placeholder and a button. Tapping the button calls `onReveal`;
/// the owner then rebuilds the card with `isRevealed` set, which shows the hidden text. The owner
/// decides what happens in between, such as asking the reader to confirm.
final class HintCardView: UIView {
    private let colorLabel = UILabel()
    private let hintLabel = UILabel()
    private let revealButton = UIButton(type: .system)

    /// A source's hint for one color. A withheld hint offers "Show hint anyway".
    convenience init(sourceName: String, hint: Hint, isRevealed: Bool = false, onReveal: (() -> Void)? = nil) {
        self.init(
            caption: sourceName,
            color: hint.color,
            text: hint.text,
            hiddenText: hint.isWithheld ? hint.hiddenText : nil,
            isRevealed: isRevealed,
            revealTitle: "Show hint anyway",
            revealHint: "Shows this hint even though it may give away the answers",
            revealIdentifier: "revealHint",
            spokenName: "\(hint.color.label) hint from \(sourceName)",
            spokenWhenHidden: "withheld: it may give away the answers",
            onReveal: onReveal)
    }

    /// The color's answers, hidden until the reader asks for them. `answers` is read only once `isRevealed`.
    convenience init(color: HintColor, answers: String, isRevealed: Bool, onReveal: (() -> Void)?) {
        self.init(
            caption: "Answers",
            color: color,
            text: "Answers hidden",
            hiddenText: answers,
            isRevealed: isRevealed,
            revealTitle: "Show answers",
            revealHint: "Asks you to confirm, then shows the answers for this color",
            revealIdentifier: "revealAnswers",
            spokenName: "\(color.label) answers",
            spokenWhenHidden: "hidden",
            onReveal: onReveal)
    }

    private init(
        caption: String, color: HintColor, text: String, hiddenText: String?, isRevealed: Bool,
        revealTitle: String, revealHint: String, revealIdentifier: String,
        spokenName: String, spokenWhenHidden: String, onReveal: (() -> Void)?
    ) {
        super.init(frame: .zero)

        // The hidden text is read only here, and only once the reader has asked for it.
        let revealedText = isRevealed ? hiddenText : nil
        let isHidden = hiddenText != nil && !isRevealed

        backgroundColor = color.fillColor
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous

        colorLabel.text = caption.uppercased()
        colorLabel.font = .scaled(.caption1, weight: .bold)
        // 75% black keeps at least 5:1 contrast on all four tile colors (60% was 3.7:1 on purple).
        colorLabel.textColor = UIColor.black.withAlphaComponent(0.75)
        colorLabel.adjustsFontForContentSizeCategory = true

        hintLabel.text = revealedText ?? text
        if isHidden {
            // Make it clear the app hid this, so it doesn't read as the source having none.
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

        if isHidden {
            var configuration = UIButton.Configuration.tinted()
            configuration.title = revealTitle
            configuration.baseForegroundColor = .black
            configuration.baseBackgroundColor = .white
            configuration.cornerStyle = .capsule
            configuration.buttonSize = .small
            revealButton.configuration = configuration
            revealButton.accessibilityIdentifier = revealIdentifier
            revealButton.accessibilityHint = revealHint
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

        if isHidden {
            // The button must stay reachable, so the card can't be one combined element.
            isAccessibilityElement = false
            hintLabel.isAccessibilityElement = true
            hintLabel.accessibilityLabel = "\(spokenName) \(spokenWhenHidden)"
            accessibilityElements = [hintLabel, revealButton]
        } else {
            isAccessibilityElement = true
            accessibilityLabel = "\(spokenName): \(revealedText ?? text)"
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
