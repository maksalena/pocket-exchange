import Foundation
import CoreKit
import Networking
import Persistence
import MarketData
import TestSupport

/// Composition root: creates every service once and hands protocols to coordinators.
@MainActor
final class AppDependencies {
    let isUITesting: Bool
    let repository: MarketRepository
    let networkStatus: NetworkStatusProviding
    let favorites: FavoritesStore
    let portfolio: PortfolioStore
    let settings: SettingsStore
    let secureStore: SecureStore

    private init(
        isUITesting: Bool, repository: MarketRepository, networkStatus: NetworkStatusProviding,
        favorites: FavoritesStore, portfolio: PortfolioStore, settings: SettingsStore, secureStore: SecureStore
    ) {
        self.isUITesting = isUITesting
        self.repository = repository
        self.networkStatus = networkStatus
        self.favorites = favorites
        self.portfolio = portfolio
        self.settings = settings
        self.secureStore = secureStore
    }

    static func make(arguments: [String]) -> AppDependencies {
        arguments.contains("-uiTesting") ? uiTesting(arguments: arguments) : live()
    }

    /// Real exchange, disk cache, Keychain.
    private static func live() -> AppDependencies {
        let client = APIClient(http: URLSessionHTTPClient.pinned())
        let repository = DefaultMarketRepository(service: MOEXService(client: client), cache: .appDefault())
        return AppDependencies(
            isUITesting: false,
            repository: repository,
            networkStatus: NetworkMonitor(),
            favorites: FavoritesStore(storage: .appSupport("favorites.json")),
            portfolio: PortfolioStore(storage: .appSupport("portfolio.json")),
            settings: SettingsStore(defaults: .standard),
            secureStore: KeychainStore()
        )
    }

    /// Deterministic demo data, nothing persisted between launches.
    private static func uiTesting(arguments: [String]) -> AppDependencies {
        let service = DemoMarketService(liveTicks: arguments.contains("-liveTicks"))
        if arguments.contains("-offline") { service.failure = .offline }
        let defaults = UserDefaults(suiteName: "uitests")!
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
                portfolio.add(Position(secid: seed.secid, board: "TQBR", shortName: seed.short, quantity: Decimal(quantity * seed.lot), averagePrice: cost, lotSize: seed.lot))
            }
        }
        return AppDependencies(
            isUITesting: true,
            repository: DefaultMarketRepository(service: service, cache: DiskCache(directory: nil)),
            networkStatus: StaticNetworkStatus(isOnline: !arguments.contains("-offline")),
            favorites: favorites,
            portfolio: portfolio,
            settings: SettingsStore(defaults: defaults),
            secureStore: InMemorySecureStore()
        )
    }
}
