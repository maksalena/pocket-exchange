import UIKit
import Combine
import CoreKit
import Persistence
import DesignSystem

public final class SettingsViewController: UIViewController {
    private enum Section: Int, CaseIterable {
        case security, data, about

        var title: String {
            switch self {
            case .security: "Безопасность"
            case .data: "Данные"
            case .about: "О приложении"
            }
        }

        var footer: String? {
            switch self {
            case .security: "Код хранится в связке ключей только в виде хэша PBKDF2 с солью. После 5 неверных попыток ввод блокируется"
            case .data: "Котировки Московской биржи приходят с задержкой 15 минут. Кэш нужен, чтобы приложение работало без сети"
            case .about: nil
            }
        }
    }

    private enum Row: Hashable {
        case passcode, changePasscode, biometrics, autoLock
        case refresh, cache
        case source, pinning, version
    }

    private let viewModel: SettingsViewModel
    private var cancellables = Set<AnyCancellable>()
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Row>!
    private var current: SettingsViewModel.State

    public init(viewModel: SettingsViewModel) {
        self.viewModel = viewModel
        current = viewModel.state
        super.init(nibName: nil, bundle: nil)
        title = "Настройки"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override public func viewDidLoad() {
        super.viewDidLoad()
        var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        configuration.headerMode = .supplementary
        configuration.footerMode = .supplementary
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "settings.list"
        view.addSubview(collectionView)
        collectionView.pinEdges()
        setContentScrollView(collectionView)

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { [weak self] cell, _, row in
            self?.configure(cell, row: row)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, row in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: row)
        }
        typealias Supplementary = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>
        let header = Supplementary(elementKind: UICollectionView.elementKindSectionHeader) { view, _, indexPath in
            var content = UIListContentConfiguration.groupedHeader()
            content.text = Section(rawValue: indexPath.section)?.title
            view.contentConfiguration = content
        }
        let footer = Supplementary(elementKind: UICollectionView.elementKindSectionFooter) { view, _, indexPath in
            var content = UIListContentConfiguration.groupedFooter()
            content.text = Section(rawValue: indexPath.section)?.footer
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: kind == UICollectionView.elementKindSectionHeader ? header : footer, for: indexPath)
        }

        viewModel.onMessage = { [weak self] in self?.showToast($0, symbol: "checkmark.circle.fill") }
        viewModel.$state
            .sink { [weak self] in self?.render($0) }
            .store(in: &cancellables)
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Task { await viewModel.reload() }
    }

    private func render(_ state: SettingsViewModel.State) {
        let rowsChanged = state.passcodeEnabled != current.passcodeEnabled || state.showsBiometrics != current.showsBiometrics
        current = state
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections(Section.allCases)
        var security: [Row] = [.passcode]
        if state.passcodeEnabled { security.append(.changePasscode) }
        if state.showsBiometrics { security.append(.biometrics) }
        if state.passcodeEnabled { security.append(.autoLock) }
        snapshot.appendItems(security, toSection: .security)
        snapshot.appendItems([.refresh, .cache], toSection: .data)
        snapshot.appendItems([.source, .pinning, .version], toSection: .about)
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource?.apply(snapshot, animatingDifferences: rowsChanged && view.window != nil)
    }

    private func configure(_ cell: UICollectionViewListCell, row: Row) {
        var content = UIListContentConfiguration.valueCell()
        cell.accessories = []
        cell.accessibilityIdentifier = "settings.\(row)"
        switch row {
        case .passcode:
            content.text = "Код-пароль"
            content.image = UIImage(systemName: "lock")
            cell.accessories = [toggle(isOn: current.passcodeEnabled, id: "settings.passcode.switch") { [weak self] in self?.viewModel.setPasscodeEnabled($0) }]
        case .changePasscode:
            content.text = "Сменить код-пароль"
            content.image = UIImage(systemName: "key")
            content.textProperties.color = Theme.Color.accent
        case .biometrics:
            content.text = "Вход по \(current.biometricKind.title)"
            content.image = UIImage(systemName: current.biometricKind.symbol)
            cell.accessories = [toggle(isOn: current.biometricsEnabled, id: "settings.biometrics.switch") { [weak self] value in
                Task { await self?.viewModel.setBiometricsEnabled(value) }
            }]
        case .autoLock:
            content.text = "Автоблокировка"
            content.image = UIImage(systemName: "timer")
            content.secondaryText = current.autoLock.title
            let options = AutoLockTimeout.allCases.map { ($0.title, $0 == current.autoLock, $0) }
            cell.accessories = [.popUpMenu(menu(options: options) { [weak self] in self?.viewModel.setAutoLock($0) })]
        case .refresh:
            content.text = "Обновление котировок"
            content.image = UIImage(systemName: "arrow.triangle.2.circlepath")
            content.secondaryText = "Каждые \(current.refreshInterval) с"
            let options = SettingsStore.refreshOptions.map { ("Каждые \($0) с", $0 == current.refreshInterval, $0) }
            cell.accessories = [.popUpMenu(menu(options: options) { [weak self] in self?.viewModel.setRefreshInterval($0) })]
        case .cache:
            content.text = "Очистить кэш"
            content.image = UIImage(systemName: "trash")
            content.textProperties.color = Theme.Color.accent
            content.secondaryText = current.cacheSizeText
        case .source:
            content.text = "Источник данных"
            content.image = UIImage(systemName: "building.columns")
            content.secondaryText = "MOEX ISS"
        case .pinning:
            content = UIListContentConfiguration.subtitleCell()
            content.text = "Защищённое соединение"
            content.image = UIImage(systemName: "checkmark.shield")
            content.secondaryText = "Сертификат биржи проверяется по встроенному корню Russian Trusted Root CA (certificate pinning)"
            content.secondaryTextProperties.color = Theme.Color.textSecondary
        case .version:
            content.text = "Версия"
            content.image = UIImage(systemName: "info.circle")
            content.secondaryText = current.version
        }
        content.imageProperties.tintColor = Theme.Color.accent
        cell.contentConfiguration = content
        cell.accessibilityValue = content.secondaryText
    }

    private func toggle(isOn: Bool, id: String, onChange: @escaping (Bool) -> Void) -> UICellAccessory {
        let control = UISwitch()
        control.isOn = isOn
        control.onTintColor = Theme.Color.accent
        control.accessibilityIdentifier = id
        control.addAction(UIAction { action in
            guard let control = action.sender as? UISwitch else { return }
            onChange(control.isOn)
        }, for: .valueChanged)
        return .customView(configuration: .init(customView: control, placement: .trailing()))
    }

    private func menu<Value>(options: [(String, Bool, Value)], onSelect: @escaping (Value) -> Void) -> UIMenu {
        UIMenu(options: .singleSelection, children: options.map { title, selected, value in
            UIAction(title: title, state: selected ? .on : .off) { _ in onSelect(value) }
        })
    }
}

extension SettingsViewController: UICollectionViewDelegate {
    public func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        guard let row = dataSource.itemIdentifier(for: indexPath) else { return false }
        return [.changePasscode, .cache, .autoLock, .refresh].contains(row)
    }

    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .changePasscode: viewModel.changePasscode()
        case .cache: Task { await viewModel.clearCache() }
        default: break
        }
    }
}
