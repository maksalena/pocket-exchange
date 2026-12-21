import XCTest
import CoreKit
import Networking
import Persistence
import TestSupport
@testable import WatchlistFeature

@MainActor
final class WatchlistViewModelTests: XCTestCase {
    private func makeStore(_ secids: [String] = []) -> FavoritesStore {
        let store = FavoritesStore(storage: JSONFileStorage(url: nil))
        for secid in secids.reversed() {
            let seed = DemoMarketService.seeds.first { $0.secid == secid }!
            store.toggle(FavoriteItem(secid: secid, board: "TQBR", shortName: seed.short))
        }
        return store
    }

    private func quotesRepository(tick: @escaping @Sendable () -> Int = { 0 }) -> StubMarketRepository {
        let repository = StubMarketRepository()
        repository.quotesHandler = { refs in
            let wanted = Set(refs.map(\.secid))
            let items = DemoMarketService.seeds.filter { wanted.contains($0.secid) }.map { DemoMarketService.item($0, tick: tick()) }
            return Loaded(value: items, freshness: .live)
        }
        return repository
    }

    func testEmptyStateWithoutFavorites() {
        let viewModel = WatchlistViewModel(repository: StubMarketRepository(), favorites: makeStore())
        XCTAssertEqual(viewModel.state.phase, .empty)
        XCTAssertTrue(viewModel.state.rows.isEmpty)
    }

    func testRowsKeepFavoritesOrderAndGetQuotes() async throws {
        let store = makeStore(["GAZP", "SBER"])
        let viewModel = WatchlistViewModel(repository: quotesRepository(), favorites: store)
        XCTAssertEqual(viewModel.state.rows.map(\.id), ["GAZP", "SBER"])
        try await waitUntil { viewModel.state.rows.allSatisfy { $0.item != nil } }
        XCTAssertEqual(viewModel.state.phase, .content)
        XCTAssertEqual(viewModel.state.freshness, .live)
    }

    func testAddingFavoriteFetchesItsQuote() async throws {
        let store = makeStore(["SBER"])
        let repository = quotesRepository()
        let viewModel = WatchlistViewModel(repository: repository, favorites: store)
        try await waitUntil { viewModel.state.rows.first?.item != nil }
        store.toggle(FavoriteItem(secid: "LKOH", board: "TQBR", shortName: "ЛУКОЙЛ"))
        XCTAssertEqual(viewModel.state.rows.map(\.id), ["LKOH", "SBER"])
        try await waitUntil { viewModel.state.rows.first?.item != nil }
        XCTAssertTrue(repository.calls.contains("quotes:LKOH,SBER"))
    }

    func testRemoveAndReorderUpdateStore() async throws {
        let store = makeStore(["SBER", "GAZP", "LKOH"])
        let viewModel = WatchlistViewModel(repository: quotesRepository(), favorites: store)
        viewModel.reorder(["LKOH", "SBER", "GAZP"])
        XCTAssertEqual(store.items.map(\.secid), ["LKOH", "SBER", "GAZP"])
        viewModel.remove(secid: "SBER")
        XCTAssertEqual(viewModel.state.rows.map(\.id), ["LKOH", "GAZP"])
        viewModel.remove(secid: "LKOH")
        viewModel.remove(secid: "GAZP")
        XCTAssertEqual(viewModel.state.phase, .empty)
    }

    func testErrorWithoutQuotesThenRetry() async throws {
        let store = makeStore(["SBER"])
        let repository = StubMarketRepository()
        repository.quotesHandler = { _ in throw NetworkError.offline }
        let viewModel = WatchlistViewModel(repository: repository, favorites: store)
        try await waitUntil { viewModel.state.phase == .error(NetworkError.offline.userMessage) }
        repository.quotesHandler = { _ in Loaded(value: [DemoMarketService.item(DemoMarketService.seeds[0])], freshness: .live) }
        viewModel.retry()
        try await waitUntil { viewModel.state.phase == .content && viewModel.state.rows.first?.item != nil }
    }

    func testFailureAfterDataKeepsRowsAndShowsToast() async throws {
        let store = makeStore(["SBER"])
        let repository = quotesRepository()
        let viewModel = WatchlistViewModel(repository: repository, favorites: store)
        try await waitUntil { viewModel.state.rows.first?.item != nil }
        repository.quotesHandler = { _ in throw NetworkError.timeout }
        await viewModel.refresh()
        XCTAssertNotNil(viewModel.state.rows.first?.item)
        XCTAssertEqual(viewModel.state.transientError, NetworkError.timeout.userMessage)
    }

    func testLiveUpdatesChangePrices() async throws {
        let counter = Counter()
        let store = makeStore(["SBER"])
        let viewModel = WatchlistViewModel(
            repository: quotesRepository(tick: { counter.next() }), favorites: store, refreshInterval: { 0.05 }
        )
        try await waitUntil { viewModel.state.rows.first?.item != nil }
        let first = viewModel.state.rows.first?.item?.quote.last
        viewModel.startLive()
        try await waitUntil { viewModel.state.rows.first?.item?.quote.last != first }
        viewModel.stopLive()
    }

    func testSelectBuildsInstrumentEvenWithoutQuote() {
        let store = makeStore(["SBER"])
        let repository = StubMarketRepository()
        repository.delay = 5
        let viewModel = WatchlistViewModel(repository: repository, favorites: store)
        var opened: Instrument?
        viewModel.onOpenInstrument = { opened = $0 }
        viewModel.select(secid: "SBER")
        XCTAssertEqual(opened?.secid, "SBER")
        XCTAssertEqual(opened?.board, "TQBR")
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.withLock { value += 1; return value } }
}
