import XCTest
@testable import CoreKit

final class FormatTests: XCTestCase {
    func testPriceUsesRussianSeparatorsAndDecimals() {
        XCTAssertEqual(Format.price(273.69, decimals: 2).normalizedSpaces, "273,69 ₽")
        XCTAssertEqual(Format.price(1234.5, decimals: 1).normalizedSpaces, "1 234,5 ₽")
        XCTAssertEqual(Format.price(nil), "—")
        XCTAssertEqual(Format.price(0.012345, decimals: 6, currency: false), "0,012345")
    }

    func testPercentHasSignAndTwoDecimals() {
        XCTAssertEqual(Format.percent(1.234).normalizedSpaces, "+1,23 %")
        XCTAssertEqual(Format.percent(-0.456).normalizedSpaces, "−0,46 %")
        XCTAssertEqual(Format.percent(0.001).normalizedSpaces, "0,00 %")
        XCTAssertEqual(Format.percent(nil as Double?), "—")
        XCTAssertEqual(Format.percent(Double.nan), "—")
    }

    func testCompactMoney() {
        XCTAssertEqual(Format.compactMoney(1_234_000_000).normalizedSpaces, "1,2 млрд ₽")
        XCTAssertEqual(Format.compactMoney(345_600_000).normalizedSpaces, "345,6 млн ₽")
        XCTAssertEqual(Format.compactMoney(12_300).normalizedSpaces, "12,3 тыс. ₽")
        XCTAssertEqual(Format.compactMoney(512).normalizedSpaces, "512 ₽")
    }

    func testSignedMoney() {
        XCTAssertEqual(Format.signedMoney(Decimal(string: "1234.5")!).normalizedSpaces, "+1 234,50 ₽")
        XCTAssertEqual(Format.signedMoney(Decimal(string: "-560")!).normalizedSpaces, "−560,00 ₽")
        XCTAssertEqual(Format.signedMoney(0).normalizedSpaces, "0,00 ₽")
    }

    func testParseDecimalAcceptsCommaAndSpaces() {
        XCTAssertEqual(Format.parseDecimal("1 234,5"), Decimal(string: "1234.5"))
        XCTAssertEqual(Format.parseDecimal("10"), 10)
        XCTAssertEqual(Format.parseDecimal("0.25"), Decimal(string: "0.25"))
        XCTAssertNil(Format.parseDecimal(""))
        XCTAssertNil(Format.parseDecimal("1,2,3"))
        XCTAssertNil(Format.parseDecimal("abc"))
        XCTAssertNil(Format.parseDecimal("-5"))
    }

    func testDecimalFromPriceIsExact() {
        XCTAssertEqual(Decimal(price: 273.69), Decimal(string: "273.69"))
        XCTAssertEqual(Decimal(price: 0.1) + Decimal(price: 0.2), Decimal(string: "0.3"))
    }
}

final class ModelTests: XCTestCase {
    func testQuotePriceFallsBackToPreviousClose() {
        XCTAssertEqual(Quote(secid: "A", last: nil, previousClose: 10).price, 10)
        XCTAssertEqual(Quote(secid: "A", last: 11, previousClose: 10).price, 11)
    }

    func testEffectiveChangePercentComputedWhenMissing() throws {
        let quote = Quote(secid: "A", last: 110, previousClose: 100)
        XCTAssertEqual(try XCTUnwrap(quote.effectiveChangePercent), 10, accuracy: 0.0001)
        XCTAssertEqual(Quote(secid: "A", last: 1, previousClose: 1, changePercent: -2.5).effectiveChangePercent, -2.5)
        XCTAssertNil(Quote(secid: "A", last: 1, previousClose: 0).effectiveChangePercent)
    }

    func testPageNextStart() {
        let page = Page(items: [1, 2, 3], start: 20, hasMore: true)
        XCTAssertEqual(page.nextStart, 23)
    }

    func testDayRangeKeepsOnlyLastSession() {
        let calendar = Calendar.moscow
        let friday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 10))!
        let monday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 10))!
        let candles = [friday, monday, monday.addingTimeInterval(600)].map {
            Candle(open: 1, close: 1, high: 1, low: 1, volume: 1, begin: $0)
        }
        XCTAssertEqual(ChartRange.day.trim(candles).count, 2)
        XCTAssertEqual(ChartRange.month.trim(candles).count, 3)
    }

    func testRangeFromDates() {
        let calendar = Calendar.moscow
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21))!
        XCTAssertEqual(calendar.dateComponents([.month], from: ChartRange.halfYear.from(now: now), to: now).month, 6)
        XCTAssertEqual(calendar.dateComponents([.year], from: ChartRange.fiveYears.from(now: now), to: now).year, 5)
        XCTAssertEqual(ChartRange.allCases.map(\.title), ["1Д", "1Н", "1М", "6М", "1Г", "5Л"])
    }
}

extension String {
    /// Formatters emit narrow no-break spaces; tests compare with plain spaces.
    var normalizedSpaces: String {
        replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }
}
