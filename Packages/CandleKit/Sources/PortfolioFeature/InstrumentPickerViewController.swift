import UIKit
import Combine
import CoreKit
import Networking
import DesignSystem
import MarketData

/// Picks an instrument for a new position: catalog list with instant local filtering.
@MainActor
public final class InstrumentPickerViewModel {
    @Published public private(set) var items: [MarketItem] = []
    @Published public private(set) var error: String?
    @Published public var filter = ""

    private let repository: MarketRepository
    private var all: [MarketItem] = []
    private var cancellables = Set<AnyCancellable>()

    public init(repository: MarketRepository) {
        self.repository = repository
        $filter
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .removeDuplicates()
            .sink { [weak self] text in self?.apply(text) }
            .store(in: &cancellables)
    }

    public func load() async {
        if let cached = await repository.cachedShares() { setAll(cached.value) }
        do {
            setAll(try await repository.shares().value)
            error = nil
        } catch {
            if all.isEmpty { self.error = NetworkError.from(error).userMessage }
        }
    }

    private func setAll(_ items: [MarketItem]) {
        all = items.sorted { $0.instrument.shortName.localizedStandardCompare($1.instrument.shortName) == .orderedAscending }
        apply(filter.trimmingCharacters(in: .whitespaces).lowercased())
    }

    private func apply(_ text: String) {
        items = text.isEmpty ? all : all.filter {
            let instrument = $0.instrument
            return [instrument.secid, instrument.shortName, instrument.fullName].contains { $0.lowercased().contains(text) }
        }
    }
}

public final class InstrumentPickerViewController: UIViewController, UISearchResultsUpdating {
    public var onPick: ((MarketItem) -> Void)?

    private let viewModel: InstrumentPickerViewModel
    private var cancellables = Set<AnyCancellable>()
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!
    private var lookup: [String: MarketItem] = [:]
    private let stateView = StateView()

    public init(viewModel: InstrumentPickerViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
        title = "Выберите бумагу"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override public func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = "Тикер или название"
        search.searchBar.searchTextField.accessibilityIdentifier = "picker.search"
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false

        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.itemSeparatorHandler = { _, separator in
            var separator = separator
            separator.bottomSeparatorInsets.leading = 68
            return separator
        }
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
        collectionView.delegate = self
        collectionView.keyboardDismissMode = .onDrag
        collectionView.accessibilityIdentifier = "picker.list"
        view.addSubview(collectionView)
        collectionView.pinEdges()

        let registration = UICollectionView.CellRegistration<InstrumentCell, String> { [weak self] cell, _, secid in
            guard let item = self?.lookup[secid] else { return }
            cell.configure(
                name: item.instrument.shortName, secid: item.instrument.secid, price: item.quote.price,
                decimals: item.instrument.decimals, changePercent: item.quote.effectiveChangePercent, animateChanges: false
            )
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, secid in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: secid)
        }

        stateView.configure(.loading)
        collectionView.backgroundView = stateView
        viewModel.$items
            .sink { [weak self] items in self?.render(items) }
            .store(in: &cancellables)
        viewModel.$error
            .compactMap { $0 }
            .sink { [weak self] message in
                self?.stateView.configure(.error(title: "Список бумаг недоступен", message: message)) {
                    Task { await self?.viewModel.load() }
                }
                self?.collectionView.backgroundView = self?.stateView
            }
            .store(in: &cancellables)
        Task { await viewModel.load() }
    }

    override public func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // Set here, not in viewDidLoad: UIKit resets the edge style when the scroll view is attached to the navigation bar.
        collectionView.useHardTopEdgeEffect()
    }

    public func updateSearchResults(for searchController: UISearchController) {
        viewModel.filter = searchController.searchBar.text ?? ""
    }

    private func render(_ items: [MarketItem]) {
        lookup = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(items.map(\.id))
        dataSource.apply(snapshot, animatingDifferences: false)
        if !items.isEmpty {
            collectionView.backgroundView = nil
        } else if !viewModel.filter.isEmpty {
            stateView.configure(.empty(title: "Ничего не нашлось", message: "Попробуйте тикер, например SBER", symbol: "magnifyingglass"))
            collectionView.backgroundView = stateView
        }
    }
}

extension InstrumentPickerViewController: UICollectionViewDelegate {
    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let secid = dataSource.itemIdentifier(for: indexPath), let item = lookup[secid] else { return }
        onPick?(item)
    }
}
