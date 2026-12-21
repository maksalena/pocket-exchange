import Foundation
import CoreKit
import Networking
import MarketData

/// Deterministic offline market. Powers unit tests and the app's `-uiTesting` mode.
public final class DemoMarketService: MarketDataService, @unchecked Sendable {
    public struct Seed: Sendable {
        public let secid: String
        public let short: String
        public let full: String
        public let price: Double
        public let change: Double
        public let lot: Int
        public let decimals: Int
        public let turnover: Double
    }

    public static let seeds: [Seed] = [
        Seed(secid: "SBER", short: "Сбербанк", full: "Сбербанк России ПАО ао", price: 273.54, change: 1.29, lot: 1, decimals: 2, turnover: 9.8e9),
        Seed(secid: "GAZP", short: "ГАЗПРОМ ао", full: "\"Газпром\" (ПАО) ао", price: 87.64, change: -2.43, lot: 10, decimals: 2, turnover: 4.1e9),
        Seed(secid: "LKOH", short: "ЛУКОЙЛ", full: "НК ЛУКОЙЛ (ПАО) - ао", price: 5389.5, change: -0.31, lot: 1, decimals: 1, turnover: 3.2e9),
        Seed(secid: "YDEX", short: "Яндекс", full: "МКПАО \"Яндекс\" ао", price: 4120.0, change: 0.85, lot: 1, decimals: 1, turnover: 2.9e9),
        Seed(secid: "GMKN", short: "ГМКНорНик", full: "ГМК \"Нор.Никель\" ПАО ао", price: 118.62, change: 0.0, lot: 10, decimals: 2, turnover: 1.7e9),
        Seed(secid: "ROSN", short: "Роснефть", full: "ПАО НК Роснефть ао", price: 421.35, change: -1.12, lot: 1, decimals: 2, turnover: 1.5e9),
        Seed(secid: "T", short: "Т-Технологии", full: "МКПАО \"Т-Технологии\" ао", price: 3015.0, change: 2.05, lot: 1, decimals: 1, turnover: 1.4e9),
        Seed(secid: "VTBR", short: "ВТБ ао", full: "Банк ВТБ (ПАО) ао", price: 72.41, change: 0.47, lot: 1, decimals: 2, turnover: 1.1e9),
        Seed(secid: "NVTK", short: "Новатэк ао", full: "ПАО \"НОВАТЭК\" ао", price: 1012.4, change: -0.66, lot: 1, decimals: 1, turnover: 0.9e9),
        Seed(secid: "MGNT", short: "Магнит ао", full: "\"Магнит\" ПАО ао", price: 3870.5, change: 0.12, lot: 1, decimals: 1, turnover: 0.6e9),
        Seed(secid: "PLZL", short: "Полюс", full: "Полюс ПАО ао", price: 2150.6, change: 1.75, lot: 1, decimals: 1, turnover: 0.5e9),
        Seed(secid: "AFLT", short: "Аэрофлот", full: "Аэрофлот-росс.авиалин(ПАО)ао", price: 54.18, change: -3.1, lot: 10, decimals: 2, turnover: 0.4e9),
    ]

    public static let indexSeeds: [MarketIndex] = [
        MarketIndex(secid: "IMOEX", name: "Индекс МосБиржи", value: 2135.05, changePercent: -1.9),
        MarketIndex(secid: "MOEX10", name: "Индекс МосБиржи 10", value: 4098.22, changePercent: -2.74),
        MarketIndex(secid: "MOEXFN", name: "Индекс финансов", value: 8255.64, changePercent: -1.65),
        MarketIndex(secid: "MOEXOG", name: "Индекс нефти и газа", value: 5855.52, changePercent: -1.78),
        MarketIndex(secid: "RGBI", name: "Индекс гособлигаций", value: 107.29, changePercent: -1.22),
    ]

    private let lock = NSLock()
    private var quoteCalls = 0
    /// When true, every quotes call nudges prices so live updates are visible.
    public var liveTicks: Bool
    /// Artificial latency.
    public var latency: TimeInterval
    /// Error thrown by every call while set.
    public var failure: NetworkError? {
        get { lock.withLock { _failure } }
        set { lock.withLock { _failure = newValue } }
    }
    private var _failure: NetworkError?

    public init(liveTicks: Bool = false, latency: TimeInterval = 0) {
        self.liveTicks = liveTicks
        self.latency = latency
    }

