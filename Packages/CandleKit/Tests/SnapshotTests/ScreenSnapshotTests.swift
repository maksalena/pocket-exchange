import XCTest
import UIKit
import CoreKit
import DesignSystem
import Persistence
import MarketData
import TestSupport
import ChartKit
import CatalogFeature
import PortfolioFeature
import SecurityKit
import LockFeature
import SettingsFeature

/// Visual regression tests for the main screens in light and dark appearance.
@MainActor
final class ScreenSnapshotTests: XCTestCase {
    private let styles: [UIUserInterfaceStyle] = [.light, .dark]

    private func repository() -> DefaultMarketRepository {
        DefaultMarketRepository(service: DemoMarketService(), cache: DiskCache(directory: nil))
    }

    private func navigation(_ root: UIViewController) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: root)
        navigation.navigationBar.prefersLargeTitles = true
        return navigation
    }

    func testCatalog() async {
        for style in styles {
            let viewModel = CatalogViewModel(repository: repository(), favorites: FavoritesStore(storage: JSONFileStorage(url: nil)))
            let controller = CatalogViewController(viewModel: viewModel)
            await viewModel.load()
            await assertSnapshot(of: navigation(controller), named: "catalog", style: style, settle: 0.4)
        }
    }

    func testPortfolio() async throws {
        for style in styles {
            let store = PortfolioStore(storage: JSONFileStorage(url: nil))
            for (seed, quantity) in zip(DemoMarketService.seeds.prefix(7), [30, 500, 2, 3, 10, 40, 100]) {
                let cost = Decimal(price: (seed.price * 95).rounded() / 100)
                store.add(Position(
                    secid: seed.secid, board: "TQBR", shortName: seed.short,
                    quantity: Decimal(quantity), averagePrice: cost, lotSize: seed.lot
                ))
            }
            let viewModel = PortfolioViewModel(repository: repository(), portfolio: store)
            await viewModel.refresh()
            await assertSnapshot(of: navigation(PortfolioViewController(viewModel: viewModel)), named: "portfolio", style: style, settle: 0.4)
        }
    }

    func testPortfolioEmpty() async {
        let viewModel = PortfolioViewModel(repository: repository(), portfolio: PortfolioStore(storage: JSONFileStorage(url: nil)))
        await assertSnapshot(of: navigation(PortfolioViewController(viewModel: viewModel)), named: "portfolio-empty")
    }

    func testPositionForm() async {
        for style in styles {
            let gazp = DemoMarketService.item(DemoMarketService.seeds[1])
            let viewModel = PositionFormViewModel(
                mode: .add(gazp.instrument, suggestedPrice: gazp.quote.price),
                portfolio: PortfolioStore(storage: JSONFileStorage(url: nil))
            )
            viewModel.setQuantity("15")
            let form = PositionFormViewController(viewModel: viewModel)
            // Hide the blinking caret: it would make the snapshot flaky.
            await assertSnapshot(
                of: form, named: "position-form", size: CGSize(width: 393, height: 360), style: style,
                beforeRender: { form.view.endEditing(true) }
            )
        }
    }

    func testLockScreen() async throws {
        for style in styles {
            let passcode = PasscodeService(store: InMemorySecureStore(), iterations: 1_000)
            try passcode.setPasscode("1234")
            let viewModel = PasscodeViewModel(
                purpose: .unlock(allowBiometrics: true), passcode: passcode,
                biometrics: StubBiometricAuthenticator(kind: .faceID, result: false)
            )
            viewModel.input(1)
            viewModel.input(2)
            await assertSnapshot(of: PasscodeViewController(viewModel: viewModel), named: "lock", style: style)
        }
    }

    func testSettings() async throws {
        for style in styles {
            let suite = "snapshot-settings"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            let passcode = PasscodeService(store: InMemorySecureStore(), iterations: 1_000)
            try passcode.setPasscode("1234")
            let viewModel = SettingsViewModel(
                settings: SettingsStore(defaults: defaults), passcode: passcode,
                biometrics: StubBiometricAuthenticator(kind: .faceID), version: "1.0.0 (1)",
                cacheSize: { 180_000 }, clearCache: {}
            )
            await viewModel.reload()
            await assertSnapshot(of: navigation(SettingsViewController(viewModel: viewModel)), named: "settings", style: style, settle: 0.3)
        }
    }

    func testCandleChart() async {
        let now = Date(timeIntervalSince1970: 1_797_608_400) // 2026-12-18 18:40 MSK
        let seed = DemoMarketService.seeds[0]
        for (range, chartStyle) in [(ChartRange.month, CandleChartView.Style.candles), (.year, .line)] {
            for style in styles {
                let controller = UIViewController()
                controller.view.backgroundColor = Theme.Color.background
                let chart = CandleChartView()
                chart.style = chartStyle
                controller.view.addSubview(chart)
                chart.frame = CGRect(x: 0, y: 20, width: 393, height: 280)
                chart.setCandles(DemoMarketService.candles(for: seed, range: range, now: now), animated: false)
                await assertSnapshot(of: controller, named: "chart-\(range)", size: CGSize(width: 393, height: 320), style: style)
            }
        }
    }

    func testComponents() async {
        for style in styles {
            let controller = UIViewController()
            controller.view.backgroundColor = Theme.Color.background
            let stack = UIStackView()
            stack.axis = .vertical
            stack.spacing = 12
            stack.alignment = .fill
            let up = ChangeBadge(); up.configure(percent: 1.29)
            let down = ChangeBadge(); down.configure(percent: -3.1)
            let flat = ChangeBadge(); flat.configure(percent: 0)
            let badges = UIStackView(arrangedSubviews: [up, down, flat, UIView()])
            badges.spacing = 8
            let banner = InfoBanner(); banner.configure(text: "Нет подключения к интернету", symbol: "wifi.slash")
            let bannerRow = UIStackView(arrangedSubviews: [banner, UIView()])
            let error = StateView(); error.configure(.error(title: "Нет подключения", message: "Проверьте интернет и попробуйте снова")) {}
            error.heightAnchor.constraint(equalToConstant: 220).isActive = true
            [badges, bannerRow, error].forEach(stack.addArrangedSubview)
            controller.view.addSubview(stack)
            stack.frame = CGRect(x: 16, y: 16, width: 361, height: 300)
            await assertSnapshot(of: controller, named: "components", size: CGSize(width: 393, height: 330), style: style)
        }
    }
}
