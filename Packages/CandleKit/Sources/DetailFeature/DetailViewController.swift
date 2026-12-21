import UIKit
import Combine
import CoreKit
import DesignSystem
import ChartKit

/// Instrument screen: live price, interactive chart, period selector, key stats, favorite and portfolio actions.
public final class DetailViewController: UIViewController {
    private let viewModel: DetailViewModel
    private var cancellables = Set<AnyCancellable>()
    private var rendered: DetailViewState?

    private let scrollView = UIScrollView()
    private let nameLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let priceLabel = UILabel()
    private let changeLabel = UILabel()
    private let chart = CandleChartView()
    private let chartSpinner = UIActivityIndicatorView(style: .medium)
    private let chartError = StateView()
    private let rangeControl = UISegmentedControl(items: ChartRange.allCases.map(\.title))
    private let styleButton = UIButton(type: .system)
    private let periodLabel = UILabel()
    private let statsGrid = StatsGridView()
    private let holdingLabel = UILabel()
    private let addButton = UIButton(configuration: .filled())
    private var inspecting = false
    private lazy var favoriteButton: UIBarButtonItem = {
        let button = UIBarButtonItem(image: UIImage(systemName: "star"), primaryAction: UIAction { [weak self] _ in
            Haptics.success()
            self?.viewModel.toggleFavorite()
        })
        button.accessibilityIdentifier = "detail.favorite"
        return button
    }()

