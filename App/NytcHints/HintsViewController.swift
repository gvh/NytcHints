import NytcHintsCore
import UIKit

/// Pick a color tab and a date; shows that color's hint from each source, one row per source.
final class HintsViewController: UIViewController {
    private let tabsStack = UIStackView()
    private var tabButtons: [HintColor: UIButton] = [:]
    private var selectedColor = HintColor.yellow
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
    private let cardsStack = UIStackView()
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
        [tabsStack, dateRow, cardsStack, statusLabel, spinner].forEach(content.addArrangedSubview)
        content.axis = .vertical
        content.spacing = 24
        content.isLayoutMarginsRelativeArrangement = true
        content.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = true
        #if !os(tvOS)
        refreshControl.addTarget(self, action: #selector(refreshPulled), for: .valueChanged)
        scrollView.refreshControl = refreshControl
        #endif
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(content)
        view.addSubview(scrollView)

        // The content is exactly as wide as the scroll view, so it scrolls vertically only.
        // Readable-width insets are applied as layout margins in viewDidLayoutSubviews.
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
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

    /// Four equal-width tabs, each filled with its group's color. The selected tab gets a heavy outline and bold title.
    private func configureTabs() {
        tabsStack.axis = .horizontal
        tabsStack.distribution = .fillEqually
        tabsStack.spacing = 8
        tabsStack.accessibilityIdentifier = "colorTabs"

        for color in HintColor.allCases {
            var configuration = UIButton.Configuration.filled()
            configuration.baseBackgroundColor = color.fillColor
            configuration.baseForegroundColor = .black
            configuration.cornerStyle = .large
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 4, bottom: 14, trailing: 4)
            configuration.titleLineBreakMode = .byTruncatingTail

            let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
                self?.select(color)
            })
            button.configurationUpdateHandler = { button in
                var configuration = button.configuration
                configuration?.attributedTitle = AttributedString(color.label, attributes: AttributeContainer([
                    .font: UIFont.scaledTabFont(bold: button.isSelected),
                    .foregroundColor: UIColor.black,
                ]))
                configuration?.background.strokeColor = .label
                configuration?.background.strokeWidth = button.isSelected ? 4 : 0
                button.configuration = configuration
            }
            button.accessibilityLabel = color.label
            button.accessibilityIdentifier = "tab-\(color.rawValue)"
            tabButtons[color] = button
            tabsStack.addArrangedSubview(button)
        }
        tabButtons[selectedColor]?.isSelected = true
    }

    private func select(_ color: HintColor) {
        guard color != selectedColor else { return }
        tabButtons[selectedColor]?.isSelected = false
        selectedColor = color
        tabButtons[color]?.isSelected = true
        render()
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

    /// Fetches every source for the selected day at once. Each row appears as its source answers,
    /// so one slow site doesn't hold up the others. Switching colors never refetches.
    private func loadHints(useCache: Bool = true) {
        let date = PuzzleDate(date: selectedDate)

        loadTask?.cancel()
        loadedDate = date
        failures = [:]

        if !useCache {
            sources.forEach { cache[cacheKey($0, date)] = nil }
        }
        let toFetch = sources.filter { cache[cacheKey($0, date)] == nil }
        pending = Set(toFetch.map(\.name))
        render()

        guard !toFetch.isEmpty else {
            endRefreshing()
            spinner.stopAnimating()
            return
        }

        // The refresh control is its own progress indicator while it's pulled down.
        if !isRefreshing {
            spinner.startAnimating()
        }

        // One board-word request is shared by every source; it's how answer lists are recognized.
        let fetcher = Fetcher()
        let board = fetcher.boardWordsTask(for: date)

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
