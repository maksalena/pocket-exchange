import Foundation
import CoreGraphics
import CoreKit

/// Which slice of the candle array is visible. Pure value type — all zoom/pan math lives here and is unit-tested.
public struct ChartViewport: Equatable, Sendable {
    public private(set) var total: Int
    public private(set) var visibleCount: Int
    /// Candles hidden to the right of the window; 0 means the latest candle touches the right edge.
    public private(set) var rightOffset: Double

    public static let minimumVisible = 10

    public init(total: Int) {
        self.total = max(0, total)
        visibleCount = self.total
        rightOffset = 0
    }

    public var minVisible: Int { min(Self.minimumVisible, total) }
    public var maxRightOffset: Double { Double(max(0, total - visibleCount)) }
    public var isZoomed: Bool { visibleCount < total || rightOffset > 0 }

    /// Indices of visible candles.
    public var range: Range<Int> {
        guard total > 0 else { return 0..<0 }
        let end = total - Int(rightOffset.rounded())
        let start = max(0, end - visibleCount)
        return start..<max(start, end)
    }

    /// Zooms around `anchor` (0 = left edge, 1 = right edge) so the candle under the fingers stays put.
    public mutating func zoom(scale: CGFloat, anchor: CGFloat) {
        guard total > 0, scale > 0 else { return }
        let anchor = Double(min(max(anchor, 0), 1))
        let newCount = min(max(Int((Double(visibleCount) / Double(scale)).rounded()), minVisible), total)
        let anchorFromRight = rightOffset + (1 - anchor) * Double(visibleCount)
        visibleCount = newCount
        rightOffset = anchorFromRight - (1 - anchor) * Double(newCount)
        clamp()
    }

    /// Positive `candles` moves back in time (content follows the finger to the right).
    public mutating func pan(by candles: Double) {
        rightOffset += candles
        clamp()
    }

    public mutating func reset() {
        visibleCount = total
        rightOffset = 0
    }

    private mutating func clamp() {
        rightOffset = min(max(rightOffset, 0), maxRightOffset)
    }
}

/// Maps prices and candle indices to points inside a plot rect.
public struct ChartScale: Equatable, Sendable {
    public let rect: CGRect
    public let minPrice: Double
    public let maxPrice: Double
    public let range: Range<Int>

    public init(candles: [Candle], range: Range<Int>, rect: CGRect, padding: Double = 0.08) {
        self.rect = rect
        self.range = range
        let visible = range.isEmpty ? [] : candles[range]
        var low = visible.map(\.low).min() ?? 0
        var high = visible.map(\.high).max() ?? 1
        if high - low < max(abs(high) * 0.0001, 1e-9) {
            let delta = max(abs(high) * 0.01, 0.01)
            low -= delta
            high += delta
        }
        let pad = (high - low) * padding
        minPrice = low - pad
        maxPrice = high + pad
    }

    public var candleWidth: CGFloat {
        range.isEmpty ? 0 : rect.width / CGFloat(range.count)
    }

    public var bodyWidth: CGFloat {
        max(1, min(candleWidth * 0.62, 14))
    }

    public func y(_ price: Double) -> CGFloat {
        let fraction = (price - minPrice) / (maxPrice - minPrice)
        return rect.maxY - CGFloat(fraction) * rect.height
    }

    public func price(atY y: CGFloat) -> Double {
        let fraction = Double((rect.maxY - y) / rect.height)
        return minPrice + fraction * (maxPrice - minPrice)
    }

    /// Center X of the candle at absolute index `index`.
    public func x(_ index: Int) -> CGFloat {
        rect.minX + (CGFloat(index - range.lowerBound) + 0.5) * candleWidth
    }

    /// Absolute candle index under a point, clamped to the visible range.
    public func index(atX x: CGFloat) -> Int? {
        guard !range.isEmpty else { return nil }
        let relative = Int(((x - rect.minX) / candleWidth).rounded(.down))
        return range.lowerBound + min(max(relative, 0), range.count - 1)
    }

    /// Round price levels for grid lines ("nice numbers": 1, 2, 2.5, 5 × 10ⁿ).
    public func ticks(count: Int = 4) -> [Double] {
        Self.niceTicks(min: minPrice, max: maxPrice, count: count)
    }

    /// Decimals needed to print tick values without trailing zeros (step 25 → 0, 2.5 → 1, 0.001 → 3).
    public static func decimals(for ticks: [Double]) -> Int {
        guard ticks.count > 1 else { return 2 }
        let step = abs(ticks[1] - ticks[0])
        var decimals = 0
        while decimals < 6 {
            let scaled = step * pow(10, Double(decimals))
            if abs(scaled - scaled.rounded()) < 1e-6 { break }
            decimals += 1
        }
        return decimals
    }

    public static func niceTicks(min low: Double, max high: Double, count: Int) -> [Double] {
        guard high > low, count >= 1 else { return [] }
        let rough = (high - low) / Double(count)
        let magnitude = pow(10, floor(log10(rough)))
        let normalized = rough / magnitude
        let step = ([1, 2, 2.5, 5, 10].min { abs($0 - normalized) < abs($1 - normalized) } ?? 1) * magnitude
        var value = ceil(low / step) * step
        var result: [Double] = []
        while value <= high + step * 1e-9, result.count < count * 3 {
            result.append((value / step).rounded() * step)
            value += step
        }
        return result
    }
}
