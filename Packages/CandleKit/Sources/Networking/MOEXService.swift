import Foundation
import CoreKit

/// Raw market data API (no caching). `MarketRepository` adds cache and offline fallback on top.
public protocol MarketDataService: Sendable {
    func shares(board: String) async throws -> [MarketItem]
    func quotes(for refs: [InstrumentRef]) async throws -> [MarketItem]
    func indices(_ secids: [String]) async throws -> [MarketIndex]
    func candles(secid: String, board: String, range: ChartRange, now: Date) async throws -> [Candle]
    func search(query: String, start: Int, limit: Int) async throws -> Page<SearchHit>
}

public final class MOEXService: MarketDataService {
    public static let defaultIndices = ["IMOEX", "MOEX10", "MOEXFN", "MOEXOG", "RGBI"]
    static let candlePageSize = 500

    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    // MARK: Endpoints

    static func securitiesEndpoint(board: String, secids: [String]? = nil) -> Endpoint {
        var query = [
            URLQueryItem(name: "iss.only", value: "securities,marketdata"),
            URLQueryItem(name: "securities.columns", value: "SECID,BOARDID,SHORTNAME,SECNAME,PREVPRICE,LOTSIZE,DECIMALS"),
            URLQueryItem(name: "marketdata.columns", value: "SECID,LAST,OPEN,HIGH,LOW,LASTTOPREVPRICE,CHANGE,VALTODAY,VOLTODAY,UPDATETIME"),
        ]
        if let secids { query.append(URLQueryItem(name: "securities", value: secids.joined(separator: ","))) }
        return Endpoint(path: "engines/stock/markets/shares/boards/\(board)/securities.json", query: query)
    }

    static func indicesEndpoint(_ secids: [String]) -> Endpoint {
        Endpoint(path: "engines/stock/markets/index/boards/SNDX/securities.json", query: [
            URLQueryItem(name: "iss.only", value: "securities,marketdata"),
            URLQueryItem(name: "securities", value: secids.joined(separator: ",")),
            URLQueryItem(name: "securities.columns", value: "SECID,SHORTNAME,NAME"),
            URLQueryItem(name: "marketdata.columns", value: "SECID,CURRENTVALUE,LASTCHANGEPRC"),
        ])
    }

    static func candlesEndpoint(secid: String, board: String, interval: Int, from: Date, start: Int) -> Endpoint {
        Endpoint(path: "engines/stock/markets/shares/boards/\(board)/securities/\(secid)/candles.json", query: [
            URLQueryItem(name: "interval", value: String(interval)),
            URLQueryItem(name: "from", value: ISSDate.string(from)),
            URLQueryItem(name: "start", value: String(start)),
        ])
    }

