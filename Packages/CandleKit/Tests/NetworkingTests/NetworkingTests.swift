import XCTest
import CoreKit
@testable import Networking

final class ISSMappingTests: XCTestCase {
    private func document(_ name: String) throws -> ISSDocument {
        try JSONDecoder().decode(ISSDocument.self, from: Fixture.data(name))
    }

    func testSharesMapping() throws {
        let items = try MOEXService.marketItems(from: document("shares"), defaultBoard: "TQBR")
        XCTAssertEqual(items.map(\.id), ["GAZP", "LKOH", "SBER"])
        let sber = try XCTUnwrap(items.first { $0.id == "SBER" })
        XCTAssertEqual(sber.instrument.shortName, "Сбербанк")
        XCTAssertEqual(sber.instrument.board, "TQBR")
        XCTAssertEqual(sber.instrument.lotSize, 1)
        XCTAssertEqual(sber.instrument.decimals, 2)
        XCTAssertEqual(sber.quote.previousClose, 270.04)
        XCTAssertNotNil(sber.quote.last)
        XCTAssertNotNil(sber.quote.changePercent)
        let gazp = try XCTUnwrap(items.first { $0.id == "GAZP" })
        XCTAssertEqual(gazp.instrument.lotSize, 10)
    }

    func testIndicesMappingUsesShortNames() throws {
        let indices = try MOEXService.indices(from: document("indices"))
        XCTAssertEqual(indices.map(\.secid), ["IMOEX", "RGBI"])
        XCTAssertEqual(indices[0].name, "Индекс МосБиржи")
        XCTAssertEqual(indices[0].value, 2135.05)
        XCTAssertEqual(indices[0].changePercent, -1.9)
    }

    func testCandlesParsedInMoscowTime() throws {
        let candles = try MOEXService.candles(from: document("candles"))
        XCTAssertFalse(candles.isEmpty)
        let first = try XCTUnwrap(candles.first)
        XCTAssertEqual(first.open, 273.69)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        // 06:00 MSK == 03:00 UTC
        XCTAssertEqual(utc.component(.hour, from: first.begin), 3)
        XCTAssertEqual(utc.component(.day, from: first.begin), 18)
    }

    func testSearchMapping() throws {
        let hits = try MOEXService.searchHits(from: document("search"))
        XCTAssertEqual(hits.first, SearchHit(secid: "SBER", shortName: "Сбербанк", fullName: "Сбербанк России ПАО ао", board: "TQBR"))
        XCTAssertEqual(hits.count, 5)
    }

    func testMissingTableThrowsDecodingError() throws {
        let json = Data(#"{"other": {"columns": [], "data": []}}"#.utf8)
        let doc = try JSONDecoder().decode(ISSDocument.self, from: json)
        XCTAssertThrowsError(try MOEXService.candles(from: doc)) { error in
            guard case NetworkError.decoding = error else { return XCTFail("\(error)") }
        }
    }

    func testRowAccessIsCaseInsensitiveAndTolerant() throws {
        let json = Data(#"{"t": {"columns": ["SECID", "price", "flag"], "data": [["A", "12.5", true], ["B", null]]}}"#.utf8)
        let rows = try JSONDecoder().decode(ISSDocument.self, from: json).table("t").rows
        XCTAssertEqual(rows[0].string("secid"), "A")
        XCTAssertEqual(rows[0].double("PRICE"), 12.5)
        XCTAssertNil(rows[1].double("price"))
        XCTAssertNil(rows[1].double("flag"))
        XCTAssertNil(rows[0].double("missing"))
    }

    func testISSDateRoundTrip() throws {
        let date = try XCTUnwrap(ISSDate.parse("2026-12-18 23:30:00"))
        XCTAssertEqual(ISSDate.string(date), "2026-12-18")
        XCTAssertNil(ISSDate.parse("garbage"))
    }
}

final class EndpointTests: XCTestCase {
    func testEndpointAddsMetaOffAndQuery() {
        let url = MOEXService.securitiesEndpoint(board: "TQBR", secids: ["SBER", "GAZP"]).url(base: APIClient.defaultBaseURL)
        XCTAssertEqual(url.path, "/iss/engines/stock/markets/shares/boards/TQBR/securities.json")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertTrue(items.contains(URLQueryItem(name: "iss.meta", value: "off")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "securities", value: "SBER,GAZP")))
    }

    func testBaseURLIsHTTPS() {
        // The ATS exception for moex.com must never be used for plain HTTP.
        XCTAssertEqual(APIClient.defaultBaseURL.scheme, "https")
    }

    func testSearchEndpointEncodesCyrillic() {
        let url = MOEXService.searchEndpoint(query: "сбер", start: 20, limit: 20).url(base: APIClient.defaultBaseURL)
        XCTAssertTrue(url.absoluteString.contains("q=%D1%81%D0%B1%D0%B5%D1%80"))
        XCTAssertTrue(url.absoluteString.contains("start=20"))
    }
}

final class RetryTests: XCTestCase {
    func testDelayGrowsExponentiallyAndIsCapped() {
        let policy = RetryPolicy(maxAttempts: 5, baseDelay: 0.5, multiplier: 2, maxDelay: 3, jitter: 0)
        XCTAssertEqual(policy.delay(forAttempt: 1), 0.5)
        XCTAssertEqual(policy.delay(forAttempt: 2), 1)
        XCTAssertEqual(policy.delay(forAttempt: 3), 2)
        XCTAssertEqual(policy.delay(forAttempt: 4), 3)
    }