    public init(viewModel: DetailViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override public func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        navigationItem.rightBarButtonItem = favoriteButton
        buildLayout()
        bind()
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel.onAppear()
    }

    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        viewModel.onDisappear()
    }

    // MARK: Layout

    private func buildLayout() {
        view.addSubview(scrollView)
        scrollView.pinEdges()
        scrollView.alwaysBounceVertical = true
        scrollView.accessibilityIdentifier = "detail.scroll"

        nameLabel.font = Theme.Font.scaled(Theme.Font.title, style: .title2)
        nameLabel.numberOfLines = 0
        nameLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.font = Theme.Font.footnote
        subtitleLabel.textColor = Theme.Color.textSecondary
        priceLabel.font = Theme.Font.largePrice
        priceLabel.accessibilityIdentifier = "detail.price"
        changeLabel.font = Theme.Font.subheadlineNumber

        chart.heightAnchor.constraint(equalToConstant: 280).isActive = true
        chart.onInspect = { [weak self] candle in self?.inspect(candle) }
        chartSpinner.hidesWhenStopped = true
        chart.addSubview(chartSpinner)
        chartSpinner.translatesAutoresizingMaskIntoConstraints = false
        chart.addSubview(chartError)
        chartError.pinEdges()
        chartError.isHidden = true
        NSLayoutConstraint.activate([
            chartSpinner.centerXAnchor.constraint(equalTo: chart.centerXAnchor),
            chartSpinner.centerYAnchor.constraint(equalTo: chart.centerYAnchor),
        ])

        rangeControl.selectedSegmentIndex = ChartRange.allCases.firstIndex(of: .month) ?? 2
        rangeControl.accessibilityIdentifier = "detail.range"
        rangeControl.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            Haptics.selection()
            viewModel.selectRange(ChartRange.allCases[rangeControl.selectedSegmentIndex])
        }, for: .valueChanged)

        styleButton.setImage(UIImage(systemName: "chart.bar.xaxis"), for: .normal)
        styleButton.accessibilityLabel = "Вид графика"
        styleButton.accessibilityIdentifier = "detail.chartStyle"
        styleButton.addAction(UIAction { [weak self] _ in self?.toggleChartStyle() }, for: .primaryActionTriggered)
        styleButton.setContentHuggingPriority(.required, for: .horizontal)
        let controls = UIStackView(arrangedSubviews: [rangeControl, styleButton])
        controls.spacing = Theme.Spacing.s

        periodLabel.font = Theme.Font.footnote
        periodLabel.accessibilityIdentifier = "detail.period"

        holdingLabel.font = Theme.Font.subheadline
        holdingLabel.textColor = Theme.Color.textSecondary
        holdingLabel.numberOfLines = 0
        holdingLabel.accessibilityIdentifier = "detail.holding"

        addButton.configuration?.title = "Добавить в портфель"
        addButton.configuration?.image = UIImage(systemName: "plus")
        addButton.configuration?.imagePadding = 8
        addButton.configuration?.cornerStyle = .large
        addButton.configuration?.buttonSize = .large
        addButton.accessibilityIdentifier = "detail.addToPortfolio"
        addButton.addAction(UIAction { [weak self] _ in self?.viewModel.addToPortfolio() }, for: .primaryActionTriggered)

        let header = UIStackView(arrangedSubviews: [nameLabel, subtitleLabel, priceLabel, changeLabel])
        header.axis = .vertical
        header.spacing = 4
        header.setCustomSpacing(Theme.Spacing.m, after: subtitleLabel)

        let content = UIStackView(arrangedSubviews: [header, chart, controls, periodLabel, statsGrid, holdingLabel, addButton])
        content.axis = .vertical
        content.spacing = Theme.Spacing.l
        content.setCustomSpacing(Theme.Spacing.s, after: chart)
        content.setCustomSpacing(Theme.Spacing.s, after: controls)
        content.setCustomSpacing(Theme.Spacing.xl, after: periodLabel)
        scrollView.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        let guide = scrollView.contentLayoutGuide
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: guide.topAnchor, constant: Theme.Spacing.s),
            content.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -Theme.Spacing.xl),
            content.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
            content.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -Theme.Spacing.l),
        ])
    }

    // MARK: Binding

    private func bind() {
        viewModel.$state
            .sink { [weak self] in self?.render($0) }
            .store(in: &cancellables)
    }

    private func render(_ state: DetailViewState) {
        let previous = rendered
        rendered = state
        let instrument = state.instrument
        title = instrument.secid
        nameLabel.text = instrument.shortName
        subtitleLabel.text = "\(instrument.secid) · \(instrument.board) · лот \(instrument.lotSize) шт."
        chart.decimals = instrument.decimals
        chart.showsTime = state.range == .day || state.range == .week

        if !inspecting { renderPrice(state) }
        if let previous, let old = previous.item?.quote.price, let new = state.item?.quote.price, old != new, !inspecting {
            priceLabel.flash(new > old ? Theme.Color.upSoft : Theme.Color.downSoft)
        }

        if previous?.isFavorite != state.isFavorite {
            favoriteButton.image = UIImage(systemName: state.isFavorite ? "star.fill" : "star")
            favoriteButton.accessibilityLabel = state.isFavorite ? "Убрать из избранного" : "Добавить в избранное"
        }

        switch state.chartPhase {
        case .loading:
            chartSpinner.startAnimating()
            chartError.isHidden = true
        case .content:
            chartSpinner.stopAnimating()
            chartError.isHidden = true
        case .error(let message):
            chartSpinner.stopAnimating()
            chartError.configure(.error(title: "График недоступен", message: message)) { [weak self] in self?.viewModel.retryChart() }
            chartError.isHidden = false
        }
        if previous?.candles != state.candles || previous == nil {
            let isNewSeries = previous?.range != state.range || previous?.candles.isEmpty ?? true
            chart.setCandles(state.candles, animated: isNewSeries)
        }

        if let change = state.periodChangePercent, state.chartPhase == .content {
            var text = "\(Format.percent(change)) \(state.periodTitle)"
            if case .cached(let savedAt) = state.chartFreshness {
                text += " · офлайн, данные от \(Format.timestamp(savedAt))"
            }
            periodLabel.text = text
            periodLabel.textColor = Theme.Color.change(change)
        } else {
            periodLabel.text = " "
        }

        statsGrid.configure(Self.stats(for: state))

        if let holding = state.holding {
            holdingLabel.isHidden = false
            let average = Format.money(holding.averagePrice, decimals: instrument.decimals)
            var text = "В портфеле: \(Format.quantity(holding.quantity)) шт. · средняя цена \(average)"
            if let price = state.item?.quote.price {
                let profit = (Decimal(price: price) - holding.averagePrice) * holding.quantity
                text += "\nРезультат: \(Format.signedMoney(profit))"
            }
            holdingLabel.text = text
            addButton.configuration?.title = "Докупить"
        } else {
            holdingLabel.isHidden = true
            addButton.configuration?.title = "Добавить в портфель"
        }

        if let message = state.transientError {
            showToast(message)
            viewModel.dismissTransientError()
        }
    }

    private func renderPrice(_ state: DetailViewState) {
        let quote = state.item?.quote
        priceLabel.text = Format.price(quote?.price, decimals: state.instrument.decimals)
        let percent = quote?.effectiveChangePercent
        if let change = quote?.change ?? quote.flatMap({ q in q.last.flatMap { last in q.previousClose.map { last - $0 } } }) {
            let sign = change > 0 ? "+" : (change < 0 ? "−" : "")
            changeLabel.text = "\(sign)\(Format.price(abs(change), decimals: state.instrument.decimals)) (\(Format.percent(percent))) сегодня"
        } else {
            changeLabel.text = quote == nil ? "Загрузка…" : Format.percent(percent)
        }
        changeLabel.textColor = Theme.Color.change(percent)
        priceLabel.accessibilityValue = changeLabel.text
    }

    /// While the crosshair is active, the header shows the inspected candle.
    private func inspect(_ candle: Candle?) {
        guard let state = rendered else { return }
        guard let candle else {
            inspecting = false
            renderPrice(state)
            return
        }
        inspecting = true
        priceLabel.text = Format.price(candle.close, decimals: state.instrument.decimals)
        let calendar = Calendar.moscow
        var style = Date.FormatStyle(locale: Locale(identifier: "ru_RU"), calendar: calendar, timeZone: calendar.timeZone).day().month(.wide)
        style = chart.showsTime ? style.hour().minute() : style.year()
        changeLabel.text = candle.begin.formatted(style)
        changeLabel.textColor = Theme.Color.textSecondary
    }

    private func toggleChartStyle() {
        Haptics.selection()
        chart.style = chart.style == .candles ? .line : .candles
        styleButton.setImage(UIImage(systemName: chart.style == .candles ? "chart.bar.xaxis" : "chart.xyaxis.line"), for: .normal)
    }

    static func stats(for state: DetailViewState) -> [(String, String)] {
        let quote = state.item?.quote
        let decimals = state.instrument.decimals
        return [
            ("Открытие", Format.price(quote?.open, decimals: decimals)),
            ("Пред. закрытие", Format.price(quote?.previousClose, decimals: decimals)),
            ("Максимум", Format.price(quote?.high, decimals: decimals)),
            ("Минимум", Format.price(quote?.low, decimals: decimals)),
            ("Объём, шт.", Format.integer(quote?.volume)),
            ("Оборот", Format.compactMoney(quote?.turnover)),
            ("Лот", "\(state.instrument.lotSize) шт."),
            ("Обновлено", quote?.updateTime.map { String($0.prefix(5)) } ?? "—"),
        ]
    }
}

/// Two-column grid of "title / value" pairs.
final class StatsGridView: UIView {
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.m
        addSubview(stack)
        stack.pinEdges()
        accessibilityIdentifier = "detail.stats"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ items: [(String, String)]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for pair in stride(from: 0, to: items.count, by: 2) {
            let row = UIStackView(arrangedSubviews: items[pair..<min(pair + 2, items.count)].map(Self.tile))
            row.distribution = .fillEqually
            row.spacing = Theme.Spacing.l
            stack.addArrangedSubview(row)
        }
    }

    private static func tile(_ item: (String, String)) -> UIView {
        let title = UILabel()
        title.text = item.0
        title.font = Theme.Font.caption
        title.textColor = Theme.Color.textSecondary
        let value = UILabel()
        value.text = item.1
        value.font = Theme.Font.subheadlineNumber
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.7
        let stack = UIStackView(arrangedSubviews: [title, value])
        stack.axis = .vertical
        stack.spacing = 2
        stack.isAccessibilityElement = true
        stack.accessibilityLabel = item.0
        stack.accessibilityValue = item.1
        return stack
    }
}