    static func searchEndpoint(query: String, start: Int, limit: Int) -> Endpoint {
        Endpoint(path: "securities.json", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "engine", value: "stock"),
            URLQueryItem(name: "market", value: "shares"),
            URLQueryItem(name: "is_trading", value: "1"),
            URLQueryItem(name: "start", value: String(start)),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "securities.columns", value: "secid,shortname,name,primary_boardid"),
        ])
    }

    // MARK: Mapping

    static func marketItems(from document: ISSDocument, defaultBoard: String) throws -> [MarketItem] {
        let quotes = Dictionary(
            try document.table("marketdata").rows.compactMap { row -> (String, ISSRow)? in
                guard let secid = row.string("SECID") else { return nil }
                return (secid, row)
            },
            uniquingKeysWith: { first, _ in first }
        )
        return try document.table("securities").rows.compactMap { row in
            guard let secid = row.string("SECID") else { return nil }
            let instrument = Instrument(
                secid: secid,
                board: row.string("BOARDID") ?? defaultBoard,
                shortName: row.string("SHORTNAME") ?? secid,
                fullName: row.string("SECNAME") ?? row.string("SHORTNAME") ?? secid,
                lotSize: row.int("LOTSIZE") ?? 1,
                decimals: row.int("DECIMALS") ?? 2
            )
            let market = quotes[secid]
            let quote = Quote(
                secid: secid,
                last: market?.double("LAST"),
                previousClose: row.double("PREVPRICE"),
                open: market?.double("OPEN"),
                high: market?.double("HIGH"),
                low: market?.double("LOW"),
                changePercent: market?.double("LASTTOPREVPRICE"),
                change: market?.double("CHANGE"),
                turnover: market?.double("VALTODAY"),
                volume: market?.double("VOLTODAY"),
                updateTime: market?.string("UPDATETIME")
            )
            return MarketItem(instrument: instrument, quote: quote)
        }
    }

    static func indices(from document: ISSDocument) throws -> [MarketIndex] {
        let names = Dictionary(
            try document.table("securities").rows.compactMap { row -> (String, String)? in
                guard let secid = row.string("SECID") else { return nil }
                return (secid, row.string("SHORTNAME") ?? row.string("NAME") ?? secid)
            },
            uniquingKeysWith: { first, _ in first }
        )
        return try document.table("marketdata").rows.compactMap { row in
            guard let secid = row.string("SECID") else { return nil }
            return MarketIndex(secid: secid, name: names[secid] ?? secid, value: row.double("CURRENTVALUE"), changePercent: row.double("LASTCHANGEPRC"))
        }
    }

    static func candles(from document: ISSDocument) throws -> [Candle] {
        try document.table("candles").rows.compactMap { row in
            guard let open = row.double("open"), let close = row.double("close"),
                  let high = row.double("high"), let low = row.double("low"),
                  let beginText = row.string("begin"), let begin = ISSDate.parse(beginText) else { return nil }
            return Candle(open: open, close: close, high: high, low: low, volume: row.double("volume") ?? 0, begin: begin)
        }
    }

    static func searchHits(from document: ISSDocument) throws -> [SearchHit] {
        try document.table("securities").rows.compactMap { row in
            guard let secid = row.string("secid"), let board = row.string("primary_boardid") else { return nil }
            return SearchHit(secid: secid, shortName: row.string("shortname") ?? secid, fullName: row.string("name") ?? secid, board: board)
        }
    }

    // MARK: MarketDataService

    public func shares(board: String) async throws -> [MarketItem] {
        try Self.marketItems(from: await client.document(Self.securitiesEndpoint(board: board)), defaultBoard: board)
    }

    public func quotes(for refs: [InstrumentRef]) async throws -> [MarketItem] {
        let byBoard = Dictionary(grouping: refs, by: \.board)
        return try await withThrowingTaskGroup(of: [MarketItem].self) { group in
            for (board, refs) in byBoard {
                group.addTask {
                    let endpoint = Self.securitiesEndpoint(board: board, secids: refs.map(\.secid))
                    return try Self.marketItems(from: await self.client.document(endpoint), defaultBoard: board)
                }
            }
            var result: [MarketItem] = []
            for try await items in group { result += items }
            return result
        }
    }

    public func indices(_ secids: [String]) async throws -> [MarketIndex] {
        let items = try Self.indices(from: await client.document(Self.indicesEndpoint(secids)))
        let order = Dictionary(uniqueKeysWithValues: secids.enumerated().map { ($1, $0) })
        return items.sorted { (order[$0.secid] ?? .max) < (order[$1.secid] ?? .max) }
    }

    /// Loads candles page by page (ISS returns at most 500 per request).
    public func candles(secid: String, board: String, range: ChartRange, now: Date) async throws -> [Candle] {
        let from = range.from(now: now)
        var all: [Candle] = []
        var start = 0
        while true {
            let endpoint = Self.candlesEndpoint(secid: secid, board: board, interval: range.interval, from: from, start: start)
            let page = try Self.candles(from: await client.document(endpoint))
            all += page
            guard page.count >= Self.candlePageSize, all.count < 5_000 else { break }
            start += page.count
        }
        return range.trim(all)
    }

    public func search(query: String, start: Int, limit: Int) async throws -> Page<SearchHit> {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return Page(items: [], start: start, hasMore: false) }
        let hits = try Self.searchHits(from: await client.document(Self.searchEndpoint(query: trimmed, start: start, limit: limit)))
        return Page(items: hits, start: start, hasMore: hits.count >= limit)
    }
}
