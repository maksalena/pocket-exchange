import UIKit
import CoreKit
import DesignSystem

/// Covers portfolio data in the app switcher snapshot.
public final class PrivacyCoverViewController: UIViewController {
    override public func viewDidLoad() {
        super.viewDidLoad()
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        view.addSubview(blur)
        blur.pinEdges()
        let logo = UIImageView(image: UIImage(systemName: "chart.bar.xaxis"))
        logo.tintColor = Theme.Color.accent
        logo.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .semibold)
        let name = UILabel()
        name.text = AppInfo.displayName
        name.font = Theme.Font.title
        let stack = UIStackView(arrangedSubviews: [logo, name])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Spacing.s
        stack.translatesAutoresizingMaskIntoConstraints = false
        blur.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        view.accessibilityIdentifier = "privacy.cover"
    }
}
