import UIKit
import CoreKit
import WatchlistFeature

/// "Избранное" tab: watchlist → instrument details.
@MainActor
final class WatchlistCoordinator: TabCoordinator {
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
        let viewModel = WatchlistViewModel(
            repository: dependencies.repository,
            favorites: dependencies.favorites,
            networkStatus: dependencies.networkStatus,
            refreshInterval: { TimeInterval(settings.refreshInterval) }
        )
        viewModel.onOpenInstrument = { [weak self] instrument in
            guard let self else { return }
            detailRouter.showDetail(for: instrument, in: navigationController)
        }
        navigationController.navigationBar.prefersLargeTitles = true
        navigationController.tabBarItem = UITabBarItem(title: "Избранное", image: UIImage(systemName: "star"), tag: 1)
        navigationController.setViewControllers([WatchlistViewController(viewModel: viewModel)], animated: false)
    }
}
