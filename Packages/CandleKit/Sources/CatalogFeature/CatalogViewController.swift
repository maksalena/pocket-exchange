import UIKit
import Combine
import CoreKit
import DesignSystem
import Persistence

/// "Рынок": horizontal strip of indices + list of shares on a compositional layout with a diffable data source.
public final class CatalogViewController: UIViewController {
    enum Section: Hashable {
        case indices
        case shares
    }

    enum Item: Hashable {
        case index(String)
        case share(String)
        case skeleton(Int)
    }

    private let viewModel: CatalogViewModel
    private var cancellables = Set<AnyCancellable>()
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private var collectionView: UICollectionView!
    private let stateView = StateView()
    private let refreshControl = UIRefreshControl()
    private var rendered = CatalogViewState()
    private var indexLookup: [String: MarketIndex] = [:]
    private var itemLookup: [String: MarketItem] = [:]
    private weak var sharesHeader: SectionHeaderView?

    /// Optional search controller injected by the coordinator.
    public var searchController: UISearchController? {
        didSet { navigationItem.searchController = searchController }
    }

    public init(viewModel: CatalogViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
        title = "Рынок"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override public func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        configureCollectionView()
        configureDataSource()
        navigationItem.hidesSearchBarWhenScrolling = false
        updateSortMenu()
        bind()
    }

    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        viewModel.stopLive()
    }

    override public func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // Set here, not in viewDidLoad: UIKit resets the edge style when the scroll view is attached to the navigation bar.
        collectionView.useHardTopEdgeEffect()
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel.onAppear()
        viewModel.startLive()
        if let selected = collectionView.indexPathsForSelectedItems?.first {
            collectionView.deselectItem(at: selected, animated: animated)
        }
    }

    // MARK: Layout

    private func configureCollectionView() {
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
        collectionView.backgroundColor = Theme.Color.background
        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "catalog.list"
        collectionView.refreshControl = refreshControl
        refreshControl.addAction(UIAction { [weak self] _ in self?.pullToRefresh() }, for: .valueChanged)
        view.addSubview(collectionView)
        collectionView.pinEdges()
        setContentScrollView(collectionView)
    }

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] sectionIndex, environment in
            let section = self?.dataSource?.sectionIdentifier(for: sectionIndex) ?? .shares
            switch section {
            case .indices:
                let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .fractionalHeight(1)))
                let group = NSCollectionLayoutGroup.horizontal(
                    layoutSize: .init(widthDimension: .absolute(158), heightDimension: .estimated(86)),
                    subitems: [item]
                )
                let layoutSection = NSCollectionLayoutSection(group: group)
                layoutSection.orthogonalScrollingBehavior = .continuous
                layoutSection.interGroupSpacing = 10
                layoutSection.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16)
                return layoutSection
            case .shares:
                var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
                configuration.headerMode = .supplementary
                configuration.backgroundColor = Theme.Color.background
                configuration.separatorConfiguration.bottomSeparatorInsets = NSDirectionalEdgeInsets(top: 0, leading: 68, bottom: 0, trailing: 0)
                configuration.leadingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                    self?.favoriteSwipe(at: indexPath)
                }
                configuration.itemSeparatorHandler = { _, separator in
                    var separator = separator
                    separator.bottomSeparatorInsets.leading = 68
                    return separator
                }
                return NSCollectionLayoutSection.listWithScrollingHeader(using: configuration, layoutEnvironment: environment)
            }
        }
    }

    private func configureDataSource() {
        let indexRegistration = UICollectionView.CellRegistration<IndexCell, String> { [weak self] cell, _, secid in
            guard let index = self?.indexLookup[secid] else { return }
            cell.configure(index)
        }
        let shareRegistration = UICollectionView.CellRegistration<InstrumentCell, String> { [weak self] cell, _, secid in
            guard let item = self?.itemLookup[secid] else { return }
            cell.configure(
                name: item.instrument.shortName, secid: item.instrument.secid, price: item.quote.price,
                decimals: item.instrument.decimals, changePercent: item.quote.effectiveChangePercent
            )
            cell.accessories = []
        }
        let skeletonRegistration = UICollectionView.CellRegistration<SkeletonCell, Int> { _, _, _ in }
        let headerRegistration = UICollectionView.SupplementaryRegistration<SectionHeaderView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, _ in
            guard let self else { return }
            sharesHeader = header
            configureHeader(header)
        }

        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            switch item {
            case .index(let secid):
                collectionView.dequeueConfiguredReusableCell(using: indexRegistration, for: indexPath, item: secid)
            case .share(let secid):
                collectionView.dequeueConfiguredReusableCell(using: shareRegistration, for: indexPath, item: secid)
            case .skeleton(let number):
                collectionView.dequeueConfiguredReusableCell(using: skeletonRegistration, for: indexPath, item: number)
            }
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
    }

    // MARK: Binding

    private func bind() {
        viewModel.$state
            .sink { [weak self] state in self?.render(state) }
            .store(in: &cancellables)
    }

    private func render(_ state: CatalogViewState) {
        let previousItems = itemLookup
        let previousIndices = indexLookup
        let sortChanged = state.sort != rendered.sort
        rendered = state
        itemLookup = Dictionary(state.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        indexLookup = Dictionary(state.indices.map { ($0.secid, $0) }, uniquingKeysWith: { first, _ in first })
        if sortChanged { updateSortMenu() }

        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        switch state.phase {
        case .loading:
            snapshot.appendSections([.shares])
            snapshot.appendItems((0..<12).map(Item.skeleton), toSection: .shares)
            collectionView.backgroundView = nil
        case .error(let message):
            stateView.configure(.error(title: "Не удалось загрузить рынок", message: message)) { [weak self] in
                self?.viewModel.retry()
            }
            collectionView.backgroundView = stateView
        case .content:
            collectionView.backgroundView = nil
            if !state.indices.isEmpty {
                snapshot.appendSections([.indices])
                snapshot.appendItems(state.indices.map { Item.index($0.secid) }, toSection: .indices)
            }
            snapshot.appendSections([.shares])
            snapshot.appendItems(state.items.map { Item.share($0.id) }, toSection: .shares)

            let current = Set(snapshot.itemIdentifiers)
            let changedShares = state.items
                .filter { item in previousItems[item.id].map { $0 != item } ?? false }
                .map { Item.share($0.id) }
            let changedIndices = state.indices
                .filter { index in previousIndices[index.secid].map { $0 != index } ?? false }
                .map { Item.index($0.secid) }
            snapshot.reconfigureItems((changedShares + changedIndices).filter(current.contains))
        }
        let animate = view.window != nil && !sortChanged && state.phase == .content && rendered.items.count < 400
        dataSource.apply(snapshot, animatingDifferences: animate && previousItems.isEmpty == false) { [weak self] in
            self?.refreshHeader()
        }
        refreshHeader()
        if sortChanged, view.window != nil, !state.items.isEmpty {
            collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
        }
        if let message = state.transientError {
            showToast(message)
            viewModel.dismissTransientError()
        }
    }

    /// Updates the header text without reloading the whole section.
    private func refreshHeader() {
        if let sharesHeader { configureHeader(sharesHeader) }
    }

    private func configureHeader(_ header: SectionHeaderView) {
        let caption = rendered.phase == .content ? "\(rendered.items.count) бумаг · \(rendered.freshness.caption())" : "Загрузка…"
        header.configure(title: "Акции и фонды", caption: caption)
    }

    private func updateSortMenu() {
        let actions = CatalogSort.allCases.map { sort in
            UIAction(title: sort.title, image: UIImage(systemName: sort.symbol), state: sort == viewModel.state.sort ? .on : .off) { [weak self] _ in
                Haptics.selection()
                self?.viewModel.setSort(sort)
            }
        }
        let button = UIBarButtonItem(image: UIImage(systemName: "arrow.up.arrow.down"), menu: UIMenu(title: "Сортировка", children: actions))
        button.accessibilityLabel = "Сортировка"
        button.accessibilityIdentifier = "catalog.sort"
        navigationItem.rightBarButtonItem = button
    }

    private func favoriteSwipe(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard case .share(let secid) = dataSource.itemIdentifier(for: indexPath) else { return nil }
        let isFavorite = viewModel.isFavorite(secid: secid)
        let action = UIContextualAction(style: .normal, title: isFavorite ? "Убрать" : "В избранное") { [weak self] _, _, completion in
            let added = self?.viewModel.toggleFavorite(secid: secid) ?? false
            Haptics.success()
            self?.showToast(added ? "Добавлено в избранное" : "Убрано из избранного", symbol: added ? "star.fill" : "star.slash")
            completion(true)
        }
        action.image = UIImage(systemName: isFavorite ? "star.slash.fill" : "star.fill")
        action.backgroundColor = isFavorite ? Theme.Color.textSecondary : Theme.Color.accent
        return UISwipeActionsConfiguration(actions: [action])
    }

    private func pullToRefresh() {
        Task { [weak self] in
            await self?.viewModel.refresh()
            self?.refreshControl.endRefreshing()
        }
    }
}

extension CatalogViewController: UICollectionViewDelegate {
    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard case .share(let secid) = dataSource.itemIdentifier(for: indexPath) else {
            collectionView.deselectItem(at: indexPath, animated: true)
            return
        }
        viewModel.select(secid: secid)
    }

    public func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        if case .share = dataSource.itemIdentifier(for: indexPath) { return true }
        return false
    }
}
