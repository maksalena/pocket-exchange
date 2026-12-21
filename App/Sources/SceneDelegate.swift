import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var appCoordinator: AppCoordinator?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let dependencies = AppDependencies.make(arguments: ProcessInfo.processInfo.arguments)
        let coordinator = AppCoordinator(window: window, scene: windowScene, dependencies: dependencies)
        self.window = window
        self.appCoordinator = coordinator
        coordinator.start()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        appCoordinator?.sceneDidBecomeActive()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        appCoordinator?.sceneWillResignActive()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        appCoordinator?.sceneDidEnterBackground()
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        appCoordinator?.sceneWillEnterForeground()
    }
}
