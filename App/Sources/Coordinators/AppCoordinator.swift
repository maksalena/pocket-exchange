import UIKit
import Combine
import CoreKit
import DesignSystem
import LockFeature

/// Root coordinator: builds the tab bar and owns app-level flows.
@MainActor
final class AppCoordinator: Coordinator {
    var children: [Coordinator] = []

    private let window: UIWindow
    private let scene: UIWindowScene
    private let dependencies: AppDependencies
    private let tabBarController = UITabBarController()
    private lazy var detailRouter = DetailRouter(dependencies: dependencies)
    /// Separate window above the app: lock screen or app-switcher privacy cover.
    private var overlayWindow: UIWindow?
    private var cancellables = Set<AnyCancellable>()

    init(window: UIWindow, scene: UIWindowScene, dependencies: AppDependencies) {
        self.window = window
        self.scene = scene
        self.dependencies = dependencies
    }

    func start() {
        let market = MarketCoordinator(dependencies: dependencies, detailRouter: detailRouter)
        market.start()
        addChild(market)

        let watchlist = WatchlistCoordinator(dependencies: dependencies, detailRouter: detailRouter)
        watchlist.start()
        addChild(watchlist)

        let portfolio = PortfolioCoordinator(dependencies: dependencies, detailRouter: detailRouter)
        portfolio.start()
        addChild(portfolio)
        detailRouter.onAddToPortfolio = { [weak portfolio] instrument, price, presenter in
            portfolio?.presentForm(.add(instrument, suggestedPrice: price), from: presenter)
        }

        let settings = SettingsCoordinator(dependencies: dependencies)
        settings.start()
        addChild(settings)

        tabBarController.viewControllers = [
            market.navigationController, watchlist.navigationController,
            portfolio.navigationController, settings.navigationController,
        ]
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-startTab"),
           let tab = ProcessInfo.processInfo.arguments.dropFirst(index + 1).first.flatMap(Int.init) {
            tabBarController.selectedIndex = tab
        }
        #if DEBUG
        openDebugDetailIfRequested(in: market.navigationController)
        #endif
        window.rootViewController = RootViewController(content: tabBarController, networkStatus: dependencies.networkStatus)
        window.tintColor = Theme.Color.accent
        window.makeKeyAndVisible()

        dependencies.lock.$isLocked
            .removeDuplicates()
            .sink { [weak self] locked in
                if locked { self?.showLockScreen() }
            }
            .store(in: &cancellables)
    }

    // MARK: - Lock & privacy

    private var isShowingLock: Bool { overlayWindow?.rootViewController is PasscodeViewController }

    private func makeOverlayWindow(root: UIViewController) -> UIWindow {
        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = .alert + 1
        overlay.tintColor = Theme.Color.accent
        overlay.rootViewController = root
        overlay.isHidden = false
        overlay.makeKey()
        return overlay
    }

    private func showLockScreen() {
        guard !isShowingLock else { return }
        let viewModel = PasscodeViewModel(
            purpose: .unlock(allowBiometrics: dependencies.settings.biometricsEnabled),
            passcode: dependencies.passcode,
            biometrics: dependencies.biometrics
        )
        viewModel.onFinish = { [weak self] outcome in
            guard outcome == .unlocked else { return }
            self?.dependencies.lock.unlock()
            self?.dismissOverlay(animated: true)
        }
        overlayWindow?.isHidden = true
        overlayWindow = makeOverlayWindow(root: PasscodeViewController(viewModel: viewModel))
    }

    /// Unlock transition: the lock screen zooms towards the viewer and fades, revealing the app.
    private func dismissOverlay(animated: Bool) {
        guard let overlay = overlayWindow else { return }
        overlayWindow = nil
        let finish = { [window] in
            overlay.isHidden = true
            window.makeKey()
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            UIView.animate(withDuration: animated ? 0.2 : 0, animations: { overlay.alpha = 0 }, completion: { _ in finish() })
            return
        }
        UIView.animate(withDuration: 0.35, delay: 0, options: [.curveEaseIn]) {
            overlay.rootViewController?.view.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
            overlay.alpha = 0
        } completion: { _ in finish() }
    }

    #if DEBUG
    /// `-openSecid SBER` opens the instrument screen on launch (screenshots, manual QA).
    private func openDebugDetailIfRequested(in navigation: UINavigationController) {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-openSecid"), index + 1 < arguments.count else { return }
        let secid = arguments[index + 1]
        let instrument = Instrument(secid: secid, board: "TQBR", shortName: secid, fullName: secid, lotSize: 1, decimals: 2)
        detailRouter.showDetail(for: instrument, in: navigation)
    }
    #endif

    func sceneDidBecomeActive() {
        if overlayWindow?.rootViewController is PrivacyCoverViewController { dismissOverlay(animated: true) }
    }

    /// Hides prices and positions from the app switcher snapshot.
    func sceneWillResignActive() {
        guard overlayWindow == nil else { return }
        overlayWindow = makeOverlayWindow(root: PrivacyCoverViewController())
    }

    func sceneDidEnterBackground() {
        dependencies.lock.didEnterBackground()
    }

    func sceneWillEnterForeground() {
        dependencies.lock.willEnterForeground()
    }
}
