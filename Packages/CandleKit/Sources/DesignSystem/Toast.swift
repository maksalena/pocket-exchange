import UIKit

public extension UIViewController {
    /// Small non-blocking message at the bottom of the screen.
    func showToast(_ message: String, symbol: String = "exclamationmark.circle") {
        let banner = InfoBanner()
        banner.configure(text: message, symbol: symbol)
        banner.alpha = 0
        banner.accessibilityIdentifier = "toast"
        view.addSubview(banner)
        banner.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            banner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            banner.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            banner.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
        ])
        UIAccessibility.post(notification: .announcement, argument: message)
        UIView.animate(withDuration: 0.25) { banner.alpha = 1 }
        UIView.animate(withDuration: 0.25, delay: 2.5, options: []) {
            banner.alpha = 0
        } completion: { _ in
            banner.removeFromSuperview()
        }
    }
}
