import UIKit
import Combine
import CoreKit
import DesignSystem

/// Results list for the catalog's search controller. Loads more pages as the user scrolls.
public final class SearchResultsViewController: UIViewController, UISearchResultsUpdating {
    private enum Section: Hashable { case main }
    private enum Item: Hashable {
        case hit(String)
        case loadingMore
    }

    private let viewModel: SearchViewModel
    private var cancellables = Set<AnyCancellable>()
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private let stateView = StateView()
    private var hits: [String: SearchHit] = [:]

    public init(viewModel: SearchViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.backgroundColor = Theme.Color.background
        configuration.itemSeparatorHandler = { _, separator in
            var separator = separator
            separator.bottomSeparatorInsets.leading = 68
            return separator
        }
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
        collectionView.backgroundColor = Theme.Color.background
        collectionView.keyboardDismissMode = .onDrag
        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "search.list"
        view.addSubview(collectionView)
        collectionView.pinEdges()

        let hitRegistration = UICollectionView.CellRegistration<InstrumentCell, String> { [weak self] cell, _, id in
            guard let hit = self?.hits[id] else { return }
            cell.configure(name: hit.shortName, secid: hit.secid, subtitle: hit.fullName)
        }
        let loadingRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { cell, _, _ in
            var content = UIListContentConfiguration.cell()
            content.text = "Загружаем ещё…"
            content.textProperties.color = Theme.Color.textSecondary
            content.textProperties.alignment = .center
            cell.contentConfiguration = content
            cell.accessibilityIdentifier = "search.loadingMore"
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            switch item {
            case .hit(let id):
                collectionView.dequeueConfiguredReusableCell(using: hitRegistration, for: indexPath, item: id)
            case .loadingMore:
                collectionView.dequeueConfiguredReusableCell(using: loadingRegistration, for: indexPath, item: item)
            }
        }
        viewModel.$state
            .sink { [weak self] in self?.render($0) }
            .store(in: &cancellables)
    }

    public func updateSearchResults(for searchController: UISearchController) {
        // Show the hint as soon as the field is focused, not only after the first character.
        searchController.showsSearchResultsController = searchController.isActive
        viewModel.query = searchController.searchBar.text ?? ""
    }

    private func render(_ state: SearchViewState) {
        hits = Dictionary(state.hits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.main])
        switch state.phase {
        case .idle:
            stateView.configure(.empty(title: "Поиск по бирже", message: "Введите тикер или название — например, «газ» или SBER", symbol: "magnifyingglass"))
            collectionView.backgroundView = stateView
        case .loading:
            stateView.configure(.loading)
            collectionView.backgroundView = stateView
        case .empty:
            stateView.configure(.empty(title: "Ничего не нашлось", message: "По запросу «\(state.query)» нет торгуемых бумаг", symbol: "questionmark.circle"))
            collectionView.backgroundView = stateView
        case .error(let message):
            stateView.configure(.error(title: "Поиск не удался", message: message)) { [weak self] in self?.viewModel.retry() }
            collectionView.backgroundView = stateView
        case .results:
            collectionView.backgroundView = nil
            snapshot.appendItems(state.hits.map { .hit($0.id) })
            if state.hasMore { snapshot.appendItems([.loadingMore]) }
        }
        dataSource.apply(snapshot, animatingDifferences: false)
    }
}

extension SearchResultsViewController: UICollectionViewDelegate {
    public func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        let count = dataSource.snapshot().numberOfItems
        if indexPath.item >= count - 5 { viewModel.loadNextPage() }
    }

    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard case .hit(let id) = dataSource.itemIdentifier(for: indexPath) else { return }
        viewModel.select(id: id)
    }

    public func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        if case .hit = dataSource.itemIdentifier(for: indexPath) { return true }
        return false
    }
}
