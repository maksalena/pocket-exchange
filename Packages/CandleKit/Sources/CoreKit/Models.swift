import Foundation

/// A tradable instrument on the Moscow Exchange (share, depositary receipt or ETF).
public struct Instrument: Hashable, Codable, Sendable {
    public let secid: String
    public let board: String
    public let shortName: String
    public let fullName: String
    public let lotSize: Int
    public let decimals: Int

    public init(secid: String, board: String, shortName: String, fullName: String, lotSize: Int, decimals: Int) {
        self.secid = secid
        self.board = board
        self.shortName = shortName
        self.fullName = fullName
        self.lotSize = lotSize
        self.decimals = decimals
    }
}

/// Market data snapshot for one instrument.
public struct Quote: Hashable, Codable, Sendable {
    public let secid: String
    public let last: Double?
    public let previousClose: Double?
    public let open: Double?
    public let high: Double?
    public let low: Double?
    /// Change vs previous close, in percent.
    public let changePercent: Double?
    /// Absolute change vs previous close.
    public let change: Double?
    /// Turnover today, RUB.
    public let turnover: Double?
    /// Volume today, pieces.
    public let volume: Double?
    public let updateTime: String?

    public init(
        secid: String, last: Double?, previousClose: Double?, open: Double? = nil, high: Double? = nil,
        low: Double? = nil, changePercent: Double? = nil, change: Double? = nil, turnover: Double? = nil,
        volume: Double? = nil, updateTime: String? = nil
    ) {
        self.secid = secid
        self.last = last
        self.previousClose = previousClose
        self.open = open
        self.high = high
        self.low = low
        self.changePercent = changePercent
        self.change = change
        self.turnover = turnover
        self.volume = volume
        self.updateTime = updateTime
    }

    /// Best available price: last trade, otherwise previous close.
    public var price: Double? { last ?? previousClose }

    /// Change in percent; computed from previous close when the exchange did not send it.
    public var effectiveChangePercent: Double? {
        if let changePercent { return changePercent }
        guard let last, let previousClose, previousClose != 0 else { return nil }
        return (last - previousClose) / previousClose * 100
    }
}

/// Instrument together with its latest quote.
public struct MarketItem: Hashable, Codable, Sendable, Identifiable {
    public let instrument: Instrument
    public var quote: Quote

    public var id: String { instrument.secid }

    public init(instrument: Instrument, quote: Quote) {
        self.instrument = instrument
        self.quote = quote
    }
}

/// Exchange index (IMOEX, RGBI, …).
public struct MarketIndex: Hashable, Codable, Sendable, Identifiable {
    public let secid: String
    public let name: String
    public let value: Double?
    public let changePercent: Double?

    public var id: String { secid }

    public init(secid: String, name: String, value: Double?, changePercent: Double?) {
        self.secid = secid
        self.name = name
        self.value = value
        self.changePercent = changePercent
    }
}

/// OHLCV candle.
public struct Candle: Hashable, Codable, Sendable {
    public let open: Double
    public let close: Double
    public let high: Double
    public let low: Double
    public let volume: Double
    public let begin: Date

    public init(open: Double, close: Double, high: Double, low: Double, volume: Double, begin: Date) {
        self.open = open
        self.close = close
        self.high = high
        self.low = low
        self.volume = volume
        self.begin = begin
    }

    public var isBullish: Bool { close >= open }
}

/// Lightweight search hit.
public struct SearchHit: Hashable, Codable, Sendable, Identifiable {
    public let secid: String
    public let shortName: String
    public let fullName: String
    public let board: String

    public var id: String { secid + "@" + board }

    public init(secid: String, shortName: String, fullName: String, board: String) {
        self.secid = secid
        self.shortName = shortName
        self.fullName = fullName
        self.board = board
    }
}

/// One page of paginated results.
public struct Page<Item: Sendable & Hashable>: Sendable, Hashable {
    public let items: [Item]
    public let start: Int
    public let hasMore: Bool

    public init(items: [Item], start: Int, hasMore: Bool) {
        self.items = items
        self.start = start
        self.hasMore = hasMore
    }

    public var nextStart: Int { start + items.count }
}

/// Whether data came straight from the network or from the offline cache.
public enum Freshness: Hashable, Sendable {
    case live
    case cached(savedAt: Date)

    public var isCached: Bool {
        if case .cached = self { return true }
        return false
    }
}

/// A value plus information about where it came from.
public struct Loaded<Value: Sendable>: Sendable {
    public let value: Value
    public let freshness: Freshness

    public init(value: Value, freshness: Freshness) {
        self.value = value
        self.freshness = freshness
    }
}

/// Position in the demo portfolio.
public struct Position: Hashable, Codable, Sendable, Identifiable {
    public let id: UUID
    public let secid: String
    public let board: String
    public let shortName: String
    public var quantity: Decimal
    public var averagePrice: Decimal
    public let createdAt: Date
    /// Lot size at the time of purchase (validation when editing). Optional for forward compatibility.
    public var lotSize: Int?

    public init(
        id: UUID = UUID(), secid: String, board: String, shortName: String,
        quantity: Decimal, averagePrice: Decimal, createdAt: Date = Date(), lotSize: Int? = nil
    ) {
        self.id = id
        self.secid = secid
        self.board = board
        self.shortName = shortName
        self.quantity = quantity
        self.averagePrice = averagePrice
        self.createdAt = createdAt
        self.lotSize = lotSize
    }
}

/// Reference to an instrument used by watchlist and quote polling.
public struct InstrumentRef: Hashable, Codable, Sendable {
    public let secid: String
    public let board: String

    public init(secid: String, board: String) {
        self.secid = secid
        self.board = board
    }
}

public extension Instrument {
    var ref: InstrumentRef { InstrumentRef(secid: secid, board: board) }
}
