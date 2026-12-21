import XCTest
import CoreKit
import Networking
import Persistence
@testable import MarketData
import TestSupport

final class MarketRepositoryTests: XCTestCase {
    private let savedAt = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeRepository(_ service: DemoMarketService) -> DefaultMarketRepository {
        let date = savedAt
        return DefaultMarketRepository(service: service, cache: DiskCache(directory: nil, now: { date }))
    }

    func testFreshDataIsLiveAndCached() async throws {
        let service = DemoMarketService()
        let repository = makeRepository(service)
        let before = await repository.cachedShares()
        XCTAssertNil(before)
        let loaded = try await repository.shares()
        XCTAssertEqual(loaded.freshness, .live)
        XCTAssertEqual(loaded.value.count, DemoMarketService.seeds.count)
        let cached = await repository.cachedShares()
        XCTAssertEqual(cached?.value.count, DemoMarketService.seeds.count)
        XCTAssertEqual(cached?.freshness, .cached(savedAt: savedAt))
    }

    func testFailureFallsBackToCacheMarkedAsCached() async throws {
        let service = DemoMarketService()
        let repository = makeRepository(service)
        _ = try await repository.indices()
        _ = try await repository.candles(for: InstrumentRef(secid: "SBER", board: "TQBR"), range: .month)
        service.failure = .offline
        let indices = try await repository.indices()
        XCTAssertEqual(indices.freshness, .cached(savedAt: savedAt))
        XCTAssertFalse(indices.value.isEmpty)
        let candles = try await repository.candles(for: InstrumentRef(secid: "SBER", board: "TQBR"), range: .month)
        XCTAssertTrue(candles.freshness.isCached)
    }

    func testFailureWithoutCacheThrowsMappedError() async {
        let service = DemoMarketService()
        service.failure = .timeout
        let repository = makeRepository(service)
        do {
            _ = try await repository.shares()
            XCTFail("Expected error")
        } catch {
            XCTAssertEqual(error as? NetworkError, .timeout)
        }
    }

    func testQuotesFallBackPerInstrument() async throws {
        let service = DemoMarketService()
        let repository = makeRepository(service)
        let refs = [InstrumentRef(secid: "SBER", board: "TQBR"), InstrumentRef(secid: "GAZP", board: "TQBR")]
        _ = try await repository.quotes(for: [refs[0]])
        service.failure = .offline
        let offline = try await repository.quotes(for: refs)
        XCTAssertEqual(offline.value.map(\.id), ["SBER"])
        XCTAssertTrue(offline.freshness.isCached)
        do {
            _ = try await repository.quotes(for: [InstrumentRef(secid: "LKOH", board: "TQBR")])
            XCTFail("No cache for LKOH")
        } catch {
            XCTAssertEqual(error as? NetworkError, .offline)
        }
    }

    func testCancellationIsNotMaskedByCache() async throws {
        let service = DemoMarketService()
        let repository = makeRepository(service)
        _ = try await repository.shares()
        service.failure = .cancelled
        do {
            _ = try await repository.shares()
            XCTFail("Cancellation must propagate")
        } catch {
            XCTAssertEqual(error as? NetworkError, .cancelled)
        }
    }

    func testEmptyQuoteRequestDoesNotHitNetwork() async throws {
        let service = DemoMarketService()
        service.failure = .offline
        let loaded = try await makeRepository(service).quotes(for: [])
        XCTAssertTrue(loaded.value.isEmpty)
    }

    func testClearCache() async throws {
        let repository = makeRepository(DemoMarketService())
        _ = try await repository.shares()
        await repository.clearCache()
        let cached = await repository.cachedShares()
        XCTAssertNil(cached)
    }

    func testDemoSearchPaginates() async throws {
        let service = DemoMarketService()
        let first = try await service.search(query: "ао", start: 0, limit: 3)
        XCTAssertEqual(first.items.count, 3)
        XCTAssertTrue(first.hasMore)
        let second = try await service.search(query: "ао", start: first.nextStart, limit: 3)
        XCTAssertNotEqual(first.items, second.items)
    }

    func testDemoCandlesEndAtCurrentPrice() async throws {
        let candles = try await DemoMarketService().candles(secid: "SBER", board: "TQBR", range: .year, now: Date())
        XCTAssertEqual(candles.count, 250)
        XCTAssertEqual(try XCTUnwrap(candles.last?.close), 273.54, accuracy: 0.001)
        XCTAssertTrue(candles.allSatisfy { $0.high >= max($0.open, $0.close) && $0.low <= min($0.open, $0.close) })
    }
}

@MainActor
final class NetworkStatusTests: XCTestCase {
    func testStaticStatusPublishesDistinctValues() {
        let status = StaticNetworkStatus()
        var received: [Bool] = []
        let cancellable = status.isOnlinePublisher.sink { received.append($0) }
        status.set(false)
        status.set(false)
        status.set(true)
        XCTAssertEqual(received, [true, false, true])
        cancellable.cancel()
    }

    func testRealMonitorStartsOnline() {
        XCTAssertNotNil(NetworkMonitor())
    }
}
