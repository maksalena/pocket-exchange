import Foundation
import CoreKit
import Networking
import MarketData

/// Repository double for view-model tests: every call is answered by a replaceable closure.
public final class StubMarketRepository: MarketRepository, @unchecked Sendable {
    private let lock = NSLock()

    public var cachedSharesResult: Loaded<[MarketItem]>?
    public var sharesResult: Result<Loaded<[MarketItem]>, NetworkError> = .success(Loaded(value: [], freshness: .live))
    public var cachedIndicesResult: Loaded<[MarketIndex]>?
    public var indicesResult: Result<Loaded<[MarketIndex]>, NetworkError> = .success(Loaded(value: [], freshness: .live))
    public var quotesHandler: @Sendable ([InstrumentRef]) throws -> Loaded<[MarketItem]> = { _ in Loaded(value: [], freshness: .live) }
    public var candlesHandler: @Sendable (InstrumentRef, ChartRange) throws -> Loaded<[Candle]> = { _, _ in Loaded(value: [], freshness: .live) }
    public var searchHandler: @Sendable (String, Int, Int) throws -> Page<SearchHit> = { _, start, _ in Page(items: [], start: start, hasMore: false) }
    /// Delay applied to `shares`, `quotes` and `search`, to test loading states and cancellation.
    public var delay: TimeInterval = 0

    private var _calls: [String] = []
    public var calls: [String] { lock.withLock { _calls } }
    public var cleared = false

    public init() {}

    private func record(_ call: String) {
        lock.withLock { _calls.append(call) }
    }

    private func wait() async throws {
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
    }

    public func cachedShares() async -> Loaded<[MarketItem]>? { cachedSharesResult }

    public func shares() async throws -> Loaded<[MarketItem]> {
        record("shares")
        try await wait()
        return try sharesResult.get()
    }

    public func cachedIndices() async -> Loaded<[MarketIndex]>? { cachedIndicesResult }

    public func indices() async throws -> Loaded<[MarketIndex]> {
        record("indices")
        return try indicesResult.get()
    }

    public func quotes(for refs: [InstrumentRef]) async throws -> Loaded<[MarketItem]> {
        record("quotes:" + refs.map(\.secid).joined(separator: ","))
        try await wait()
        return try quotesHandler(refs)
    }

    public func candles(for ref: InstrumentRef, range: ChartRange) async throws -> Loaded<[Candle]> {
        record("candles:\(ref.secid):\(range.rawValue)")
        return try candlesHandler(ref, range)
    }

    public func search(query: String, start: Int, limit: Int) async throws -> Page<SearchHit> {
        record("search:\(query):\(start)")
        try await wait()
        return try searchHandler(query, start, limit)
    }

    public func clearCache() async {
        cleared = true
    }

    public func cacheSize() async -> Int { 2_048_000 }
}
