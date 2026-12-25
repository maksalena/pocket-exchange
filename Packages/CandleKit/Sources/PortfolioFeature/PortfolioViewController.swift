import UIKit
import Combine
import CoreKit
import DesignSystem

/// "Портфель": summary with allocation + positions valued at live prices.
public final class PortfolioViewController: UIViewController {
    private enum Section: Hashable { case summary, positions }
    private enum Item: Hashable {
        case summary
        case position(UUID)
    }

    private let viewModel: PortfolioViewModel
    private var cancellables = Set<AnyCancellable>()
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private let stateView = StateView()
    private var rendered = PortfolioViewState()
    private var valuations: [UUID: PositionValuation] = [:]

    public init(viewModel: PortfolioViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
        title = "Портфель"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override public func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        let add = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in self?.viewModel.add() })
        add.accessibilityIdentifier = "portfolio.add"
        add.accessibilityLabel = "Добавить позицию"
        navigationItem.rightBarButtonItem = add
        configureCollectionView()
        configureDataSource()
        viewModel.$state
            .sink { [weak self] in self?.render($0) }
            .store(in: &cancellables)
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
    }

    private func configureCollectionView() {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            let section = self?.dataSource?.sectionIdentifier(for: index) ?? .positions
            var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
            configuration.backgroundColor = Theme.Color.background
            if section == .summary {
                configuration.showsSeparators = false
            } else {
                configuration.headerMode = .supplementary
                configuration.trailingSwipeActionsConfigurationProvider = { indexPath in self?.swipeActions(at: indexPath) }
            }
            return NSCollectionLayoutSection.listWithScrollingHeader(using: configuration, layoutEnvironment: environment)
        }
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = Theme.Color.background
        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "portfolio.list"
        view.addSubview(collectionView)
        collectionView.pinEdges()
        setContentScrollView(collectionView)
    }

    private func configureDataSource() {
        let summaryRegistration = UICollectionView.CellRegistration<PortfolioSummaryCell, Item> { [weak self] cell, _, _ in
            guard let self else { return }
            let caption: String = switch rendered.freshness {
            case .cached(let savedAt): "Стоимость портфеля · офлайн, цены от \(Format.timestamp(savedAt))"
            default: rendered.isPricing ? "Стоимость портфеля · обновляем цены…" : "Стоимость портфеля"
            }
            cell.configure(rendered.summary, caption: caption)
        }
        let positionRegistration = UICollectionView.CellRegistration<PositionCell, UUID> { [weak self] cell, _, id in
            guard let self, let valuation = valuations[id] else { return }
            cell.configure(valuation, decimals: viewModel.decimals(for: valuation.position.secid))
        }
        let headerRegistration = UICollectionView.SupplementaryRegistration<SectionHeaderView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, _ in
            header.configure(title: "Позиции", caption: self.map { "\($0.rendered.summary.positions.count) · смахните влево, чтобы изменить" })
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            switch item {
            case .summary:
                collectionView.dequeueConfiguredReusableCell(using: summaryRegistration, for: indexPath, item: item)
            case .position(let id):
                collectionView.dequeueConfiguredReusableCell(using: positionRegistration, for: indexPath, item: id)
            }
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
    }

    private func render(_ state: PortfolioViewState) {
        let previous = valuations
        rendered = state
        valuations = Dictionary(state.summary.positions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        switch state.phase {
        case .empty:
            stateView.configure(.empty(
                title: "Портфель пуст",
                message: "Нажмите «+», чтобы добавить первую покупку, или кнопку «Добавить в портфель» на экране бумаги. "
                    + "Это демо-портфель: деньги не списываются",
                symbol: "briefcase"
            ))
            collectionView.backgroundView = stateView
        case .content:
            collectionView.backgroundView = nil
            snapshot.appendSections([.summary, .positions])
            snapshot.appendItems([.summary], toSection: .summary)
            snapshot.appendItems(state.summary.positions.map { .position($0.id) }, toSection: .positions)
            snapshot.reconfigureItems([.summary])
            let changed = state.summary.positions.filter { valuation in
                guard let old = previous[valuation.id] else { return false }
                return old != valuation
            }
            snapshot.reconfigureItems(changed.map { .position($0.id) })
            if previous.count != valuations.count { snapshot.reloadSections([.positions]) }
        }
        dataSource.apply(snapshot, animatingDifferences: view.window != nil)

        if let message = state.transientError {
            showToast(message)
            viewModel.dismissTransientError()
        }
    }

    private func swipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard case .position(let id) = dataSource.itemIdentifier(for: indexPath) else { return nil }
        let delete = UIContextualAction(style: .destructive, title: "Удалить") { [weak self] _, _, done in
            Haptics.light()
            self?.viewModel.remove(id: id)
            done(true)
        }
        delete.image = UIImage(systemName: "trash")
        let edit = UIContextualAction(style: .normal, title: "Изменить") { [weak self] _, _, done in
            self?.viewModel.edit(id: id)
            done(true)
        }
        edit.image = UIImage(systemName: "pencil")
        edit.backgroundColor = Theme.Color.accent
        return UISwipeActionsConfiguration(actions: [delete, edit])
    }
}

extension PortfolioViewController: UICollectionViewDelegate {
    public func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        if case .position = dataSource.itemIdentifier(for: indexPath) { return true }
        return false
    }

    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard case .position(let id) = dataSource.itemIdentifier(for: indexPath) else { return }
        viewModel.open(id: id)
    }
}
