import XCTest
import CoreKit
import Networking
import TestSupport
import Persistence
@testable import CatalogFeature

@MainActor
final class CatalogViewModelTests: XCTestCase {
    private func items() -> [MarketItem] {
        DemoMarketService.seeds.map { DemoMarketService.item($0) }
    }

    func testLoadShowsSortedContentAndIndices() async {
        let repository = StubMarketRepository()
        repository.sharesResult = .success(Loaded(value: items(), freshness: .live))
        repository.indicesResult = .success(Loaded(value: DemoMarketService.indexSeeds, freshness: .live))
        let viewModel = CatalogViewModel(repository: repository, favorites: FavoritesStore(storage: JSONFileStorage(url: nil)))
        await viewModel.load()
        XCTAssertEqual(viewModel.state.phase, .content)
        XCTAssertEqual(viewModel.state.items.first?.id, "SBER") // highest turnover
        XCTAssertEqual(viewModel.state.indices.count, 5)
        XCTAssertEqual(viewModel.state.freshness, .live)
    }

    func testCachedDataIsShownWhenNetworkFails() async {
        let repository = StubMarketRepository()
        let savedAt = Date(timeIntervalSince1970: 0)
        repository.cachedSharesResult = Loaded(value: items(), freshness: .cached(savedAt: savedAt))
        repository.sharesResult = .failure(.offline)
        repository.indicesResult = .failure(.offline)
        let viewModel = CatalogViewModel(repository: repository, favorites: FavoritesStore(storage: JSONFileStorage(url: nil)))
        await viewModel.load()
        XCTAssertEqual(viewModel.state.phase, .content)
        XCTAssertEqual(viewModel.state.freshness, .cached(savedAt: savedAt))
        XCTAssertEqual(viewModel.state.transientError, NetworkError.offline.userMessage)
    }

    func testErrorWithoutDataThenRetry() async throws {
        let repository = StubMarketRepository()
        repository.sharesResult = .failure(.timeout)
        let viewModel = CatalogViewModel(repository: repository, favorites: FavoritesStore(storage: JSONFileStorage(url: nil)))
        await viewModel.load()
        XCTAssertEqual(viewModel.state.phase, .error(NetworkError.timeout.userMessage))

        repository.sharesResult = .success(Loaded(value: items(), freshness: .live))
        viewModel.retry()
        XCTAssertEqual(viewModel.state.phase, .loading)
        try await waitUntil { viewModel.state.phase == .content }
    }

    func testSorting() async {
        let repository = StubMarketRepository()
        repository.sharesResult = .success(Loaded(value: items(), freshness: .live))
        let viewModel = CatalogViewModel(repository: repository, favorites: FavoritesStore(storage: JSONFileStorage(url: nil)))
        await viewModel.load()

        viewModel.setSort(.gainers)
        let gains = viewModel.state.items.compactMap(\.quote.effectiveChangePercent)
        XCTAssertEqual(gains, gains.sorted(by: >))

        viewModel.setSort(.losers)
        XCTAssertEqual(viewModel.state.items.first?.id, "AFLT")

        viewModel.setSort(.name)
        XCTAssertEqual(viewModel.state.items.first?.instrument.shortName, "Аэрофлот")
    }

    func testSelectEmitsInstrument() async {
        let repository = StubMarketRepository()
        repository.sharesResult = .success(Loaded(value: items(), freshness: .live))
        let viewModel = CatalogViewModel(repository: repository, favorites: FavoritesStore(storage: JSONFileStorage(url: nil)))
        await viewModel.load()
        var opened: Instrument?
        viewModel.onOpenInstrument = { opened = $0 }
        viewModel.select(secid: "GAZP")
        XCTAssertEqual(opened?.secid, "GAZP")
        viewModel.select(secid: "UNKNOWN")
        XCTAssertEqual(opened?.secid, "GAZP")
    }

    func testRefreshFailureKeepsDataAndReportsToast() async {
        let repository = StubMarketRepository()
        repository.sharesResult = .success(Loaded(value: items(), freshness: .live))
        let viewModel = CatalogViewModel(repository: repository, favorites: FavoritesStore(storage: JSONFileStorage(url: nil)))
        await viewModel.load()
        repository.sharesResult = .failure(.server(status: 503))
        await viewModel.refresh()
        XCTAssertEqual(viewModel.state.items.count, items().count)
        XCTAssertNotNil(viewModel.state.transientError)
        viewModel.dismissTransientError()
        XCTAssertNil(viewModel.state.transientError)
    }

    func testToggleFavoriteFromCatalog() async {
        let repository = StubMarketRepository()
        repository.sharesResult = .success(Loaded(value: items(), freshness: .live))
        let favorites = FavoritesStore(storage: JSONFileStorage(url: nil))
        let viewModel = CatalogViewModel(repository: repository, favorites: favorites)
        await viewModel.load()
        XCTAssertFalse(viewModel.isFavorite(secid: "SBER"))
        XCTAssertTrue(viewModel.toggleFavorite(secid: "SBER"))
        XCTAssertEqual(favorites.items.first?.shortName, "Сбербанк")
        XCTAssertTrue(viewModel.isFavorite(secid: "SBER"))
        XCTAssertFalse(viewModel.toggleFavorite(secid: "SBER"))
        XCTAssertFalse(viewModel.toggleFavorite(secid: "NOPE"))
    }

    func testLivePollingRefreshesWhileStarted() async throws {
        let repository = StubMarketRepository()
        repository.sharesResult = .success(Loaded(value: items(), freshness: .live))
        let viewModel = CatalogViewModel(
            repository: repository, favorites: FavoritesStore(storage: JSONFileStorage(url: nil)),
            refreshInterval: { 0.05 }
        )
        await viewModel.load()
        viewModel.startLive()
        XCTAssertTrue(viewModel.isLive)
        try await waitUntil { repository.calls.filter { $0 == "shares" }.count >= 3 }
        viewModel.stopLive()
        let count = repository.calls.filter { $0 == "shares" }.count
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(repository.calls.filter { $0 == "shares" }.count, count)
    }

    func testOnAppearLoadsOnlyOnce() async throws {
        let repository = StubMarketRepository()
        repository.sharesResult = .success(Loaded(value: items(), freshness: .live))
        let viewModel = CatalogViewModel(repository: repository, favorites: FavoritesStore(storage: JSONFileStorage(url: nil)))
        viewModel.onAppear()
        viewModel.onAppear()
        try await waitUntil { viewModel.state.phase == .content }
        viewModel.onAppear()
        XCTAssertEqual(repository.calls.filter { $0 == "shares" }.count, 1)
    }
}

@MainActor
func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline {
            XCTFail("Condition not met in \(timeout)s", file: file, line: line)
            return
        }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
}
