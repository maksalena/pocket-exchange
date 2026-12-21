import Foundation

/// Valuation of one position.
public struct PositionValuation: Equatable, Sendable, Identifiable {
    public let position: Position
    /// Current price, nil when no quote is available yet (valued at cost then).
    public let price: Decimal?
    public let marketValue: Decimal
    public let cost: Decimal
    public let profit: Decimal
    public let profitPercent: Decimal
    public let dayChange: Decimal
    /// Share of the portfolio value, 0…1.
    public let weight: Decimal

    public var id: UUID { position.id }
}

/// Totals for the whole portfolio.
public struct PortfolioSummary: Equatable, Sendable {
    public let value: Decimal
    public let cost: Decimal
    public let profit: Decimal
    public let profitPercent: Decimal
    public let dayChange: Decimal
    public let dayChangePercent: Decimal
    public let positions: [PositionValuation]

    public static let empty = PortfolioSummary(value: 0, cost: 0, profit: 0, profitPercent: 0, dayChange: 0, dayChangePercent: 0, positions: [])
}

/// Pure money math in `Decimal` — no floating point drift in sums shown to the user.
public enum PortfolioCalculator {
    private struct RawValuation {
        let position: Position
        let price: Decimal?
        let value: Decimal
        let cost: Decimal
        let day: Decimal
    }

    public static func summarize(_ positions: [Position], quotes: [String: Quote]) -> PortfolioSummary {
        guard !positions.isEmpty else { return .empty }
        let raw = positions.map { position -> RawValuation in
            let quote = quotes[position.secid]
            let price = quote?.price.map(Decimal.init(price:))
            let value = position.quantity * (price ?? position.averagePrice)
            let cost = position.quantity * position.averagePrice
            var day: Decimal = 0
            if let last = quote?.last, let previous = quote?.previousClose {
                day = position.quantity * (Decimal(price: last) - Decimal(price: previous))
            }
            return RawValuation(position: position, price: price, value: value, cost: cost, day: day)
        }
        let totalValue = raw.reduce(Decimal(0)) { $0 + $1.value }
        let totalCost = raw.reduce(Decimal(0)) { $0 + $1.cost }
        let totalDay = raw.reduce(Decimal(0)) { $0 + $1.day }

        let valuations = raw.map { item in
            let (value, cost, day) = (item.value, item.cost, item.day)
            return PositionValuation(
                position: item.position,
                price: item.price,
                marketValue: round(value),
                cost: round(cost),
                profit: round(value - cost),
                profitPercent: percent(value - cost, of: cost),
                dayChange: round(day),
                weight: totalValue > 0 ? round(value / totalValue, scale: 4) : 0
            )
        }
        .sorted { $0.marketValue > $1.marketValue }

        return PortfolioSummary(
            value: round(totalValue),
            cost: round(totalCost),
            profit: round(totalValue - totalCost),
            profitPercent: percent(totalValue - totalCost, of: totalCost),
            dayChange: round(totalDay),
            dayChangePercent: percent(totalDay, of: totalValue - totalDay),
            positions: valuations
        )
    }

    static func percent(_ part: Decimal, of whole: Decimal) -> Decimal {
        guard whole != 0 else { return 0 }
        return round(part / whole * 100)
    }

    static func round(_ value: Decimal, scale: Int = 2) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, scale, .plain)
        return result
    }
}

/// Validation of the "add / edit position" form.
public enum PositionInput {
    public enum Issue: Error, Equatable, Sendable {
        case quantityMissing
        case quantityNotPositive
        case notMultipleOfLot(Int)
        case priceMissing
        case priceNotPositive

        public var message: String {
            switch self {
            case .quantityMissing: "Укажите количество"
            case .quantityNotPositive: "Количество должно быть больше нуля"
            case .notMultipleOfLot(let lot): "Количество должно быть кратно лоту — \(lot) шт."
            case .priceMissing: "Укажите цену покупки"
            case .priceNotPositive: "Цена должна быть больше нуля"
            }
        }
    }

    public static func validate(quantity: String, price: String, lotSize: Int) -> Result<(Decimal, Decimal), Issue> {
        guard !quantity.trimmingCharacters(in: .whitespaces).isEmpty else { return .failure(.quantityMissing) }
        guard let qty = Format.parseDecimal(quantity), qty > 0 else { return .failure(.quantityNotPositive) }
        if lotSize > 1 {
            let lots = qty / Decimal(lotSize)
            var input = lots
            var whole = Decimal()
            NSDecimalRound(&whole, &input, 0, .down)
            if whole != lots { return .failure(.notMultipleOfLot(lotSize)) }
        }
        guard !price.trimmingCharacters(in: .whitespaces).isEmpty else { return .failure(.priceMissing) }
        guard let value = Format.parseDecimal(price), value > 0 else { return .failure(.priceNotPositive) }
        return .success((qty, value))
    }
}
