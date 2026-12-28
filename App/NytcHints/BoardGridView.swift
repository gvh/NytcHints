import UIKit

/// The day's 16 words as a 4×4 grid of tiles, like the puzzle's starting screen. Words only: no groups, no colors.
/// Up to four words can be selected at once, and the selection can be tagged with a collection number (1 to 4).
/// Everything here is in memory only.
final class BoardGridView: UIView {
    static let maxSelection = 4

    /// Called whenever the number of selected words changes.
    var onSelectionChange: ((Int) -> Void)?

    /// The height of every tile (they're all equal), so other views can match it.
    var tileHeightAnchor: NSLayoutDimension { tiles[0].heightAnchor }

    private var tiles: [WordTileView] = []

    private var selected: [WordTileView] { tiles.filter(\.isSelected) }

    init(words: [String]) {
        super.init(frame: .zero)
        accessibilityIdentifier = "boardGrid"
        tiles = words.map { word in WordTileView(word: word) { [weak self] tile in self?.tapped(tile) } }

        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 8
        rows.distribution = .fillEqually
        rows.translatesAutoresizingMaskIntoConstraints = false

        for start in stride(from: 0, to: tiles.count, by: 4) {
            let row = UIStackView(arrangedSubviews: Array(tiles[start..<min(start + 4, tiles.count)]))
            row.axis = .horizontal
            row.spacing = 8
            row.distribution = .fillEqually
            rows.addArrangedSubview(row)
        }
        addSubview(rows)

        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: topAnchor),
            rows.bottomAnchor.constraint(equalTo: bottomAnchor),
            rows.leadingAnchor.constraint(equalTo: leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: trailingAnchor),
            // Square overall: four rows of tiles plus three 8pt gaps. Each tile is about half as wide as tall.
            heightAnchor.constraint(equalTo: widthAnchor, constant: -24),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Tapping selects a word, or deselects it if it was selected. A fifth selection is ignored.
    /// Taps arrive once per touch, so a double tap simply toggles twice; no timer-based debounce is needed.
    private func tapped(_ tile: WordTileView) {
        if tile.isSelected {
            tile.isSelected = false
        } else if selected.count < Self.maxSelection {
            tile.isSelected = true
        } else {
            return
        }
        onSelectionChange?(selected.count)
    }

    /// Removes every tag from every word. The current selection is left alone.
    func clearAllTags() {
        tiles.forEach { $0.group = nil }
    }

    /// Tags every selected word with `group` (1 to 4), or removes their tags for nil, then clears the selection.
    func tagSelection(_ group: Int?) {
        let chosen = selected
        guard !chosen.isEmpty else { return }
        for tile in chosen {
            tile.group = group
            tile.isSelected = false
        }
        onSelectionChange?(0)
    }
}