    func testJitterStaysWithinBounds() {
        let policy = RetryPolicy(baseDelay: 1, jitter: 0.2)
        XCTAssertEqual(policy.delay(forAttempt: 1, random: 0), 0.8, accuracy: 1e-9)
        XCTAssertEqual(policy.delay(forAttempt: 1, random: 1), 1.2, accuracy: 1e-9)
    }

    func testRetriesTransientServerErrorThenSucceeds() async throws {
        let http = StubHTTPClient([.status(503), .failure(URLError(.timedOut)), .status(200, Data("ok".utf8))])
        let sleeper = RecordingSleeper()
        let client = APIClient(http: http, retryPolicy: RetryPolicy(maxAttempts: 3, jitter: 0), sleeper: sleeper)
        let data = try await client.send(Endpoint(path: "x"))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "ok")
        XCTAssertEqual(http.requestCount, 3)
        XCTAssertEqual(sleeper.delays, [0.5, 1.0])
    }

    func testDoesNotRetryClientErrorOrOffline() async {
        for reply in [StubHTTPClient.Reply.status(404), .failure(URLError(.notConnectedToInternet))] {
            let http = StubHTTPClient([reply, .status(200)])
            let client = APIClient(http: http, sleeper: RecordingSleeper())
            do {
                _ = try await client.send(Endpoint(path: "x"))
                XCTFail("Expected failure")
            } catch {
                XCTAssertEqual(http.requestCount, 1)
                XCTAssertFalse((error as? NetworkError)?.isTransient ?? true)
            }
        }
    }

