import NytcHintsCore
import UIKit

/// Pick a color tab and a date; shows that color's hint from each source, one row per source.
final class HintsViewController: UIViewController {
    private let tabsStack = UIStackView()
    private var tabButtons: [HintColor: UIButton] = [:]
    private var startTab: UIButton?
    /// The selected color tab, or nil for the Game tab (the bare board, no clues). The app opens on Game, which fetches no hint pages.
    private var selectedColor: HintColor?
    #if os(tvOS)
    /// tvOS has no date picker; only today and yesterday are allowed anyway, so two segments do.
    /// It's display-only: the color tabs are the focusable things, and Play/Pause flips the day.
    private let dateControl = UISegmentedControl(items: ["Today", "Yesterday"])
    #else
    private let datePicker = UIDatePicker()
    private let refreshControl = UIRefreshControl()
    #endif
    private let dateRow = UIStackView()
    private let dateSpacer = UIView()
    /// Removes every collection tag from the board. Only the Game tab has a board, so only it shows this.
    private let clearAllButton = UIButton(type: .system)
    private let cardsStack = UIStackView()
    /// Tabs and date, fixed above whatever the selected tab shows.
    private let headerStack = UIStackView()
    private let scrollView = UIScrollView()
    /// The Game tab's page: the board centered between the date and the collector boxes, the boxes at the bottom.
    private let startContainer = UIView()
    private let boardArea = UILayoutGuide()
    private let boxes = SolvedBoxesView()
    private var boardGrid: BoardGridView?
    private var boardGridWords: [String] = []
    private let contentStack = UIStackView()
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .large)

    private var loadTask: Task<Void, Never>?

    /// Successful results for this session, so flipping dates doesn't refetch whole articles.
    /// Failures aren't stored, so pulling down always retries them.
    private var cache: [String: [Hint]] = [:]

    /// Withheld hints the reader chose to show ("source|date|color"). Kept for the session so
    /// switching tabs or dates doesn't hide them again. Nothing is saved to disk.
    private var revealed: Set<String> = []

    /// The day's board (its four groups are the answers), by date. Only the ANSWERS row reads the groups.
    private var boards: [String: Board] = [:]

    /// Board requests in flight, by date. The Game tab needs only these, never the hint pages.
    private var boardTasks: [String: Task<Board?, Never>] = [:]

    /// Dates whose hint pages have been requested. They're fetched the first time a color tab is shown.
    private var hintsRequested: Set<String> = []

    /// Colors whose answers the reader confirmed showing ("date|color"). In memory only, like `revealed`.
    private var revealedAnswers: Set<String> = []

    /// The sources, in display order.
    private let sources = SourceName.allCases.map(\.source)

    /// The date the rows below belong to.
    private var loadedDate = PuzzleDate.today
    /// Sources whose fetch for `loadedDate` hasn't finished.
    private var pending: Set<String> = []
    /// Sources whose fetch for `loadedDate` failed.
    private var failures: [String: HintError] = [:]

    /// The day the date limits were last computed for.
    private var lastToday = PuzzleDate.today

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Connections Hints"
        #if !os(tvOS)
        view.backgroundColor = .systemBackground
        #endif

        configureTabs()

        #if os(tvOS)
        dateControl.selectedSegmentIndex = 0
        dateControl.isUserInteractionEnabled = false
        let playPause = UITapGestureRecognizer(target: self, action: #selector(playPausePressed))
        playPause.allowedPressTypes = [UIPress.PressType.playPause.rawValue as NSNumber]
        view.addGestureRecognizer(playPause)
        let dateView: UIView = dateControl
        #else
        datePicker.datePickerMode = .date
        datePicker.preferredDatePickerStyle = .compact
        datePicker.addTarget(self, action: #selector(dateChanged), for: .valueChanged)
        updateDateLimits()
        let dateView: UIView = datePicker
        #endif

        // The spacer (not the date control) absorbs the extra width, keeping the date at the leading edge.
        dateView.setContentHuggingPriority(.required, for: .horizontal)
        dateSpacer.setContentHuggingPriority(.fittingSizeLevel, for: .horizontal)
        var clearAll = UIButton.Configuration.bordered()
        clearAll.title = "Clear All"
        clearAll.cornerStyle = .large
        clearAllButton.configuration = clearAll
        clearAllButton.accessibilityIdentifier = "clearAll"
        clearAllButton.accessibilityLabel = "Clear all tags"
        clearAllButton.setContentHuggingPriority(.required, for: .horizontal)
        clearAllButton.addAction(UIAction { [weak self] _ in self?.boardGrid?.clearAllTags() }, for: .touchUpInside)
        // Flush left, then the date beside it.
        dateRow.addArrangedSubview(clearAllButton)
        dateRow.setCustomSpacing(12, after: clearAllButton)
        dateRow.addArrangedSubview(dateView)
        dateRow.addArrangedSubview(dateSpacer)
        dateRow.alignment = .center

        cardsStack.axis = .vertical
        cardsStack.spacing = 12

        statusLabel.font = .preferredFont(forTextStyle: .body)
        statusLabel.textColor = .secondaryLabel
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.accessibilityIdentifier = "statusLabel"

        spinner.hidesWhenStopped = true

        let content = contentStack
        [cardsStack, statusLabel, spinner].forEach(content.addArrangedSubview)
        [tabsStack, dateRow].forEach(headerStack.addArrangedSubview)
        headerStack.axis = .vertical
        headerStack.spacing = 24
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        content.axis = .vertical
        content.spacing = 24
        content.isLayoutMarginsRelativeArrangement = true
        content.translatesAutoresizingMaskIntoConstraints = false

        scrollView.alwaysBounceVertical = true
        #if !os(tvOS)
        refreshControl.addTarget(self, action: #selector(refreshPulled), for: .valueChanged)
        scrollView.refreshControl = refreshControl
        #endif
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(content)
        view.addSubview(scrollView)
        view.addSubview(headerStack)
        configureStartContainer()

        // The content is exactly as wide as the scroll view, so it scrolls vertically only.
        // Readable-width insets are applied as layout margins in viewDidLayoutSubviews.
        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),
            headerStack.leadingAnchor.constraint(equalTo: view.readableContentGuide.leadingAnchor),
            headerStack.trailingAnchor.constraint(equalTo: view.readableContentGuide.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: headerStack.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            content.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
        ])

        NotificationCenter.default.addObserver(
            self, selector: #selector(dayMayHaveChanged),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(dayMayHaveChanged),
            name: UIApplication.significantTimeChangeNotification, object: nil)

        loadHints()
    }

    /// Builds the Game page. The collector boxes sit at the bottom; the board is centered in the space
    /// between the header (tabs and date) and those boxes.
    private func configureStartContainer() {
        startContainer.isHidden = true
        startContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(startContainer)

        boxes.translatesAutoresizingMaskIntoConstraints = false
        boxes.onTap = { [weak self] slot in
            switch slot {
            case .group(let number): self?.boardGrid?.tagSelection(number)
            case .clear: self?.boardGrid?.tagSelection(nil)
            }
        }
        startContainer.addSubview(boxes)
        startContainer.addLayoutGuide(boardArea)

        let readable = view.readableContentGuide
        NSLayoutConstraint.activate([
            startContainer.topAnchor.constraint(equalTo: headerStack.bottomAnchor),
            startContainer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            startContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            startContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            // Width and height come from the board's tiles (see showStartBoard), so both stay one size.
            boxes.centerXAnchor.constraint(equalTo: startContainer.centerXAnchor),
            boxes.bottomAnchor.constraint(equalTo: startContainer.bottomAnchor, constant: -16),

            // The board is centered in this area, which keeps at least 16pt clear above and below it.
            boardArea.topAnchor.constraint(equalTo: startContainer.topAnchor, constant: 16),
            boardArea.bottomAnchor.constraint(equalTo: boxes.topAnchor, constant: -16),
            boardArea.leadingAnchor.constraint(equalTo: readable.leadingAnchor),
            boardArea.trailingAnchor.constraint(equalTo: readable.trailingAnchor),
        ])
    }

    /// Puts the 16-word grid in the Game page, centered in `boardArea`. Unchanged words keep the existing grid.
    private func showStartBoard(words: [String]) {
        if boardGridWords != words {
            boardGrid?.removeFromSuperview()
            let grid = BoardGridView(words: words)
            grid.translatesAutoresizingMaskIntoConstraints = false
            grid.onSelectionChange = { [weak self] count in self?.boxes.isActive = count > 0 }
            boxes.isActive = false
            startContainer.addSubview(grid)

            // Full width when it fits; otherwise the height limit shrinks it (it keeps its shape).
            let fullWidth = grid.widthAnchor.constraint(equalTo: boardArea.widthAnchor)
            fullWidth.priority = .defaultHigh
            NSLayoutConstraint.activate([
                grid.centerXAnchor.constraint(equalTo: boardArea.centerXAnchor),
                grid.centerYAnchor.constraint(equalTo: boardArea.centerYAnchor),
                grid.widthAnchor.constraint(lessThanOrEqualTo: boardArea.widthAnchor),
                grid.heightAnchor.constraint(lessThanOrEqualTo: boardArea.heightAnchor),
                fullWidth,
                // The collector boxes match the tiles, so if space runs out they shrink together.
                boxes.widthAnchor.constraint(equalTo: grid.widthAnchor),
                boxes.heightAnchor.constraint(equalTo: grid.tileHeightAnchor),
            ])
            boardGrid = grid
            boardGridWords = words
        }
        startContainer.isHidden = false
        scrollView.isHidden = true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let readable = view.readableContentGuide.layoutFrame
        let margins = NSDirectionalEdgeInsets(
            top: 24, leading: readable.minX, bottom: 24, trailing: view.bounds.width - readable.maxX)
        if contentStack.directionalLayoutMargins != margins {
            contentStack.directionalLayoutMargins = margins
        }
    }

    // MARK: - Color tabs

    /// Five equal-width tabs: Game, then the four group colors. The selected tab gets a heavy outline and bold title.
    private func configureTabs() {
        tabsStack.axis = .horizontal
        tabsStack.distribution = .fillEqually
        tabsStack.spacing = 8
        tabsStack.accessibilityIdentifier = "colorTabs"

        // Game comes first. It's white, so a thin gray outline keeps it visible when it isn't selected.
        let start = makeTabButton(title: "Game", fill: .white, identifier: "tab-game", restingOutline: true) {
            [weak self] in self?.select(nil)
        }
        start.isSelected = true
        startTab = start
        tabsStack.addArrangedSubview(start)

        for color in HintColor.allCases {
            let button = makeTabButton(title: color.label, fill: color.fillColor, identifier: "tab-\(color.rawValue)") {
                [weak self] in self?.select(color)
            }
            tabButtons[color] = button
            tabsStack.addArrangedSubview(button)
        }
    }

    private func makeTabButton(
        title: String, fill: UIColor, identifier: String, restingOutline: Bool = false, action: @escaping () -> Void
    ) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.baseBackgroundColor = fill
        configuration.baseForegroundColor = .black
        configuration.cornerStyle = .large
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 4, bottom: 14, trailing: 4)
        configuration.titleLineBreakMode = .byTruncatingTail

        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.configurationUpdateHandler = { button in
            var configuration = button.configuration
            configuration?.attributedTitle = AttributedString(title, attributes: AttributeContainer([
                .font: UIFont.scaledTabFont(bold: button.isSelected),
                .foregroundColor: UIColor.black,
            ]))
            configuration?.background.strokeColor = button.isSelected ? .label : .systemGray3
            configuration?.background.strokeWidth = button.isSelected ? 4 : (restingOutline ? 1 : 0)
            button.configuration = configuration
        }
        button.accessibilityLabel = title
        button.accessibilityIdentifier = identifier
        return button
    }

    /// Selects a color tab, or the Game tab for nil.
    private func select(_ color: HintColor?) {
        guard color != selectedColor else { return }
        selectedColor.flatMap { tabButtons[$0] }?.isSelected = false
        startTab?.isSelected = false
        selectedColor = color
        if let color { tabButtons[color]?.isSelected = true } else { startTab?.isSelected = true }
        // Hint pages are fetched only once a color tab is first opened for the day.
        if color != nil, !hintsRequested.contains(loadedDate.description) {
            loadHints()
        } else {
            render()
        }
    }

    // MARK: - Date

    /// The day being shown.
    private var selectedDate: Date {
        #if os(tvOS)
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        return dateControl.selectedSegmentIndex == 1
            ? calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday
            : Date()
        #else
        datePicker.date
        #endif
    }

    /// Only today's puzzle matters, with yesterday's as the one step back.
    private func updateDateLimits() {
        #if !os(tvOS)
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        datePicker.minimumDate = calendar.date(byAdding: .day, value: -1, to: startOfToday)
        datePicker.maximumDate = calendar.date(byAdding: .day, value: 1, to: startOfToday)?.addingTimeInterval(-1)
        #endif
    }

    /// If the app was left open past midnight, roll the limits forward. The picker follows if it was showing
    /// "today", or if its day has fallen out of the new range.
    @objc private func dayMayHaveChanged() {
        let today = PuzzleDate.today
        guard today != lastToday else { return }
        #if os(tvOS)
        // The segments are relative ("Today"/"Yesterday"), so they follow the new day on their own.
        lastToday = today
        loadHints()
        #else
        let wasShowingToday = PuzzleDate(date: datePicker.date) == lastToday
        lastToday = today
        updateDateLimits()
        let outOfRange = datePicker.minimumDate.map { datePicker.date < $0 } ?? false
        if wasShowingToday || outOfRange {
            datePicker.setDate(Date(), animated: false)
            loadHints()
        }
        #endif
    }

    @objc private func dateChanged() {
        loadHints()
    }

    #if os(tvOS)
    @objc private func playPausePressed() {
        dateControl.selectedSegmentIndex = dateControl.selectedSegmentIndex == 0 ? 1 : 0
        loadHints()
    }
    #endif

    @objc private func refreshPulled() {
        loadHints(useCache: false)
    }

    // MARK: - Loading

    private func cacheKey(_ source: any HintSource, _ date: PuzzleDate) -> String {
        "\(source.name)|\(date)"
    }

    /// Fetches the day's board, and (only while a color tab is selected) every hint source at once.
    /// Each row appears as its source answers, so one slow site doesn't hold up the others.
    /// On the Game tab nothing but the board is requested. Switching colors never refetches.
    private func loadHints(useCache: Bool = true) {
        let date = PuzzleDate(date: selectedDate)

        loadTask?.cancel()
        loadedDate = date
        failures = [:]

        if !useCache {
            sources.forEach { cache[cacheKey($0, date)] = nil }
        }
        let wantsHints = selectedColor != nil
        let toFetch = wantsHints ? sources.filter { cache[cacheKey($0, date)] == nil } : []
        pending = Set(toFetch.map(\.name))
        if wantsHints { hintsRequested.insert(date.description) }
        render()

        // One board request is shared by every source (it's how answer lists are recognized) and
        // also feeds the ANSWERS row. A board already fetched for this day is reused.
        let fetcher = Fetcher()
        let boardKey = date.description
        let board: Task<Board?, Never>
        if let known = boards[boardKey] {
            board = Task { known }
        } else if let inFlight = boardTasks[boardKey] {
            board = inFlight
        } else {
            board = fetcher.boardTask(for: date)
            boardTasks[boardKey] = board
            Task { [weak self] in
                let fetched = await board.value
                guard let self else { return }
                boardTasks[boardKey] = nil
                if let fetched { boards[boardKey] = fetched }
                render()
            }
        }

        guard !toFetch.isEmpty else {
            endRefreshing()
            spinner.stopAnimating()
            return
        }

        // The refresh control is its own progress indicator while it's pulled down.
        if !isRefreshing {
            spinner.startAnimating()
        }

        loadTask = Task { [weak self] in
            await withTaskGroup(of: (String, Result<[Hint], HintError>).self) { group in
                for source in toFetch {
                    group.addTask { (source.name, await fetcher.fetch(source, for: date, board: board)) }
                }
                for await (name, result) in group {
                    guard !Task.isCancelled, let controller = self else { return }
                    controller.finished(sourceNamed: name, result: result, date: date)
                }
            }
        }
    }

    /// Records one source's result, redraws the rows, and wraps up once every source has answered.
    private func finished(sourceNamed name: String, result: Result<[Hint], HintError>, date: PuzzleDate) {
        pending.remove(name)
        switch result {
        case .success(let hints):
            if let source = sources.first(where: { $0.name == name }) {
                cache[cacheKey(source, date)] = hints
            }
        case .failure(let error):
            failures[name] = error
        }
        render()
        if pending.isEmpty {
            spinner.stopAnimating()
            endRefreshing()
            announceResult()
        }
    }

    private var isRefreshing: Bool {
        #if os(tvOS)
        false
        #else
        refreshControl.isRefreshing
        #endif
    }

    private func endRefreshing() {
        #if !os(tvOS)
        refreshControl.endRefreshing()
        #endif
    }

    // MARK: - Display

    /// Rebuilds the rows for the selected color: one card per source that has a hint for it.
    private func render() {
        cardsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        clearAllButton.isHidden = selectedColor != nil

        startContainer.isHidden = true
        scrollView.isHidden = false

        // Game tab: just the 16 words, in the NYT's starting layout. No hints, no groups.
        guard let selectedColor else {
            if let words = boards[loadedDate.description]?.startingOrder, words.count == 16 {
                showStartBoard(words: words)
                show(status: nil)
                return
            }
            // No board yet: the scroll view carries the spinner or the "not available" message.
            startContainer.isHidden = true
            scrollView.isHidden = false
            if boardTasks[loadedDate.description] != nil {
                show(status: "Loading the board…")
            } else {
                show(status: "The board for \(loadedDate) isn't available yet.")
            }
            return
        }

        var anyLoaded = false
        for source in sources {
            if let hints = cache[cacheKey(source, loadedDate)] {
                anyLoaded = true
                if let hint = hints.first(where: { $0.color == selectedColor }) {
                    let revealKey = "\(cacheKey(source, loadedDate))|\(hint.color.rawValue)"
                    cardsStack.addArrangedSubview(HintCardView(
                        sourceName: source.name,
                        hint: hint,
                        isRevealed: revealed.contains(revealKey),
                        onReveal: { [weak self] in
                            self?.revealed.insert(revealKey)
                            self?.render()
                        }))
                }
            } else if let error = failures[source.name] {
                cardsStack.addArrangedSubview(failureRow(source: source, error: error))
            }
        }

        // The ANSWERS row goes last. It stays hidden until the reader asks and then confirms.
        if let group = boards[loadedDate.description]?.groups[selectedColor] {
            let answersKey = "\(loadedDate)|\(selectedColor.rawValue)"
            let color = selectedColor
            cardsStack.addArrangedSubview(HintCardView(
                color: color,
                answers: "\(group.title)\n\(group.words.joined(separator: ", "))",
                isRevealed: revealedAnswers.contains(answersKey),
                onReveal: { [weak self] in self?.confirmShowAnswers(for: color, key: answersKey) }))
        }

        // With nothing to show, one status message beats a stack of identical failure rows.
        if pending.isEmpty, !anyLoaded, let error = sources.compactMap({ failures[$0.name] }).first {
            cardsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            let message = "Hints unavailable for \(loadedDate).\n\(error.userMessage)"
            show(status: message)
            UIAccessibility.post(notification: .announcement, argument: message)
        } else {
            show(status: nil)
        }
    }

    /// Showing answers needs a second, deliberate step: the button only opens this confirmation.
    /// "Cancel" is the default action, so a stray tap or Return key can't reveal anything.
    private func confirmShowAnswers(for color: HintColor, key: String) {
        let alert = UIAlertController(
            title: "Show the \(color.label.lowercased()) answers?",
            message: "This spoils the \(color.label.lowercased()) group for \(loadedDate). You can't undo it until the app is reopened.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Keep hidden", style: .cancel))
        alert.addAction(UIAlertAction(title: "Show answers", style: .destructive) { [weak self] _ in
            self?.revealedAnswers.insert(key)
            self?.render()
        })
        present(alert, animated: true)
    }

    private func announceResult() {
        let anyLoaded = sources.contains { cache[cacheKey($0, loadedDate)] != nil }
        if anyLoaded {
            UIAccessibility.post(notification: .announcement, argument: "Hints loaded")
        }
    }

    /// A quiet one-line row for a source that failed while others succeeded.
    private func failureRow(source: any HintSource, error: HintError) -> UILabel {
        let label = UILabel()
        label.text = "\(source.name): \(error.userMessage)"
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func show(status: String?) {
        statusLabel.text = status
        statusLabel.isHidden = status == nil
    }
}

private extension UIFont {
    /// The tab title font, scaled with Dynamic Type.
    static func scaledTabFont(bold: Bool) -> UIFont {
        UIFontMetrics(forTextStyle: .headline).scaledFont(
            for: .systemFont(ofSize: 17, weight: bold ? .heavy : .semibold))
    }
}

private extension HintError {
    /// How to retry depends on the platform: tvOS has no pull-to-refresh.
    static var retry: String {
        #if os(tvOS)
        "press Play/Pause to switch days, or relaunch, to try again"
        #else
        "pull down to try again"
        #endif
    }

    static var retryCapitalized: String { retry.prefix(1).uppercased() + retry.dropFirst() }

    /// Plain-language text for the status label. The technical `description` stays for the command-line tool.
    var userMessage: String {
        switch self {
        case .network:
            "Couldn't reach the site. Check your connection, then \(Self.retry)."
        case .badStatus(404):
            "No hints have been posted for this date yet. \(Self.retryCapitalized)."
        case .badStatus:
            "The site had a problem. \(Self.retryCapitalized) later."
        case .answersDetected:
            "This page looked like it gave away the answers, so no hints are shown."
        case .parse, .invalidDate:
            "Couldn't read the hints from this page. The site may have changed its layout."
        }
    }
}
