import XCTest
import CoreKit
@testable import ChartKit

final class ChartViewportTests: XCTestCase {
    func testInitialViewportShowsEverything() {
        let viewport = ChartViewport(total: 100)
        XCTAssertEqual(viewport.range, 0..<100)
        XCTAssertFalse(viewport.isZoomed)
        XCTAssertEqual(ChartViewport(total: 0).range, 0..<0)
    }

    func testZoomAtRightEdgeKeepsLatestCandle() {
        var viewport = ChartViewport(total: 100)
        viewport.zoom(scale: 2, anchor: 1)
        XCTAssertEqual(viewport.range, 50..<100)
        XCTAssertTrue(viewport.isZoomed)
    }

    func testZoomKeepsAnchorCandleInPlace() {
        var viewport = ChartViewport(total: 100)
        viewport.zoom(scale: 2, anchor: 0.5) // candle 50 sits in the middle
        XCTAssertEqual(viewport.visibleCount, 50)
        XCTAssertEqual(viewport.range, 25..<75)
    }

    func testZoomIsClampedToMinimumAndTotal() {
        var viewport = ChartViewport(total: 100)
        viewport.zoom(scale: 1000, anchor: 1)
        XCTAssertEqual(viewport.visibleCount, ChartViewport.minimumVisible)
        viewport.zoom(scale: 0.001, anchor: 1)
        XCTAssertEqual(viewport.visibleCount, 100)
        XCTAssertEqual(viewport.rightOffset, 0)

        var small = ChartViewport(total: 4)
        small.zoom(scale: 10, anchor: 1)
        XCTAssertEqual(small.visibleCount, 4)
    }

    func testPanIsClamped() {
        var viewport = ChartViewport(total: 100)
        viewport.zoom(scale: 4, anchor: 1)
        viewport.pan(by: 10)
        XCTAssertEqual(viewport.range, 65..<90)
        viewport.pan(by: 1_000)
        XCTAssertEqual(viewport.range, 0..<25)
        viewport.pan(by: -5_000)
        XCTAssertEqual(viewport.range, 75..<100)
        viewport.reset()
        XCTAssertEqual(viewport.range, 0..<100)
    }
}

final class ChartScaleTests: XCTestCase {
    private func candles(_ closes: [Double]) -> [Candle] {
        closes.enumerated().map { index, close in
            Candle(open: close, close: close, high: close + 1, low: close - 1, volume: 1, begin: Date(timeIntervalSince1970: Double(index)))
        }
    }

    func testPriceMappingInvertsY() throws {
        let scale = ChartScale(candles: candles([10, 20]), range: 0..<2, rect: CGRect(x: 0, y: 0, width: 100, height: 100), padding: 0)
        XCTAssertEqual(scale.minPrice, 9)
        XCTAssertEqual(scale.maxPrice, 21)
        XCTAssertEqual(scale.y(21), 0, accuracy: 1e-9)
        XCTAssertEqual(scale.y(9), 100, accuracy: 1e-9)
        XCTAssertEqual(scale.price(atY: 50), 15, accuracy: 1e-9)
    }

    func testOnlyVisibleCandlesDefineScale() {
        let all = candles([1, 2, 100, 3])
        let scale = ChartScale(candles: all, range: 0..<2, rect: CGRect(x: 0, y: 0, width: 100, height: 100), padding: 0)
        XCTAssertEqual(scale.maxPrice, 3)
    }

    func testFlatSeriesGetsNonZeroRange() {
        let flat = [Candle(open: 5, close: 5, high: 5, low: 5, volume: 0, begin: Date())]
        let scale = ChartScale(candles: flat, range: 0..<1, rect: CGRect(x: 0, y: 0, width: 10, height: 10))
        XCTAssertLessThan(scale.minPrice, 5)
        XCTAssertGreaterThan(scale.maxPrice, 5)
        XCTAssertTrue(scale.y(5).isFinite)
    }

    func testIndexAndXAreConsistent() throws {
        let scale = ChartScale(candles: candles(Array(repeating: 1, count: 20)), range: 10..<20, rect: CGRect(x: 0, y: 0, width: 100, height: 50))
        XCTAssertEqual(scale.candleWidth, 10)
        XCTAssertEqual(scale.x(10), 5)
        XCTAssertEqual(scale.index(atX: 5), 10)
        XCTAssertEqual(scale.index(atX: 99), 19)
        XCTAssertEqual(scale.index(atX: -50), 10)
        XCTAssertEqual(scale.index(atX: 5_000), 19)
        XCTAssertEqual(scale.bodyWidth, 6.2, accuracy: 0.001)
    }

    func testNiceTicks() {
        XCTAssertEqual(ChartScale.niceTicks(min: 0, max: 100, count: 4), [0, 25, 50, 75, 100])
        XCTAssertEqual(ChartScale.niceTicks(min: 263.1, max: 274.9, count: 4), [265, 267.5, 270, 272.5])
        let small = ChartScale.niceTicks(min: 2.1611, max: 2.1642, count: 4)
        XCTAssertFalse(small.isEmpty)
        XCTAssertTrue(small.allSatisfy { $0 >= 2.1611 && $0 <= 2.1642 })
        XCTAssertTrue(ChartScale.niceTicks(min: 5, max: 5, count: 4).isEmpty)
        XCTAssertEqual(ChartScale.decimals(for: [0, 25, 50]), 0)
        XCTAssertEqual(ChartScale.decimals(for: [265, 267.5]), 1)
        XCTAssertEqual(ChartScale.decimals(for: small), 3)
    }
}

@MainActor
final class CandleChartViewTests: XCTestCase {
    func testRendersWithoutCrashAndExposesAccessibility() {
        let chart = CandleChartView(frame: CGRect(x: 0, y: 0, width: 360, height: 240))
        let candles = (0..<50).map { (i: Int) -> Candle in
            let base = 100 + Double(i)
            return Candle(open: base, close: base + 1, high: base + 2, low: base - 1, volume: 10, begin: Date(timeIntervalSince1970: Double(i) * 60))
        }
        chart.setCandles(candles, animated: false)
        chart.layoutIfNeeded()
        XCTAssertEqual(chart.viewport.range, 0..<50)
        XCTAssertEqual(chart.accessibilityLabel, "График цены")
        XCTAssertTrue(chart.accessibilityValue?.contains("+") ?? false)
        chart.style = .line
        chart.setCandles([], animated: false)
        XCTAssertEqual(chart.accessibilityLabel, "График: нет данных")
    }

    func testDrawingPerformanceForFiveYears() {
        let chart = CandleChartView(frame: CGRect(x: 0, y: 0, width: 390, height: 260))
        let candles = (0..<1_300).map { i in
            Candle(open: 100, close: 100 + sin(Double(i)), high: 102, low: 98, volume: 1, begin: Date(timeIntervalSince1970: Double(i)))
        }
        measure {
            chart.setCandles(candles, animated: false)
        }
    }
}
