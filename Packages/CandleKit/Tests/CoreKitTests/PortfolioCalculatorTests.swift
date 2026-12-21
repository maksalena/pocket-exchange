import XCTest
@testable import CoreKit

final class PortfolioCalculatorTests: XCTestCase {
    private func position(_ secid: String, qty: Decimal, avg: Decimal) -> Position {
        Position(secid: secid, board: "TQBR", shortName: secid, quantity: qty, averagePrice: avg)
    }

    func testEmptyPortfolio() {
        XCTAssertEqual(PortfolioCalculator.summarize([], quotes: [:]), .empty)
    }

    func testTotalsProfitAndWeights() throws {
        let positions = [position("SBER", qty: 10, avg: 250), position("GAZP", qty: 100, avg: 100)]
        let quotes = [
            "SBER": Quote(secid: "SBER", last: 273.54, previousClose: 270.06),
            "GAZP": Quote(secid: "GAZP", last: 87.64, previousClose: 89.82),
        ]
        let summary = PortfolioCalculator.summarize(positions, quotes: quotes)
        // SBER: 10 × 273.54 = 2735.40, cost 2500 → +235.40
        // GAZP: 100 × 87.64 = 8764.00, cost 10000 → −1236.00
        XCTAssertEqual(summary.value, Decimal(string: "11499.4"))
        XCTAssertEqual(summary.cost, 12500)
        XCTAssertEqual(summary.profit, Decimal(string: "-1000.6"))
        XCTAssertEqual(summary.profitPercent, Decimal(string: "-8.0"))   // −1000.6 / 12500 = −8.0048 %
        // Day: 10 × 3.48 + 100 × (−2.18) = 34.8 − 218 = −183.2
        XCTAssertEqual(summary.dayChange, Decimal(string: "-183.2"))
        // −183.2 / (11499.4 + 183.2) = −1.568 %
        XCTAssertEqual(summary.dayChangePercent, Decimal(string: "-1.57"))

        XCTAssertEqual(summary.positions.map(\.position.secid), ["GAZP", "SBER"], "sorted by value")
        let sber = try XCTUnwrap(summary.positions.last)
        XCTAssertEqual(sber.profit, Decimal(string: "235.4"))
        XCTAssertEqual(sber.profitPercent, Decimal(string: "9.42"))
        XCTAssertEqual(sber.weight, Decimal(string: "0.2379"))
        XCTAssertEqual(summary.positions.reduce(Decimal(0)) { $0 + $1.weight }, 1)
    }

    func testMissingQuoteValuesAtCost() {
        let summary = PortfolioCalculator.summarize([position("NEW", qty: 3, avg: Decimal(string: "33.33")!)], quotes: [:])
        XCTAssertEqual(summary.value, Decimal(string: "99.99"))
        XCTAssertEqual(summary.profit, 0)
        XCTAssertEqual(summary.dayChange, 0)
        XCTAssertNil(summary.positions[0].price)
    }

    func testNoFloatingPointDrift() {
        let positions = (0..<10).map { _ in position("X\(UUID().uuidString)", qty: 1, avg: Decimal(string: "0.1")!) }
        XCTAssertEqual(PortfolioCalculator.summarize(positions, quotes: [:]).value, 1)
    }
}

final class PositionInputTests: XCTestCase {
    func testValidInput() throws {
        let (qty, price) = try PositionInput.validate(quantity: "20", price: "87,64", lotSize: 10).get()
        XCTAssertEqual(qty, 20)
        XCTAssertEqual(price, Decimal(string: "87.64"))
    }

    func testIssues() {
        XCTAssertEqual(issue("", "1", lot: 1), .quantityMissing)
        XCTAssertEqual(issue("0", "1", lot: 1), .quantityNotPositive)
        XCTAssertEqual(issue("abc", "1", lot: 1), .quantityNotPositive)
        XCTAssertEqual(issue("15", "1", lot: 10), .notMultipleOfLot(10))
        XCTAssertEqual(issue("10", "", lot: 10), .priceMissing)
        XCTAssertEqual(issue("10", "0", lot: 10), .priceNotPositive)
        XCTAssertEqual(PositionInput.Issue.notMultipleOfLot(10).message, "Количество должно быть кратно лоту — 10 шт.")
    }

    func testFractionalQuantityAllowedForLotOne() throws {
        XCTAssertNoThrow(try PositionInput.validate(quantity: "1,5", price: "100", lotSize: 1).get())
    }

    private func issue(_ quantity: String, _ price: String, lot: Int) -> PositionInput.Issue? {
        if case .failure(let issue) = PositionInput.validate(quantity: quantity, price: price, lotSize: lot) { return issue }
        return nil
    }
}
