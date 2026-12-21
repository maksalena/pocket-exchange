import Foundation
import CoreKit
import Networking
import Persistence

/// Market data with offline support. Feature modules depend on this protocol only.
public protocol MarketRepository: Sendable {
    /// Last cached catalog, for instant first paint.
    func cachedShares() async -> Loaded<[MarketItem]>?
    func shares() async throws -> Loaded<[MarketItem]>
    func cachedIndices() async -> Loaded<[MarketIndex]>?
    func indices() async throws -> Loaded<[MarketIndex]>
    func quotes(for refs: [InstrumentRef]) async throws -> Loaded<[MarketItem]>
    func candles(for ref: InstrumentRef, range: ChartRange) async throws -> Loaded<[Candle]>
    func search(query: String, start: Int, limit: Int) async throws -> Page<SearchHit>
    func clearCache() async
    func cacheSize() async -> Int
}

/// Network-first repository: fresh data is cached; on failure the last cached copy is returned and marked as such.
public final class DefaultMarketRepository: MarketRepository {
    public static let catalogBoard = "TQBR"

    private let service: MarketDataService
    private let cache: DiskCache
    private let now: @Sendable () -> Date

    public init(service: MarketDataService, cache: DiskCache, now: @escaping @Sendable () -> Date = Date.init) {
        self.service = service
        self.cache = cache
        self.now = now
    }

    enum Key {
        static let shares = "shares.\(DefaultMarketRepository.catalogBoard)"
        static let indices = "indices"
        static func quote(_ ref: InstrumentRef) -> String { "quote.\(ref.board).\(ref.secid)" }
        static func candles(_ ref: InstrumentRef, _ range: ChartRange) -> String { "candles.\(ref.board).\(ref.secid).\(range.rawValue)" }
    }

    public func cachedShares() async -> Loaded<[MarketItem]>? {
        await cached([MarketItem].self, key: Key.shares)
    }

    public func shares() async throws -> Loaded<[MarketItem]> {
        try await networkFirst(key: Key.shares) {
            try await self.service.shares(board: Self.catalogBoard).filter { $0.quote.price != nil }
        }
    }

    public func cachedIndices() async -> Loaded<[MarketIndex]>? {
        await cached([MarketIndex].self, key: Key.indices)
    }

    public func indices() async throws -> Loaded<[MarketIndex]> {
        try await networkFirst(key: Key.indices) { try await self.service.indices(MOEXService.defaultIndices) }
    }

    /// Quotes are cached per instrument so the watchlist and portfolio survive going offline.
    public func quotes(for refs: [InstrumentRef]) async throws -> Loaded<[MarketItem]> {
        guard !refs.isEmpty else { return Loaded(value: [], freshness: .live) }
        do {
            let items = try await service.quotes(for: refs)
            for item in items {
                await cache.save(item, for: Key.quote(item.instrument.ref))
            }
            return Loaded(value: items, freshness: .live)
        } catch {
            let mapped = NetworkError.from(error)
            guard mapped != .cancelled else { throw mapped }
            var items: [MarketItem] = []
            var oldest: Date?
            for ref in refs {
                guard let entry = await cache.load(MarketItem.self, for: Key.quote(ref)) else { continue }
                items.append(entry.value)
                oldest = min(oldest ?? entry.savedAt, entry.savedAt)
            }
            guard let oldest else { throw mapped }
            return Loaded(value: items, freshness: .cached(savedAt: oldest))
        }
    }

    public func candles(for ref: InstrumentRef, range: ChartRange) async throws -> Loaded<[Candle]> {
        try await networkFirst(key: Key.candles(ref, range)) {
            try await self.service.candles(secid: ref.secid, board: ref.board, range: range, now: self.now())
        }
    }

    public func search(query: String, start: Int, limit: Int) async throws -> Page<SearchHit> {
        do {
            return try await service.search(query: query, start: start, limit: limit)
        } catch {
            throw NetworkError.from(error)
        }
    }

    public func clearCache() async {
        await cache.removeAll()
    }

    public func cacheSize() async -> Int {
        await cache.diskSize()
    }

    // MARK: Helpers

    private func cached<Value: Codable & Sendable>(_ type: Value.Type, key: String) async -> Loaded<Value>? {
        guard let entry = await cache.load(type, for: key) else { return nil }
        return Loaded(value: entry.value, freshness: .cached(savedAt: entry.savedAt))
    }

    private func networkFirst<Value: Codable & Sendable>(key: String, fetch: @Sendable () async throws -> Value) async throws -> Loaded<Value> {
        do {
            let value = try await fetch()
            await cache.save(value, for: key)
            return Loaded(value: value, freshness: .live)
        } catch {
            let mapped = NetworkError.from(error)
            if mapped != .cancelled, let fallback = await cached(Value.self, key: key) {
                return fallback
            }
            throw mapped
        }
    }
}
