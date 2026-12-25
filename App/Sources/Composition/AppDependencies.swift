import Foundation
import CoreKit
import Networking
import Persistence
import MarketData
import SecurityKit
import TestSupport

/// Composition root: creates every service once and hands protocols to coordinators.
@MainActor
final class AppDependencies {
    let isUITesting: Bool
    let repository: MarketRepository
    let cache: DiskCache
    let networkStatus: NetworkStatusProviding
    let favorites: FavoritesStore
    let portfolio: PortfolioStore
    let settings: SettingsStore
    let passcode: PasscodeService
    let biometrics: BiometricAuthenticating
    let lock: AppLockController

    private init(
        isUITesting: Bool, service: MarketDataService, cache: DiskCache, networkStatus: NetworkStatusProviding,
        favorites: FavoritesStore, portfolio: PortfolioStore, settings: SettingsStore,
        secureStore: SecureStore, biometrics: BiometricAuthenticating
    ) {
        self.isUITesting = isUITesting
        self.cache = cache
        repository = DefaultMarketRepository(service: service, cache: cache)
        self.networkStatus = networkStatus
        self.favorites = favorites
        self.portfolio = portfolio
        self.settings = settings
        passcode = PasscodeService(store: secureStore)
        self.biometrics = biometrics
        lock = AppLockController(passcode: passcode, settings: settings)
    }

    static func make(arguments: [String]) -> AppDependencies {
        arguments.contains("-uiTesting") ? uiTesting(arguments: arguments) : live()
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "1.0") (\(info?["CFBundleVersion"] as? String ?? "1"))"
    }

    /// Real exchange, disk cache, Keychain, LocalAuthentication.
    private static func live() -> AppDependencies {
        AppDependencies(
            isUITesting: false,
            service: MOEXService(client: APIClient(http: URLSessionHTTPClient.pinned())),
            cache: .appDefault(),
            networkStatus: NetworkMonitor(),
            favorites: FavoritesStore(storage: .appSupport("favorites.json")),
            portfolio: PortfolioStore(storage: .appSupport("portfolio.json")),
            settings: SettingsStore(defaults: .standard),
            secureStore: KeychainStore(),
            biometrics: LocalBiometricAuthenticator()
        )
    }

    /// Deterministic demo data, nothing persisted between launches.
    /// Flags: `-liveTicks`, `-offline`, `-seedFavorites`, `-seedPortfolio`, `-pin 1234`,
    /// `-biometrics success|fail`, `-autoLock 0`, `-keychain` (real Keychain under a test service).
    private static func uiTesting(arguments: [String]) -> AppDependencies {
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }

        let service = DemoMarketService(liveTicks: arguments.contains("-liveTicks"))
        if arguments.contains("-offline") { service.failure = .offline }
        let defaults = UserDefaults(suiteName: "uitests") ?? .standard
        defaults.removePersistentDomain(forName: "uitests")
        let favorites = FavoritesStore(storage: JSONFileStorage(url: nil))
        if arguments.contains("-seedFavorites") {
            for seed in DemoMarketService.seeds.prefix(4).reversed() {
                favorites.toggle(FavoriteItem(secid: seed.secid, board: "TQBR", shortName: seed.short))
            }
        }
        let portfolio = PortfolioStore(storage: JSONFileStorage(url: nil))
        if arguments.contains("-seedPortfolio") {
            for (seed, quantity) in zip(DemoMarketService.seeds.prefix(3), [30, 50, 2]) {
                let cost = Decimal(price: (seed.price * 95).rounded() / 100)
                portfolio.add(Position(
                    secid: seed.secid, board: "TQBR", shortName: seed.short,
                    quantity: Decimal(quantity * seed.lot), averagePrice: cost, lotSize: seed.lot
                ))
            }
        }

        let secureStore: SecureStore
        if arguments.contains("-keychain") {
            let keychain = KeychainStore(service: "com.maksimova.candle.app.uitests")
            for key in ["passcode.hash", "passcode.salt", "passcode.failures", "passcode.lockedUntil"] { try? keychain.remove(key) }
            secureStore = keychain
        } else {
            secureStore = InMemorySecureStore()
        }

        let biometrics: StubBiometricAuthenticator
        switch value(after: "-biometrics") {
        case "success": biometrics = StubBiometricAuthenticator(kind: .faceID, result: true)
        case "fail": biometrics = StubBiometricAuthenticator(kind: .faceID, result: false)
        default: biometrics = StubBiometricAuthenticator(kind: .none, result: false)
        }

        let settings = SettingsStore(defaults: defaults)
        if let seconds = value(after: "-autoLock").flatMap(Int.init), let timeout = AutoLockTimeout(rawValue: seconds) {
            settings.autoLock = timeout
        }
        if let code = value(after: "-pin") {
            try? PasscodeService(store: secureStore).setPasscode(code)
            settings.biometricsEnabled = biometrics.availableKind != .none
        }

        return AppDependencies(
            isUITesting: true,
            service: service,
            cache: DiskCache(directory: nil),
            networkStatus: StaticNetworkStatus(isOnline: !arguments.contains("-offline")),
            favorites: favorites,
            portfolio: portfolio,
            settings: settings,
            secureStore: secureStore,
            biometrics: biometrics
        )
    }
}
