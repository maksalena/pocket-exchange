import Foundation

public extension Position {
    /// Combines two buys of the same instrument: quantities add up, price becomes the weighted average.
    func merged(with other: Position) -> Position {
        let totalQuantity = quantity + other.quantity
        guard totalQuantity > 0 else { return self }
        var average = (quantity * averagePrice + other.quantity * other.averagePrice) / totalQuantity
        var rounded = Decimal()
        NSDecimalRound(&rounded, &average, 6, .plain)
        var result = self
        result.quantity = totalQuantity
        result.averagePrice = rounded
        return result
    }
}
