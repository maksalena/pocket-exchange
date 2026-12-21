import UIKit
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

        let placeholders: [(String, String)] = [("Портфель", "briefcase"), ("Настройки", "gearshape")]
        let others = placeholders.map { title, icon in
            let controller = UIViewController()
            controller.view.backgroundColor = Theme.Color.background
            controller.title = title
            let navigation = UINavigationController(rootViewController: controller)
            navigation.navigationBar.prefersLargeTitles = true
            navigation.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: icon), selectedImage: nil)
            return navigation
        }
        tabBarController.viewControllers = [market.navigationController, watchlist.navigationController] + others
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-startTab"),
           let tab = ProcessInfo.processInfo.arguments.dropFirst(index + 1).first.flatMap(Int.init) {
            tabBarController.selectedIndex = tab
        }
        window.rootViewController = RootViewController(content: tabBarController, networkStatus: dependencies.networkStatus)
        window.tintColor = Theme.Color.accent
        window.makeKeyAndVisible()
    }

    func sceneDidBecomeActive() {}
    func sceneWillResignActive() {}
    func sceneDidEnterBackground() {}
    func sceneWillEnterForeground() {}
}
