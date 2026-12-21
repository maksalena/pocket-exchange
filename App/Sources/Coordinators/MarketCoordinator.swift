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
        let viewModel = CatalogViewModel(repository: dependencies.repository)
        viewModel.onOpenInstrument = { [weak self] instrument in
            guard let self else { return }
            detailRouter.showDetail(for: instrument, in: navigationController)
        }
        let controller = CatalogViewController(viewModel: viewModel)
        navigationController.navigationBar.prefersLargeTitles = true
        navigationController.tabBarItem = UITabBarItem(title: "Рынок", image: UIImage(systemName: "chart.line.uptrend.xyaxis"), tag: 0)
        navigationController.setViewControllers([controller], animated: false)
    }
}