    func testGivesUpAfterMaxAttempts() async {
        let http = StubHTTPClient([.status(502), .status(502), .status(502), .status(200)])
        let client = APIClient(http: http, retryPolicy: RetryPolicy(maxAttempts: 3), sleeper: RecordingSleeper())
        do {
            _ = try await client.send(Endpoint(path: "x"))
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? NetworkError, .server(status: 502))
            XCTAssertEqual(http.requestCount, 3)
        }
    }

    func testRateLimitIsTreatedAsTransient() {
        XCTAssertTrue(NetworkError.server(status: 429).isTransient)
    }

    func testErrorMapping() {
        XCTAssertEqual(NetworkError.from(URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(NetworkError.from(URLError(.timedOut)), .timeout)
        XCTAssertEqual(NetworkError.from(URLError(.serverCertificateUntrusted)), .untrustedServer)
        XCTAssertEqual(NetworkError.from(URLError(.cancelled)), .cancelled)
        XCTAssertEqual(NetworkError.from(CancellationError()), .cancelled)
        XCTAssertEqual(NetworkError.from(URLError(.networkConnectionLost)), .transport(code: URLError.networkConnectionLost.rawValue))
        XCTAssertFalse(NetworkError.offline.userMessage.isEmpty)
    }
}

final class MOEXServiceTests: XCTestCase {
    private func candlesJSON(count: Int) -> Data {
        let rows = (0..<count).map { i in
            #"[1, 2, 3, 0.5, 10, 100, "2026-12-01 10:\#(String(format: "%02d", i % 60)):00", "x"]"#
        }.joined(separator: ",")
        return Data(#"{"candles": {"columns": ["open","close","high","low","value","volume","begin","end"], "data": [\#(rows)]}}"#.utf8)
    }

    func testCandlesArePaginated() async throws {
        let http = StubHTTPClient(handler: { request in
            let start = Int(request.queryValue("start") ?? "0") ?? 0
            return .status(200, self.candlesJSON(count: start == 0 ? 500 : 10))
        })
        let service = MOEXService(client: APIClient(http: http, sleeper: RecordingSleeper()))
        let candles = try await service.candles(secid: "SBER", board: "TQBR", range: .year, now: Date())
        XCTAssertEqual(candles.count, 510)
        XCTAssertEqual(http.requests.map { $0.queryValue("start") }, ["0", "500"])
        XCTAssertEqual(http.requests.first?.queryValue("interval"), "24")
    }

    func testQuotesAreGroupedByBoard() async throws {
        let http = StubHTTPClient(handler: { _ in .status(200, Fixture.data("shares")) })
        let service = MOEXService(client: APIClient(http: http, sleeper: RecordingSleeper()))
        _ = try await service.quotes(for: [
            InstrumentRef(secid: "SBER", board: "TQBR"),
            InstrumentRef(secid: "GAZP", board: "TQBR"),
            InstrumentRef(secid: "TMOS", board: "TQTF"),
        ])
        let paths = Set(http.requests.map { $0.url!.path })
        XCTAssertEqual(http.requestCount, 2)
        XCTAssertTrue(paths.contains { $0.contains("/boards/TQTF/") })
    }

    func testSearchSkipsShortQueriesAndReportsMore() async throws {
        let http = StubHTTPClient(handler: { _ in .status(200, Fixture.data("search")) })
        let service = MOEXService(client: APIClient(http: http, sleeper: RecordingSleeper()))
        let empty = try await service.search(query: " с ", start: 0, limit: 5)
        XCTAssertTrue(empty.items.isEmpty)
        XCTAssertEqual(http.requestCount, 0)
        let page = try await service.search(query: "сбер", start: 0, limit: 5)
        XCTAssertEqual(page.items.count, 5)
        XCTAssertTrue(page.hasMore)
        XCTAssertEqual(page.nextStart, 5)
    }

    func testIndicesKeepRequestedOrder() async throws {
        let http = StubHTTPClient(handler: { _ in .status(200, Fixture.data("indices")) })
        let service = MOEXService(client: APIClient(http: http, sleeper: RecordingSleeper()))
        let indices = try await service.indices(["RGBI", "IMOEX"])
        XCTAssertEqual(indices.map(\.secid), ["RGBI", "IMOEX"])
    }
}

final class TrustTests: XCTestCase {
    func testBundledRootLoadsAndMatchesFingerprint() {
        XCTAssertNotNil(TrustEvaluator.bundled())
    }

    func testOnlyMOEXHostsArePinned() {
        XCTAssertTrue(TrustEvaluator.isPinnedHost("iss.moex.com"))
        XCTAssertTrue(TrustEvaluator.isPinnedHost("MOEX.com"))
        XCTAssertFalse(TrustEvaluator.isPinnedHost("evilmoex.com"))
        XCTAssertFalse(TrustEvaluator.isPinnedHost("moex.com.evil.ru"))
        XCTAssertFalse(TrustEvaluator.isPinnedHost("apple.com"))
    }
}

/// Hits the real exchange. Run with `TEST_RUNNER_LIVE_TESTS=1`.
final class LiveMOEXTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE_TESTS"] == "1", "Live tests are opt-in")
    }

    func testPinnedSessionReachesExchange() async throws {
        let service = MOEXService(client: APIClient(http: URLSessionHTTPClient.pinned()))
        let items = try await service.quotes(for: [InstrumentRef(secid: "SBER", board: "TQBR")])
        XCTAssertEqual(items.first?.instrument.secid, "SBER")
        let candles = try await service.candles(secid: "SBER", board: "TQBR", range: .month, now: Date())
        XCTAssertFalse(candles.isEmpty)
        let search = try await service.search(query: "газпром", start: 0, limit: 5)
        XCTAssertFalse(search.items.isEmpty)
    }

    func testSearchPaginationOnRealExchange() async throws {
        let service = MOEXService(client: APIClient(http: URLSessionHTTPClient.pinned()))
        let first = try await service.search(query: "ПАО", start: 0, limit: 20)
        XCTAssertEqual(first.items.count, 20)
        XCTAssertTrue(first.hasMore)
        let second = try await service.search(query: "ПАО", start: first.nextStart, limit: 20)
        XCTAssertFalse(second.items.isEmpty)
        XCTAssertTrue(Set(first.items.map(\.id)).isDisjoint(with: second.items.map(\.id)))
    }

    func testWrongAnchorIsRejected() async throws {
        // Pin to an unrelated certificate: the handshake must fail instead of silently trusting.
        let client = URLSessionHTTPClient.pinned(evaluator: TrustEvaluator(anchors: []))
        let service = MOEXService(client: APIClient(http: client, retryPolicy: .none))
        do {
            _ = try await service.indices(["IMOEX"])
            XCTFail("Connection must be refused")
        } catch {
            XCTAssertEqual(error as? NetworkError, .untrustedServer)
        }
    }
}
