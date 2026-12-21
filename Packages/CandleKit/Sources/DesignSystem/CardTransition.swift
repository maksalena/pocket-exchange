import UIKit

/// Bottom card presentation: dimmed background, spring slide-up, swipe down (interactive) or tap outside to dismiss.
/// The card sizes itself to the presented controller's `preferredContentSize.height` and rides above the keyboard.
///
/// Usage: keep a strong reference to the delegate while the card is on screen
/// (`controller.transitioningDelegate = delegate; controller.modalPresentationStyle = .custom`).
@MainActor
public final class CardTransitioningDelegate: NSObject, UIViewControllerTransitioningDelegate {
    fileprivate let interaction = CardDismissInteraction()

    override public init() {
        super.init()
    }

    /// Configures `controller` to be presented as a card and retains the delegate for the card's lifetime.
    public static func present(_ controller: UIViewController, from presenter: UIViewController) {
        let delegate = CardTransitioningDelegate()
        controller.modalPresentationStyle = .custom
        controller.transitioningDelegate = delegate
        objc_setAssociatedObject(controller, &associationKey, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        presenter.present(controller, animated: true)
    }

    nonisolated(unsafe) private static var associationKey: UInt8 = 0

    public func presentationController(
        forPresented presented: UIViewController, presenting: UIViewController?, source: UIViewController
    ) -> UIPresentationController? {
        CardPresentationController(presentedViewController: presented, presenting: presenting, interaction: interaction)
    }

    public func animationController(
        forPresented presented: UIViewController, presenting: UIViewController, source: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        CardAnimator(isPresenting: true)
    }

    public func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        CardAnimator(isPresenting: false)
    }

    public func interactionControllerForDismissal(using animator: UIViewControllerAnimatedTransitioning) -> UIViewControllerInteractiveTransitioning? {
        interaction.isInteracting ? interaction : nil
    }
}

/// Percent-driven dismissal driven by a pan on the card.
final class CardDismissInteraction: UIPercentDrivenInteractiveTransition {
    var isInteracting = false
}

final class CardAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    private let isPresenting: Bool

    init(isPresenting: Bool) {
        self.isPresenting = isPresenting
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        UIAccessibility.isReduceMotionEnabled ? 0.2 : (isPresenting ? 0.5 : 0.3)
    }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        let key: UITransitionContextViewControllerKey = isPresenting ? .to : .from
        guard let controller = context.viewController(forKey: key) else {
            context.completeTransition(false)
            return
        }
        let container = context.containerView
        let finalFrame = context.finalFrame(for: controller)
        let reduceMotion = UIAccessibility.isReduceMotionEnabled

        if isPresenting {
            container.addSubview(controller.view)
            controller.view.frame = finalFrame
            if reduceMotion {
                controller.view.alpha = 0
            } else {
                controller.view.transform = CGAffineTransform(translationX: 0, y: container.bounds.height - finalFrame.minY)
            }
            UIView.animate(withDuration: transitionDuration(using: context), delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4) {
                controller.view.transform = .identity
                controller.view.alpha = 1
            } completion: { _ in
                context.completeTransition(!context.transitionWasCancelled)
            }
        } else {
            let distance = container.bounds.height - controller.view.frame.minY
            UIView.animate(withDuration: transitionDuration(using: context), delay: 0, options: [.curveEaseIn]) {
                if reduceMotion {
                    controller.view.alpha = 0
                } else {
                    controller.view.transform = CGAffineTransform(translationX: 0, y: distance)
                }
            } completion: { _ in
                let cancelled = context.transitionWasCancelled
                if cancelled { controller.view.transform = .identity }
                context.completeTransition(!cancelled)
            }
        }
    }
}

final class CardPresentationController: UIPresentationController {
    private let dimmingView = UIView()
    private let grabber = UIView()
    private let interaction: CardDismissInteraction
    private var keyboardHeight: CGFloat = 0

