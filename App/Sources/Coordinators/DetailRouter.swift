import UIKit
import CoreKit
import DetailFeature

/// Builds the instrument details screen; shared by every tab so features never import each other.
@MainActor
final class DetailRouter {
    private let dependencies: AppDependencies
    /// Set by the app coordinator: opens the "add position" form.
    var onAddToPortfolio: ((Instrument, Double?, UIViewController) -> Void)?

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    func showDetail(for instrument: Instrument, in navigationController: UINavigationController) {
        let settings = dependencies.settings
        let viewModel = DetailViewModel(
            instrument: instrument,
            repository: dependencies.repository,
            favorites: dependencies.favorites,
            portfolio: dependencies.portfolio,
            networkStatus: dependencies.networkStatus,
            refreshInterval: { TimeInterval(settings.refreshInterval) }
        )
        let controller = DetailViewController(viewModel: viewModel)
        viewModel.onAddToPortfolio = { [weak self, weak controller] instrument, price in
            guard let controller else { return }
            self?.onAddToPortfolio?(instrument, price, controller)
        }
        navigationController.pushViewController(controller, animated: true)
    }
}
