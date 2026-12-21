import UIKit
import CoreKit
import DesignSystem

/// Builds the instrument details screen; shared by every tab so features never import each other.
@MainActor
final class DetailRouter {
    private let dependencies: AppDependencies

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    func showDetail(for instrument: Instrument, in navigationController: UINavigationController) {
        let controller = UIViewController()
        controller.view.backgroundColor = Theme.Color.background
        controller.title = instrument.shortName
        controller.navigationItem.largeTitleDisplayMode = .never
        navigationController.pushViewController(controller, animated: true)
    }
}
