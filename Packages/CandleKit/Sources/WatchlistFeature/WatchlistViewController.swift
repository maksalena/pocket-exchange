import UIKit
import Combine
import CoreKit
import DesignSystem

/// "Избранное": live-updating list with swipe-to-delete and drag-to-reorder in edit mode.
public final class WatchlistViewController: UIViewController {
    private enum Section: Hashable { case main }

    private let viewModel: WatchlistViewModel
    private var cancellables = Set<AnyCancellable>()
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, String>!
    private let stateView = StateView()
    private let refreshControl = UIRefreshControl()
    private var rows: [String: WatchlistRow] = [:]
    private var rendered = WatchlistViewState()
    private weak var header: SectionHeaderView?

    public init(viewModel: WatchlistViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
        title = "Избранное"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override public func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        configureCollectionView()
        configureDataSource()
        editButtonItem.accessibilityIdentifier = "watchlist.edit"
        bind()
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel.startLive()
        if let selected = collectionView.indexPathsForSelectedItems?.first {
            collectionView.deselectItem(at: selected, animated: animated)
        }
    }

    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        viewModel.stopLive()
        if isEditing { setEditing(false, animated: false) }
    }

    override public func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        collectionView.isEditing = editing
    }

    private func configureCollectionView() {
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.headerMode = .supplementary
        configuration.backgroundColor = Theme.Color.background
        configuration.itemSeparatorHandler = { _, separator in
            var separator = separator
            separator.bottomSeparatorInsets.leading = 68
            return separator
        }
        configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, let secid = dataSource.itemIdentifier(for: indexPath) else { return nil }
            let delete = UIContextualAction(style: .destructive, title: "Удалить") { [weak self] _, _, completion in
                Haptics.light()
                self?.viewModel.remove(secid: secid)
                completion(true)
            }
            delete.image = UIImage(systemName: "trash")
            return UISwipeActionsConfiguration(actions: [delete])
        }
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout { _, environment in
            .listWithScrollingHeader(using: configuration, layoutEnvironment: environment)
        })
        collectionView.backgroundColor = Theme.Color.background
        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "watchlist.list"
        collectionView.refreshControl = refreshControl
        refreshControl.addAction(UIAction { [weak self] _ in
            Task { [weak self] in
                await self?.viewModel.refresh()
                self?.refreshControl.endRefreshing()
            }
        }, for: .valueChanged)
        view.addSubview(collectionView)
        collectionView.pinEdges()
        setContentScrollView(collectionView)
    }

    private func configureDataSource() {
        let registration = UICollectionView.CellRegistration<InstrumentCell, String> { [weak self] cell, _, secid in
            guard let row = self?.rows[secid] else { return }
            if let item = row.item {
                cell.configure(
                    name: item.instrument.shortName, secid: item.instrument.secid, price: item.quote.price,
                    decimals: item.instrument.decimals, changePercent: item.quote.effectiveChangePercent
                )
            } else {
                cell.configure(name: row.favorite.shortName, secid: row.favorite.secid, subtitle: "загрузка…")
            }
            cell.accessories = [.reorder(displayed: .whenEditing), .delete(displayed: .whenEditing, actionHandler: { [weak self] in
                self?.viewModel.remove(secid: secid)
            })]
        }
        let headerRegistration = UICollectionView.SupplementaryRegistration<SectionHeaderView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, _ in
            self?.header = header
            self?.configureHeader()
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, secid in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: secid)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
        dataSource.reorderingHandlers.canReorderItem = { _ in true }
        dataSource.reorderingHandlers.didReorder = { [weak self] transaction in
            Haptics.selection()
            let order = transaction.finalSnapshot.itemIdentifiers
            // didReorder runs inside the data source's own apply. Updating the store synchronously
            // re-renders and applies a second snapshot underneath it (UIKit deadlock assertion),
            // so commit the new order after the current transaction finishes.
            DispatchQueue.main.async { self?.viewModel.reorder(order) }
        }
    }

    private func configureHeader() {
        guard let header else { return }
        let caption: String = switch rendered.freshness {
        case .some(let freshness): freshness.caption()
        case .none: rendered.isLoading ? "Загрузка котировок…" : "Котировки обновляются автоматически"
        }
        header.configure(title: nil, caption: caption)
    }

    private func bind() {
        viewModel.$state
            .sink { [weak self] state in self?.render(state) }
            .store(in: &cancellables)
    }

    private func render(_ state: WatchlistViewState) {
        let previous = rows
        rendered = state
        rows = Dictionary(state.rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        navigationItem.rightBarButtonItem = state.rows.isEmpty ? nil : editButtonItem
        if state.rows.isEmpty, isEditing { setEditing(false, animated: true) }

        switch state.phase {
        case .empty:
            stateView.configure(.empty(
                title: "Здесь будут ваши бумаги",
                message: "Нажмите на звёздочку на экране бумаги или смахните строку на экране «Рынок» вправо",
                symbol: "star"
            ))
            collectionView.backgroundView = stateView
        case .error(let message):
            stateView.configure(.error(title: "Не удалось обновить котировки", message: message)) { [weak self] in
                self?.viewModel.retry()
            }
            collectionView.backgroundView = stateView
        case .content:
            collectionView.backgroundView = nil
        }

        var snapshot = NSDiffableDataSourceSnapshot<Section, String>()
        if state.phase == .content {
            snapshot.appendSections([.main])
            snapshot.appendItems(state.rows.map(\.id))
            let changed = state.rows.filter { row in previous[row.id].map { $0 != row } ?? false }.map(\.id)
            snapshot.reconfigureItems(changed)
        }
        dataSource.apply(snapshot, animatingDifferences: view.window != nil)
        configureHeader()

        if let message = state.transientError {
            showToast(message)
            viewModel.dismissTransientError()
        }
    }
}

extension WatchlistViewController: UICollectionViewDelegate {
    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let secid = dataSource.itemIdentifier(for: indexPath) else { return }
        viewModel.select(secid: secid)
    }
}
