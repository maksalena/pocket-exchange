import UIKit
import CoreKit

/// "+1,23 %" on a soft green / red pill.
public final class ChangeBadge: UIView {
    private let label = UILabel()

    public init() {
        super.init(frame: .zero)
        layer.cornerRadius = 6
        layer.cornerCurve = .continuous
        label.font = Theme.Font.captionNumber
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        addSubview(label)
        label.pinEdges(insets: UIEdgeInsets(top: 3, left: 6, bottom: 3, right: 6))
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public func configure(percent: Double?) {
        label.text = Format.percent(percent)
        let color = Theme.Color.change(percent)
        label.textColor = color
        backgroundColor = color == Theme.Color.up ? Theme.Color.upSoft : (color == Theme.Color.down ? Theme.Color.downSoft : Theme.Color.card)
        accessibilityLabel = "Изменение \(Format.percent(percent))"
    }
}

/// Full-screen loading / error / empty state.
public final class StateView: UIView {
    public enum Kind: Equatable {
        case loading
        case error(title: String, message: String)
        case empty(title: String, message: String, symbol: String)
    }

    private let spinner = UIActivityIndicatorView(style: .medium)
    private let imageView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let button = UIButton(configuration: .tinted())
    private var action: (() -> Void)?

    override public init(frame: CGRect) {
        super.init(frame: frame)
        imageView.tintColor = Theme.Color.textTertiary
        imageView.contentMode = .scaleAspectFit
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 40, weight: .light)
        titleLabel.font = Theme.Font.headline
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        messageLabel.font = Theme.Font.subheadline
        messageLabel.textColor = Theme.Color.textSecondary
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        button.configuration?.title = "Повторить"
        button.configuration?.cornerStyle = .capsule
        button.addAction(UIAction { [weak self] _ in self?.action?() }, for: .primaryActionTriggered)
        button.accessibilityIdentifier = "state.retry"

        let stack = UIStackView(arrangedSubviews: [spinner, imageView, titleLabel, messageLabel, button])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Spacing.m
        stack.setCustomSpacing(Theme.Spacing.l, after: messageLabel)
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -40),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.xxl),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.xxl),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public func configure(_ kind: Kind, retry: (() -> Void)? = nil) {
        action = retry
        switch kind {
        case .loading:
            spinner.startAnimating()
            [imageView, titleLabel, messageLabel, button].forEach { $0.isHidden = true }
            spinner.isHidden = false
        case let .error(title, message):
            spinner.stopAnimating()
            spinner.isHidden = true
            show(symbol: "wifi.exclamationmark", title: title, message: message)
            button.isHidden = retry == nil
        case let .empty(title, message, symbol):
            spinner.stopAnimating()
            spinner.isHidden = true
            show(symbol: symbol, title: title, message: message)
            button.isHidden = true
        }
    }

    private func show(symbol: String, title: String, message: String) {
        imageView.image = UIImage(systemName: symbol)
        titleLabel.text = title
        messageLabel.text = message
        [imageView, titleLabel, messageLabel].forEach { $0.isHidden = false }
    }
}

/// Placeholder block with a moving highlight.
public final class ShimmerView: UIView {
    private let gradient = CAGradientLayer()

    override public init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.Color.skeleton
        layer.cornerRadius = 4
        layer.masksToBounds = true
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        gradient.locations = [0, 0.5, 1]
        layer.addSublayer(gradient)
        updateColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: ShimmerView, _: UITraitCollection) in
            view.updateColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func updateColors() {
        let highlight = traitCollection.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.06) : UIColor(white: 1, alpha: 0.55)
        gradient.colors = [UIColor.clear.cgColor, highlight.cgColor, UIColor.clear.cgColor]
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds.insetBy(dx: -bounds.width, dy: 0)
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else {
            gradient.removeAllAnimations()
            return
        }
        let animation = CABasicAnimation(keyPath: "transform.translation.x")
        animation.fromValue = -bounds.width
        animation.toValue = bounds.width
        animation.duration = 1.2
        animation.repeatCount = .infinity
        gradient.add(animation, forKey: "shimmer")
    }
}

/// Thin banner: "Нет сети · данные от 18:22".
public final class InfoBanner: UIView {
    private let label = UILabel()
    private let icon = UIImageView()

    override public init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.Color.textPrimary
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        icon.tintColor = Theme.Color.background
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        label.font = Theme.Font.caption
        label.textColor = Theme.Color.background
        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.spacing = 6
        stack.alignment = .center
        addSubview(stack)
        stack.pinEdges(insets: UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12))
        isAccessibilityElement = true
        accessibilityIdentifier = "banner.offline"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public func configure(text: String, symbol: String) {
        label.text = text
        icon.image = UIImage(systemName: symbol)
        accessibilityLabel = text
    }
}

public extension UIView {
    /// Briefly tints the background to signal a value change.
    func flash(_ color: UIColor) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let original = backgroundColor
        backgroundColor = color
        UIView.animate(withDuration: 0.9, delay: 0.15, options: [.allowUserInteraction, .curveEaseOut]) {
            self.backgroundColor = original
        }
    }

    /// Horizontal shake for wrong input.
    func shake() {
        let animation = CAKeyframeAnimation(keyPath: "transform.translation.x")
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        animation.duration = 0.4
        animation.values = [-12, 12, -9, 9, -5, 5, 0]
        layer.add(animation, forKey: "shake")
    }
}

/// Haptic feedback shortcuts.
@MainActor
public enum Haptics {
    public static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    public static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    public static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    public static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
}