    init(presentedViewController: UIViewController, presenting: UIViewController?, interaction: CardDismissInteraction) {
        self.interaction = interaction
        super.init(presentedViewController: presentedViewController, presenting: presenting)
        dimmingView.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dimmingView.alpha = 0
        dimmingView.isAccessibilityElement = true
        dimmingView.accessibilityLabel = "Закрыть"
        dimmingView.accessibilityTraits = .button
        dimmingView.accessibilityIdentifier = "card.dimming"
        dimmingView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dimmingTapped)))
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardWillChange),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil
        )
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    override var frameOfPresentedViewInContainerView: CGRect {
        guard let container = containerView else { return .zero }
        let bounds = container.bounds
        let safeBottom = container.safeAreaInsets.bottom
        let wanted = presentedViewController.preferredContentSize.height
        let maxHeight = bounds.height - container.safeAreaInsets.top - 24 - keyboardHeight
        let height = min(max(wanted, 200) + (keyboardHeight > 0 ? 0 : safeBottom), maxHeight)
        return CGRect(x: 0, y: bounds.height - keyboardHeight - height, width: bounds.width, height: height)
    }

    override func presentationTransitionWillBegin() {
        guard let container = containerView else { return }
        dimmingView.frame = container.bounds
        dimmingView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.insertSubview(dimmingView, at: 0)

        guard let view = presentedViewController.view else { return }
        view.layer.cornerRadius = 20
        view.layer.cornerCurve = .continuous
        view.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        view.clipsToBounds = true
        grabber.backgroundColor = Theme.Color.textTertiary
        grabber.layer.cornerRadius = 2.5
        grabber.isAccessibilityElement = false
        view.addSubview(grabber)
        grabber.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            grabber.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            grabber.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            grabber.widthAnchor.constraint(equalToConstant: 36),
            grabber.heightAnchor.constraint(equalToConstant: 5),
        ])
        view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handlePan)))

        presentedViewController.transitionCoordinator?.animate { _ in self.dimmingView.alpha = 1 }
    }

    override func dismissalTransitionWillBegin() {
        presentedViewController.transitionCoordinator?.animate { _ in self.dimmingView.alpha = 0 }
    }

    override func dismissalTransitionDidEnd(_ completed: Bool) {
        if completed { dimmingView.removeFromSuperview() }
    }

    override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        guard presentedView?.transform == .identity else { return }
        presentedView?.frame = frameOfPresentedViewInContainerView
    }

    override func preferredContentSizeDidChange(forChildContentContainer container: UIContentContainer) {
        super.preferredContentSizeDidChange(forChildContentContainer: container)
        animateLayout(duration: 0.25)
    }

    // MARK: Interaction

    @objc private func dimmingTapped() {
        presentedViewController.dismiss(animated: true)
    }

    @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
        guard let view = pan.view else { return }
        let translation = max(0, pan.translation(in: view).y)
        let progress = min(1, translation / max(view.bounds.height, 1))
        switch pan.state {
        case .began:
            view.endEditing(true)
            interaction.isInteracting = true
            presentedViewController.dismiss(animated: true)
        case .changed:
            interaction.update(progress)
        case .ended:
            interaction.isInteracting = false
            let velocity = pan.velocity(in: view).y
            if progress > 0.3 || velocity > 900 {
                interaction.finish()
            } else {
                interaction.cancel()
            }
        default:
            interaction.isInteracting = false
            interaction.cancel()
        }
    }

    // MARK: Keyboard

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let container = containerView,
              let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let local = container.convert(frame, from: nil)
        keyboardHeight = max(0, container.bounds.maxY - local.minY)
        animateLayout(notification: notification)
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        keyboardHeight = 0
        animateLayout(notification: notification)
    }

    private func animateLayout(notification: Notification? = nil, duration: TimeInterval? = nil) {
        guard !interaction.isInteracting, presentedViewController.isBeingDismissed == false else { return }
        let time = duration ?? (notification?.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval ?? 0.25)
        UIView.animate(withDuration: time, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.presentedView?.frame = self.frameOfPresentedViewInContainerView
            self.presentedView?.layoutIfNeeded()
        }
    }
}
