import XCTest
import CoreKit
import Networking
import Persistence
import TestSupport
@testable import DetailFeature

@MainActor
final class DetailViewModelTests: XCTestCase {
    private let sber = DemoMarketService.item(DemoMarketService.seeds[0])

    private func makeRepository() -> StubMarketRepository {
        let repository = StubMarketRepository()
        let item = sber
        repository.quotesHandler = { _ in Loaded(value: [item], freshness: .live) }
        repository.candlesHandler = { _, range in
            Loaded(value: DemoMarketService.candles(for: DemoMarketService.seeds[0], range: range, now: Date()), freshness: .live)
        }
        return repository
    }

    private func makeViewModel(
        _ repository: StubMarketRepository,
        favorites: FavoritesStore = FavoritesStore(storage: JSONFileStorage(url: nil)),
        portfolio: PortfolioStore = PortfolioStore(storage: JSONFileStorage(url: nil))
    ) -> DetailViewModel {
        DetailViewModel(instrument: sber.instrument, repository: repository, favorites: favorites, portfolio: portfolio)
    }

    func testAppearLoadsQuoteAndMonthCandles() async throws {
        let repository = makeRepository()
        let viewModel = makeViewModel(repository)
        viewModel.onAppear()
        await viewModel.waitForCandles()
        try await waitUntil { viewModel.state.item != nil }
        XCTAssertEqual(viewModel.state.chartPhase, .content)
        XCTAssertEqual(viewModel.state.candles.count, 22)
        XCTAssertEqual(viewModel.state.range, .month)
        XCTAssertNotNil(viewModel.state.periodChangePercent)
        XCTAssertTrue(repository.calls.contains("candles:SBER:month"))
        viewModel.onDisappear()
    }

    func testSwitchingRangeIgnoresStaleResult() async throws {
        let repository = makeRepository()
        let viewModel = makeViewModel(repository)
        viewModel.selectRange(.year)
        viewModel.selectRange(.week)
        await viewModel.waitForCandles()
        XCTAssertEqual(viewModel.state.range, .week)
        XCTAssertEqual(viewModel.state.candles.count, 70)
        viewModel.selectRange(.week) // same range is a no-op
        XCTAssertEqual(repository.calls.filter { $0.hasPrefix("candles") }.count, 2)
    }

    func testChartErrorAndRetry() async {
        let repository = makeRepository()
        repository.candlesHandler = { _, _ in throw NetworkError.offline }
        let viewModel = makeViewModel(repository)
        viewModel.loadCandles()
        await viewModel.waitForCandles()
        XCTAssertEqual(viewModel.state.chartPhase, .error(NetworkError.offline.userMessage))
        XCTAssertTrue(viewModel.state.candles.isEmpty)

        repository.candlesHandler = { _, range in
            Loaded(value: DemoMarketService.candles(for: DemoMarketService.seeds[0], range: range, now: Date()), freshness: .cached(savedAt: Date()))
        }
        viewModel.retryChart()
        XCTAssertEqual(viewModel.state.chartPhase, .loading)
        await viewModel.waitForCandles()
        XCTAssertEqual(viewModel.state.chartPhase, .content)
        XCTAssertTrue(viewModel.state.chartFreshness?.isCached ?? false)
    }

    func testFavoriteToggleIsReflectedInState() {
        let favorites = FavoritesStore(storage: JSONFileStorage(url: nil))
        let viewModel = makeViewModel(makeRepository(), favorites: favorites)
        XCTAssertFalse(viewModel.state.isFavorite)
        viewModel.toggleFavorite()
        XCTAssertTrue(viewModel.state.isFavorite)
        XCTAssertEqual(favorites.items.map(\.secid), ["SBER"])
        favorites.remove(secid: "SBER")
        XCTAssertFalse(viewModel.state.isFavorite)
    }

    func testHoldingFollowsPortfolio() {
        let portfolio = PortfolioStore(storage: JSONFileStorage(url: nil))
        let viewModel = makeViewModel(makeRepository(), portfolio: portfolio)
        XCTAssertNil(viewModel.state.holding)
        portfolio.add(Position(secid: "SBER", board: "TQBR", shortName: "Сбербанк", quantity: 10, averagePrice: 250))
        XCTAssertEqual(viewModel.state.holding?.quantity, 10)
    }

    func testAddToPortfolioPassesCurrentPrice() async {
        let viewModel = makeViewModel(makeRepository())
        await viewModel.refreshQuote()
        var received: (Instrument, Double?)?
        viewModel.onAddToPortfolio = { received = ($0, $1) }
        viewModel.addToPortfolio()
        XCTAssertEqual(received?.0.secid, "SBER")
        XCTAssertEqual(received?.1, sber.quote.price)
    }

    func testQuoteFailureWithoutDataShowsToast() async {
        let repository = makeRepository()
        repository.quotesHandler = { _ in throw NetworkError.timeout }
        let viewModel = makeViewModel(repository)
        await viewModel.refreshQuote()
        XCTAssertEqual(viewModel.state.transientError, NetworkError.timeout.userMessage)
    }

    func testStatsUseInstrumentDecimals() {
        var state = DetailViewState(instrument: sber.instrument)
        state.item = sber
        let stats = DetailViewController.stats(for: state)
        XCTAssertEqual(stats.count, 8)
        XCTAssertEqual(stats[6].1, "1 шт.")
    }
}
