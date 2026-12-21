import UIKit
import CoreKit
import DesignSystem

/// Root coordinator: builds the tab bar and owns app-level flows.
@MainActor
final class AppCoordinator: Coordinator {
    var children: [Coordinator] = []

    private let window: UIWindow
    private let scene: UIWindowScene
    private let dependencies: AppDependencies
    private let tabBarController = UITabBarController()
    private lazy var detailRouter = DetailRouter(dependencies: dependencies)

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

        let placeholders: [(String, String)] = [("Настройки", "gearshape")]
        let others = placeholders.map { title, icon in
            let controller = UIViewController()
            controller.view.backgroundColor = Theme.Color.background
            controller.title = title
            let navigation = UINavigationController(rootViewController: controller)
            navigation.navigationBar.prefersLargeTitles = true
            navigation.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: icon), selectedImage: nil)
            return navigation
        }
        tabBarController.viewControllers = [market.navigationController, watchlist.navigationController, portfolio.navigationController] + others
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

    func sceneDidBecomeActive() {}
    func sceneWillResignActive() {}
    func sceneDidEnterBackground() {}
    func sceneWillEnterForeground() {}
}
