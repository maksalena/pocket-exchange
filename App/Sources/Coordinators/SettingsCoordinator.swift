import UIKit
import DesignSystem
import LockFeature
import SettingsFeature

/// "Настройки" tab: preferences and passcode flows (create / change / disable).
@MainActor
final class SettingsCoordinator: TabCoordinator {
    var children: [Coordinator] = []
    let navigationController = UINavigationController()

    private let dependencies: AppDependencies
    private weak var settingsViewModel: SettingsViewModel?

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    func start() {
        let cache = dependencies.cache
        let viewModel = SettingsViewModel(
            settings: dependencies.settings,
            passcode: dependencies.passcode,
            biometrics: dependencies.biometrics,
            version: AppDependencies.version,
            cacheSize: { await cache.diskSize() },
            clearCache: { await cache.removeAll() }
        )
        viewModel.onCreatePasscode = { [weak self] in self?.runPasscodeFlow(.create) }
        viewModel.onChangePasscode = { [weak self] in self?.runPasscodeFlow(.change) }
        viewModel.onDisablePasscode = { [weak self] in self?.runPasscodeFlow(.disable) }
        settingsViewModel = viewModel
        navigationController.navigationBar.prefersLargeTitles = true
        navigationController.tabBarItem = UITabBarItem(title: "Настройки", image: UIImage(systemName: "gearshape"), tag: 3)
        navigationController.setViewControllers([SettingsViewController(viewModel: viewModel)], animated: false)
    }

    private func runPasscodeFlow(_ purpose: PasscodeViewModel.Purpose) {
        let viewModel = PasscodeViewModel(purpose: purpose, passcode: dependencies.passcode, biometrics: nil)
        let controller = PasscodeViewController(viewModel: viewModel)
        controller.isModalInPresentation = true
        viewModel.onFinish = { [weak self, weak controller] outcome in
            guard let self else { return }
            dependencies.lock.passcodeChanged()
            let message: String? = switch outcome {
            case .created: "Код-пароль установлен"
            case .changed: "Код-пароль изменён"
            case .disabled: "Код-пароль отключён"
            case .unlocked, .cancelled: nil
            }
            controller?.dismiss(animated: true) { [weak self] in
                guard let self else { return }
                Task { await self.settingsViewModel?.reload() }
                if let message { navigationController.showToast(message, symbol: "lock.fill") }
            }
        }
        navigationController.present(controller, animated: true)
    }
}
