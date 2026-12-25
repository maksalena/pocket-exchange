import UIKit
import Combine
import DesignSystem

/// Passcode screen with a custom keypad. Used as the lock screen and for create/change/disable flows.
public final class PasscodeViewController: UIViewController {
    private let viewModel: PasscodeViewModel
    private var cancellables = Set<AnyCancellable>()
    private var lockoutTimer: Timer?

    private let logo = UIImageView(image: UIImage(systemName: "chart.bar.xaxis"))
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let dots: PasscodeDotsView
    private let keypad = KeypadView()
    private let cancelButton = UIButton(configuration: .plain())

    public init(viewModel: PasscodeViewModel) {
        self.viewModel = viewModel
        dots = PasscodeDotsView(count: viewModel.length)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override public func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        view.accessibilityIdentifier = "pin.screen"

        logo.tintColor = Theme.Color.accent
        logo.contentMode = .scaleAspectFit
        logo.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 34, weight: .semibold)
        titleLabel.font = Theme.Font.title
        titleLabel.textAlignment = .center
        titleLabel.accessibilityIdentifier = "pin.title"
        messageLabel.font = Theme.Font.footnote
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.accessibilityIdentifier = "pin.message"

        keypad.onDigit = { [weak self] in
            Haptics.selection()
            self?.viewModel.input($0)
        }
        keypad.onDelete = { [weak self] in self?.viewModel.deleteLast() }
        keypad.onBiometrics = { [weak self] in Task { await self?.viewModel.useBiometrics() } }

        cancelButton.configuration?.title = "Отмена"
        cancelButton.accessibilityIdentifier = "pin.cancel"
        cancelButton.addAction(UIAction { [weak self] _ in self?.viewModel.cancel() }, for: .primaryActionTriggered)

        let header = UIStackView(arrangedSubviews: [logo, titleLabel, dots, messageLabel])
        header.axis = .vertical
        header.alignment = .center
        header.spacing = Theme.Spacing.m
        header.setCustomSpacing(Theme.Spacing.xl, after: titleLabel)
        header.setCustomSpacing(Theme.Spacing.l, after: dots)

        [header, keypad, cancelButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(greaterThanOrEqualTo: guide.topAnchor, constant: Theme.Spacing.l),
            header.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: Theme.Spacing.xl),
            header.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -Theme.Spacing.xl),
            messageLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
            keypad.topAnchor.constraint(equalTo: header.bottomAnchor, constant: Theme.Spacing.l),
            keypad.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            keypad.bottomAnchor.constraint(equalTo: cancelButton.topAnchor, constant: -Theme.Spacing.m),
            cancelButton.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            cancelButton.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -Theme.Spacing.s),
            cancelButton.heightAnchor.constraint(equalToConstant: 44),
        ])
        let centered = header.centerYAnchor.constraint(equalTo: guide.centerYAnchor, constant: -170)
        centered.priority = .defaultLow
        centered.isActive = true

        viewModel.$state
            .sink { [weak self] in self?.render($0) }
            .store(in: &cancellables)
        viewModel.events
            .sink { [weak self] event in
                switch event {
                case .wrongCode:
                    Haptics.error()
                    self?.dots.shake()
                case .success:
                    Haptics.success()
                }
            }
            .store(in: &cancellables)
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        lockoutTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.viewModel.refreshLockout() }
        }
        Task { await viewModel.onAppear() }
    }

    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        lockoutTimer?.invalidate()
        lockoutTimer = nil
    }

    private func render(_ state: PasscodeViewModel.State) {
        titleLabel.text = state.title
        messageLabel.text = state.message
        messageLabel.textColor = state.isError ? Theme.Color.down : Theme.Color.textSecondary
        dots.filled = state.filled
        keypad.isEnabled = state.isInputEnabled
        keypad.biometricSymbol = state.biometricSymbol
        cancelButton.isHidden = !state.canCancel
        if state.message != nil { UIAccessibility.post(notification: .announcement, argument: state.message) }
    }
}

/// Row of circles showing how many digits are entered.
final class PasscodeDotsView: UIView {
    var filled = 0 { didSet { update() } }
    private let shapes: [CAShapeLayer]
    private let size: CGFloat = 14
    private let gap: CGFloat = 22

