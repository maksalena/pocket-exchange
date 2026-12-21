import UIKit
import CoreKit
import CatalogFeature

/// "Рынок" tab: catalog → instrument details.
@MainActor
final class MarketCoordinator: TabCoordinator {
    var children: [Coordinator] = []
    let navigationController = UINavigationController()

    private let dependencies: AppDependencies
    private let detailRouter: DetailRouter

    init(dependencies: AppDependencies, detailRouter: DetailRouter) {
        self.dependencies = dependencies
        self.detailRouter = detailRouter
    }

    func start() {
        let settings = dependencies.settings
        let viewModel = CatalogViewModel(
            repository: dependencies.repository,
            favorites: dependencies.favorites,
            networkStatus: dependencies.networkStatus,
            refreshInterval: { TimeInterval(settings.refreshInterval) }
        )
        viewModel.onOpenInstrument = { [weak self] instrument in
            guard let self else { return }
            detailRouter.showDetail(for: instrument, in: navigationController)
        }
        let controller = CatalogViewController(viewModel: viewModel)

        let searchViewModel = SearchViewModel(repository: dependencies.repository)
        searchViewModel.onOpenInstrument = { [weak self] instrument in
            guard let self else { return }
            detailRouter.showDetail(for: instrument, in: navigationController)
        }
        let results = SearchResultsViewController(viewModel: searchViewModel)
        let searchController = UISearchController(searchResultsController: results)
        searchController.searchResultsUpdater = results
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "Тикер или название"
        searchController.searchBar.searchTextField.accessibilityIdentifier = "catalog.search"
        controller.searchController = searchController
        controller.definesPresentationContext = true
        navigationController.navigationBar.prefersLargeTitles = true
        navigationController.tabBarItem = UITabBarItem(title: "Рынок", image: UIImage(systemName: "chart.line.uptrend.xyaxis"), tag: 0)
        navigationController.setViewControllers([controller], animated: false)
    }
}