    public static func item(_ seed: Seed, tick: Int = 0, board: String = "TQBR") -> MarketItem {
        let previous = (seed.price / (1 + seed.change / 100) * 100).rounded() / 100
        let wiggle = tick == 0 ? 0 : sin(Double(tick) + Double(seed.secid.count)) * seed.price * 0.002
        let last = ((seed.price + wiggle) * pow(10, Double(seed.decimals))).rounded() / pow(10, Double(seed.decimals))
        let change = (last - previous) / previous * 100
        let instrument = Instrument(secid: seed.secid, board: board, shortName: seed.short, fullName: seed.full, lotSize: seed.lot, decimals: seed.decimals)
        let quote = Quote(
            secid: seed.secid, last: last, previousClose: previous, open: previous, high: max(previous, last) * 1.01,
            low: min(previous, last) * 0.99, changePercent: (change * 100).rounded() / 100, change: last - previous,
            turnover: seed.turnover, volume: seed.turnover / seed.price, updateTime: "18:40:00"
        )
        return MarketItem(instrument: instrument, quote: quote)
    }

    private func prepare() async throws {
        if latency > 0 { try await Task.sleep(nanoseconds: UInt64(latency * 1e9)) }
        if let failure { throw failure }
    }

    public func shares(board: String) async throws -> [MarketItem] {
        try await prepare()
        return Self.seeds.map { Self.item($0) }
    }

    public func quotes(for refs: [InstrumentRef]) async throws -> [MarketItem] {
        try await prepare()
        let tick: Int = lock.withLock {
            quoteCalls += 1
            return liveTicks ? quoteCalls : 0
        }
        let wanted = Set(refs.map(\.secid))
        return Self.seeds.filter { wanted.contains($0.secid) }.map { Self.item($0, tick: tick) }
    }

    public func indices(_ secids: [String]) async throws -> [MarketIndex] {
        try await prepare()
        return Self.indexSeeds.filter { secids.contains($0.secid) }
    }

    /// Smooth deterministic random walk ending at the current price.
    public func candles(secid: String, board: String, range: ChartRange, now: Date) async throws -> [Candle] {
        try await prepare()
        guard let seed = Self.seeds.first(where: { $0.secid == secid }) else { return [] }
        return Self.candles(for: seed, range: range, now: now)
    }

    public static func candles(for seed: Seed, range: ChartRange, now: Date) -> [Candle] {
        let count: Int = switch range {
        case .day: 52
        case .week: 70
        case .month: 22
        case .halfYear: 125
        case .year: 250
        case .fiveYears: 260
        }
        let step: TimeInterval = switch range {
        case .day: 600
        case .week: 3600
        case .month, .halfYear, .year: 86_400
        case .fiveYears: 604_800
        }
        var generator = SeededGenerator(seed: UInt64(seed.secid.unicodeScalars.reduce(7) { $0 &* 31 &+ UInt64($1.value) }) &+ UInt64(range.interval))
        var closes: [Double] = [seed.price]
        for _ in 1..<count {
            let drift = (Double(generator.next() % 1000) / 1000 - 0.5) * seed.price * 0.018
            closes.append(max(seed.price * 0.3, closes[closes.count - 1] - drift))
        }
        closes.reverse()
        let start = now.addingTimeInterval(-step * Double(count))
        return closes.enumerated().map { index, close in
            let open = index == 0 ? close * 0.995 : closes[index - 1]
            let spread = seed.price * 0.004 * (1 + Double(generator.next() % 100) / 100)
            return Candle(
                open: open, close: close, high: max(open, close) + spread, low: min(open, close) - spread,
                volume: Double(1000 + generator.next() % 9000), begin: start.addingTimeInterval(step * Double(index))
            )
        }
    }

    public func search(query: String, start: Int, limit: Int) async throws -> Page<SearchHit> {
        try await prepare()
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard needle.count >= 2 else { return Page(items: [], start: start, hasMore: false) }
        let all = Self.seeds
            .filter { $0.secid.lowercased().contains(needle) || $0.short.lowercased().contains(needle) || $0.full.lowercased().contains(needle) }
            .map { SearchHit(secid: $0.secid, shortName: $0.short, fullName: $0.full, board: "TQBR") }
        let slice = Array(all.dropFirst(start).prefix(limit))
        return Page(items: slice, start: start, hasMore: start + slice.count < all.count)
    }
}

/// Small deterministic PRNG (SplitMix64).
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