    init(count: Int) {
        shapes = (0..<count).map { _ in CAShapeLayer() }
        super.init(frame: .zero)
        shapes.forEach { layer.addSublayer($0) }
        isAccessibilityElement = true
        accessibilityIdentifier = "pin.dots"
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PasscodeDotsView, _: UITraitCollection) in
            view.update()
        }
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: CGSize {
        CGSize(width: CGFloat(shapes.count) * size + CGFloat(shapes.count - 1) * gap, height: size)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (index, shape) in shapes.enumerated() {
            let rect = CGRect(x: CGFloat(index) * (size + gap), y: 0, width: size, height: size)
            shape.path = UIBezierPath(ovalIn: rect.insetBy(dx: 0.75, dy: 0.75)).cgPath
            shape.lineWidth = 1.5
        }
        update()
    }

    private func update() {
        let color = Theme.Color.textPrimary.resolvedColor(with: traitCollection).cgColor
        for (index, shape) in shapes.enumerated() {
            let isFilled = index < filled
            shape.strokeColor = color
            shape.fillColor = isFilled ? color : UIColor.clear.cgColor
            if isFilled && index == filled - 1 {
                let pop = CABasicAnimation(keyPath: "transform.scale")
                pop.fromValue = 0.6
                pop.toValue = 1
                pop.duration = 0.15
                shape.add(pop, forKey: "pop")
            }
        }
        accessibilityValue = "Введено цифр: \(filled) из \(shapes.count)"
    }
}

/// 3×4 keypad of round buttons: digits, biometrics, delete.
final class KeypadView: UIView {
    var onDigit: ((Int) -> Void)?
    var onDelete: (() -> Void)?
    var onBiometrics: (() -> Void)?

    var isEnabled = true {
        didSet {
            buttons.forEach { $0.isEnabled = isEnabled }
            alpha = isEnabled ? 1 : 0.4
        }
    }

    var biometricSymbol: String? {
        didSet {
            setBiometricButtonVisible(biometricSymbol != nil)
            biometricButton.configuration?.image = biometricSymbol.flatMap { UIImage(systemName: $0) }
        }
    }

    private var buttons: [UIButton] = []
    private let biometricButton = UIButton(configuration: .plain())
    private static let keySize: CGFloat = 76

    override init(frame: CGRect) {
        super.init(frame: frame)
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 14
        let rows: [[Int]] = [[1, 2, 3], [4, 5, 6], [7, 8, 9]]
        for row in rows {
            grid.addArrangedSubview(makeRow(row.map { digitKey($0) }))
        }
        biometricButton.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 28)
        biometricButton.accessibilityIdentifier = "pin.biometrics"
        biometricButton.accessibilityLabel = "Войти по биометрии"
        biometricButton.addAction(UIAction { [weak self] _ in self?.onBiometrics?() }, for: .primaryActionTriggered)
        setBiometricButtonVisible(false)
        let delete = UIButton(configuration: .plain())
        delete.configuration?.image = UIImage(systemName: "delete.left")
        delete.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 22)
        delete.tintColor = Theme.Color.textPrimary
        delete.accessibilityIdentifier = "pin.delete"
        delete.accessibilityLabel = "Стереть"
        delete.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .primaryActionTriggered)
        buttons.append(contentsOf: [biometricButton, delete])
        grid.addArrangedSubview(makeRow([wrap(biometricButton), digitKey(0), wrap(delete)]))
        addSubview(grid)
        grid.pinEdges()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Hides the button but keeps its slot. `isHidden` would make the stack view collapse it
    /// and shift "0" off the centre of the row.
    private func setBiometricButtonVisible(_ visible: Bool) {
        biometricButton.alpha = visible ? 1 : 0
        biometricButton.isUserInteractionEnabled = visible
        biometricButton.accessibilityElementsHidden = !visible
        biometricButton.isAccessibilityElement = visible
    }

    private func makeRow(_ views: [UIView]) -> UIStackView {
        let row = UIStackView(arrangedSubviews: views)
        row.spacing = 26
        return row
    }

    private func wrap(_ button: UIButton) -> UIView {
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: Self.keySize),
            button.heightAnchor.constraint(equalToConstant: Self.keySize),
        ])
        return button
    }

    private func digitKey(_ digit: Int) -> UIView {
        var configuration = UIButton.Configuration.filled()
        configuration.baseBackgroundColor = Theme.Color.card
        configuration.baseForegroundColor = Theme.Color.textPrimary
        configuration.cornerStyle = .capsule
        configuration.attributedTitle = AttributedString("\(digit)", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 30, weight: .regular)]))
        let button = UIButton(configuration: configuration)
        button.accessibilityIdentifier = "pin.key.\(digit)"
        button.addAction(UIAction { [weak self] _ in self?.onDigit?(digit) }, for: .primaryActionTriggered)
        buttons.append(button)
        return wrap(button)
    }
}
