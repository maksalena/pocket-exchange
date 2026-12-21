import UIKit

/// Base navigation abstraction. Coordinators own navigation; view controllers only report user intent.
@MainActor
protocol Coordinator: AnyObject {
    var children: [Coordinator] { get set }
    func start()
}

extension Coordinator {
    func addChild(_ coordinator: Coordinator) {
        children.append(coordinator)
    }

    func removeChild(_ coordinator: Coordinator) {
        children.removeAll { $0 === coordinator }
    }
}

/// Coordinator that drives one tab with its own navigation stack.
@MainActor
protocol TabCoordinator: Coordinator {
    var navigationController: UINavigationController { get }
}
