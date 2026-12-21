import UIKit
import Combine
import CoreKit
import DesignSystem

/// Compact form shown as a bottom card (`CardTransitioningDelegate`).
public final class PositionFormViewController: UIViewController {
    private let viewModel: PositionFormViewModel
    private var cancellables = Set<AnyCancellable>()

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let quantityField = UITextField()
    private let priceField = UITextField()
    private let totalLabel = UILabel()
    private let issueLabel = UILabel()
    private let saveButton = UIButton(configuration: .filled())
    private let deleteButton = UIButton(configuration: .plain())
    private let content = UIStackView()

    public init(viewModel: PositionFormViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override public func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        view.accessibilityIdentifier = "form.view"

        titleLabel.font = Theme.Font.title
        subtitleLabel.font = Theme.Font.footnote
        subtitleLabel.textColor = Theme.Color.textSecondary
        totalLabel.font = Theme.Font.subheadlineNumber
        totalLabel.accessibilityIdentifier = "form.total"
        issueLabel.font = Theme.Font.footnote
        issueLabel.textColor = Theme.Color.down
        issueLabel.numberOfLines = 0
        issueLabel.accessibilityIdentifier = "form.issue"

        configure(quantityField, placeholder: "Количество, шт.", identifier: "form.quantity")
        configure(priceField, placeholder: "Цена покупки, ₽", identifier: "form.price")
        quantityField.addAction(UIAction { [weak self] _ in self?.viewModel.setQuantity(self?.quantityField.text ?? "") }, for: .editingChanged)
        priceField.addAction(UIAction { [weak self] _ in self?.viewModel.setPrice(self?.priceField.text ?? "") }, for: .editingChanged)

        saveButton.configuration?.cornerStyle = .large
        saveButton.configuration?.buttonSize = .large
        saveButton.accessibilityIdentifier = "form.save"
        saveButton.addAction(UIAction { [weak self] _ in self?.save() }, for: .primaryActionTriggered)
        deleteButton.configuration?.title = "Удалить позицию"
        deleteButton.configuration?.baseForegroundColor = Theme.Color.down
        deleteButton.accessibilityIdentifier = "form.delete"
        deleteButton.addAction(UIAction { [weak self] _ in
            Haptics.light()
            self?.viewModel.delete()
        }, for: .primaryActionTriggered)

        let fields = UIStackView(arrangedSubviews: [labeled("Количество", quantityField), labeled("Цена", priceField)])
        fields.spacing = Theme.Spacing.m
        fields.distribution = .fillEqually

        [titleLabel, subtitleLabel, fields, totalLabel, issueLabel, saveButton, deleteButton].forEach(content.addArrangedSubview)
        content.axis = .vertical
        content.spacing = Theme.Spacing.s
        content.setCustomSpacing(Theme.Spacing.l, after: subtitleLabel)
        content.setCustomSpacing(Theme.Spacing.m, after: fields)
        content.setCustomSpacing(Theme.Spacing.l, after: issueLabel)
        view.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: view.topAnchor, constant: Theme.Spacing.xl),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Theme.Spacing.l),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Theme.Spacing.l),
        ])

        viewModel.$state
            .sink { [weak self] in self?.render($0) }
            .store(in: &cancellables)
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        quantityField.becomeFirstResponder()
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let height = content.systemLayoutSizeFitting(
            CGSize(width: view.bounds.width - 32, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        let wanted = CGSize(width: view.bounds.width, height: height + Theme.Spacing.xl + Theme.Spacing.l)
        if abs(preferredContentSize.height - wanted.height) > 0.5 { preferredContentSize = wanted }
    }

    private func render(_ state: PositionFormViewModel.State) {
        titleLabel.text = state.title
        subtitleLabel.text = state.subtitle
        if quantityField.text != state.quantityText { quantityField.text = state.quantityText }
        if priceField.text != state.priceText { priceField.text = state.priceText }
        totalLabel.text = state.totalText
        totalLabel.isHidden = state.totalText.isEmpty
        issueLabel.text = state.issue
        issueLabel.isHidden = state.issue == nil
        saveButton.configuration?.title = state.saveTitle
        saveButton.isEnabled = state.canSave
        deleteButton.isHidden = !state.canDelete
        view.setNeedsLayout()
    }

    private func save() {
        if viewModel.save() {
            Haptics.success()
        } else {
            Haptics.error()
            content.shake()
        }
    }

    private func configure(_ field: UITextField, placeholder: String, identifier: String) {
        field.placeholder = placeholder
        field.keyboardType = .decimalPad
        field.font = Theme.Font.bodyNumber
        field.backgroundColor = Theme.Color.card
        field.layer.cornerRadius = Theme.Radius.s
        field.layer.cornerCurve = .continuous
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        field.leftViewMode = .always
        field.clearButtonMode = .whileEditing
        field.accessibilityIdentifier = identifier
        field.heightAnchor.constraint(equalToConstant: 48).isActive = true
    }

    private func labeled(_ title: String, _ field: UITextField) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = Theme.Font.caption
        label.textColor = Theme.Color.textSecondary
        field.accessibilityLabel = title
        let stack = UIStackView(arrangedSubviews: [label, field])
        stack.axis = .vertical
        stack.spacing = 4
        return stack
    }
}
