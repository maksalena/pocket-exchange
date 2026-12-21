import UIKit
import Combine
import DesignSystem
import MarketData

/// Hosts the tab bar and shows a global "no connection" banner on top of every screen.
final class RootViewController: UIViewController {
    private let content: UIViewController
    private let networkStatus: NetworkStatusProviding
    private let banner = InfoBanner()
    private var bannerTop: NSLayoutConstraint!
    private var cancellables = Set<AnyCancellable>()

    init(content: UIViewController, networkStatus: NetworkStatusProviding) {
        self.content = content
        self.networkStatus = networkStatus
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var childForStatusBarStyle: UIViewController? { content }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(content)
        view.addSubview(content.view)
        content.view.pinEdges()
        content.didMove(toParent: self)

        banner.configure(text: "Нет подключения к интернету", symbol: "wifi.slash")
        banner.isHidden = true
        if let tabBar = (content as? UITabBarController)?.tabBar {
            tabBar.superview?.insertSubview(banner, belowSubview: tabBar)
        } else {
            view.addSubview(banner)
        }
        banner.translatesAutoresizingMaskIntoConstraints = false
        // Floats just above the tab bar; slides down behind it when hidden.
        let bottomAnchor = (content as? UITabBarController)?.tabBar.topAnchor ?? view.safeAreaLayoutGuide.bottomAnchor
        bannerTop = banner.bottomAnchor.constraint(equalTo: bottomAnchor, constant: 80)
        NSLayoutConstraint.activate([
            bannerTop,
            banner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            banner.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
        ])

        networkStatus.isOnlinePublisher
            .sink { [weak self] online in self?.setBannerVisible(!online) }
            .store(in: &cancellables)
    }

    private func setBannerVisible(_ visible: Bool) {
        // Before the view is on screen just set the final state: forcing layout at zero size
        // would make the navigation bars of child screens lock into the compact title mode.
        guard view.window != nil else {
            bannerTop.constant = visible ? -10 : 80
            banner.isHidden = !visible
            return
        }
        if visible { banner.isHidden = false }
        view.layoutIfNeeded()
        bannerTop.constant = visible ? -10 : 80
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0) {
            self.view.layoutIfNeeded()
        } completion: { _ in
            self.banner.isHidden = !visible
        }
        if visible { UIAccessibility.post(notification: .announcement, argument: "Нет подключения к интернету") }
    }
}
