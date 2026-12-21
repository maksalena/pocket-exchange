import UIKit
import CoreKit
import DesignSystem
import PortfolioFeature

/// "Портфель" tab: positions → instrument details; add/edit forms are bottom cards.
@MainActor
final class PortfolioCoordinator: TabCoordinator {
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
        let viewModel = PortfolioViewModel(
            repository: dependencies.repository,
            portfolio: dependencies.portfolio,
            networkStatus: dependencies.networkStatus,
            refreshInterval: { TimeInterval(settings.refreshInterval) }
        )
        viewModel.onAddPosition = { [weak self] in self?.showPicker() }
        viewModel.onEditPosition = { [weak self] position in
            guard let self else { return }
            presentForm(.edit(position), from: navigationController)
        }
        viewModel.onOpenInstrument = { [weak self] instrument in
            guard let self else { return }
            detailRouter.showDetail(for: instrument, in: navigationController)
        }
        navigationController.navigationBar.prefersLargeTitles = true
        navigationController.tabBarItem = UITabBarItem(title: "Портфель", image: UIImage(systemName: "briefcase"), tag: 2)
        navigationController.setViewControllers([PortfolioViewController(viewModel: viewModel)], animated: false)
    }

    /// Form card for a new or existing position; reused by the instrument screen.
    func presentForm(_ mode: PositionFormViewModel.Mode, from presenter: UIViewController) {
        let viewModel = PositionFormViewModel(mode: mode, portfolio: dependencies.portfolio)
        let form = PositionFormViewController(viewModel: viewModel)
        viewModel.onFinish = { [weak form] in
            guard let form else { return }
            let host = form.presentingViewController
            form.dismiss(animated: true) {
                if case .add = mode { host?.showToast("Позиция сохранена", symbol: "checkmark.circle.fill") }
            }
        }
        CardTransitioningDelegate.present(form, from: presenter)
    }

    private func showPicker() {
        let picker = InstrumentPickerViewController(viewModel: InstrumentPickerViewModel(repository: dependencies.repository))
        let navigation = UINavigationController(rootViewController: picker)
        picker.onPick = { [weak self, weak navigation] item in
            guard let self, let navigation else { return }
            navigation.dismiss(animated: true) {
                self.presentForm(.add(item.instrument, suggestedPrice: item.quote.price), from: self.navigationController)
            }
        }
        navigationController.present(navigation, animated: true)
    }
}
