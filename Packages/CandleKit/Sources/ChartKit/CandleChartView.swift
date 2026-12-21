import UIKit
import CoreKit
import DesignSystem

/// Candlestick / line chart drawn with CAShapeLayers (no third-party libraries).
///
/// Gestures: pinch — zoom around the fingers, pan — scroll history, long press — crosshair with OHLC,
/// double tap — reset zoom.
public final class CandleChartView: UIView {
    public enum Style: Int, Sendable {
        case candles
        case line
    }

    public var style: Style = .candles {
        didSet { if oldValue != style { redraw(animated: true) } }
    }

    /// Price decimals used for axis labels and the tooltip.
    public var decimals = 2
    /// Intraday ranges show time in the tooltip, daily ranges show the date.
    public var showsTime = false
    /// Called with the candle under the crosshair (nil when the crosshair disappears).
    public var onInspect: ((Candle?) -> Void)?

    public private(set) var candles: [Candle] = []
    public private(set) var viewport = ChartViewport(total: 0)

    private let gridLayer = CAShapeLayer()
    private let upWicks = CAShapeLayer()
    private let downWicks = CAShapeLayer()
    private let upBodies = CAShapeLayer()
    private let downBodies = CAShapeLayer()
    private let lineLayer = CAShapeLayer()
    private let fillLayer = CAGradientLayer()
    private let fillMask = CAShapeLayer()
    private let lastPriceLine = CAShapeLayer()
    private let crosshairLayer = CAShapeLayer()
    private var axisLabels: [UILabel] = []
    private let lastPriceLabel = PaddedLabel()
    private let tooltip = ChartTooltip()
    private let emptyLabel = UILabel()

    private let axisWidth: CGFloat = 56
    private let plotInsets = UIEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
    private var pinchStartViewport: ChartViewport?
    private var panStartViewport: ChartViewport?

    override public init(frame: CGRect) {
        super.init(frame: frame)
        setUpLayers()
        setUpGestures()
        isAccessibilityElement = true
        accessibilityIdentifier = "detail.chart"
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: Public API

    public func setCandles(_ candles: [Candle], animated: Bool) {
        self.candles = candles
        viewport = ChartViewport(total: candles.count)
        hideCrosshair()
        redraw(animated: animated)
        updateAccessibility()
    }

    public func resetZoom() {
        viewport.reset()
        redraw(animated: true)
    }

    // MARK: Setup

    private func setUpLayers() {
        gridLayer.lineWidth = 1 / UIScreen.main.scale
        gridLayer.lineDashPattern = [2, 3]
        gridLayer.fillColor = nil
        [upWicks, downWicks].forEach {
            $0.lineWidth = 1
            $0.fillColor = nil
        }
        lineLayer.lineWidth = 2
        lineLayer.fillColor = nil
        lineLayer.lineJoin = .round
        lineLayer.lineCap = .round
        fillLayer.mask = fillMask
        fillLayer.startPoint = CGPoint(x: 0.5, y: 0)
        fillLayer.endPoint = CGPoint(x: 0.5, y: 1)
        lastPriceLine.lineWidth = 1
        lastPriceLine.lineDashPattern = [3, 3]
        lastPriceLine.fillColor = nil
        crosshairLayer.lineWidth = 1
        crosshairLayer.fillColor = nil
        crosshairLayer.isHidden = true

        for layer in [gridLayer, fillLayer, upWicks, downWicks, upBodies, downBodies, lineLayer, lastPriceLine, crosshairLayer] as [CALayer] {
            self.layer.addSublayer(layer)
        }

        lastPriceLabel.font = Theme.Font.captionNumber
        lastPriceLabel.textColor = .white
        lastPriceLabel.layer.cornerRadius = 4
        lastPriceLabel.layer.masksToBounds = true
        addSubview(lastPriceLabel)

        tooltip.isHidden = true
        addSubview(tooltip)

        emptyLabel.text = "Нет сделок за период"
        emptyLabel.font = Theme.Font.subheadline
        emptyLabel.textColor = Theme.Color.textSecondary
        emptyLabel.isHidden = true
        addSubview(emptyLabel)
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        applyColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: CandleChartView, _: UITraitCollection) in
            view.applyColors()
            view.redraw(animated: false)
        }
    }

    private func applyColors() {
        let up = Theme.Color.up.resolvedColor(with: traitCollection).cgColor
        let down = Theme.Color.down.resolvedColor(with: traitCollection).cgColor
        gridLayer.strokeColor = Theme.Color.separator.resolvedColor(with: traitCollection).cgColor
        upWicks.strokeColor = up
        upBodies.fillColor = up
        downWicks.strokeColor = down
        downBodies.fillColor = down
        crosshairLayer.strokeColor = Theme.Color.textSecondary.resolvedColor(with: traitCollection).cgColor
    }

    private func setUpGestures() {
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(handlePinch)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        addGestureRecognizer(pan)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress))
        press.minimumPressDuration = 0.25
        addGestureRecognizer(press)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    // MARK: Layout & drawing

    private var plotRect: CGRect {
        bounds.inset(by: plotInsets).inset(by: UIEdgeInsets(top: 0, left: 0, bottom: 0, right: axisWidth))
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        [gridLayer, upWicks, downWicks, upBodies, downBodies, lineLayer, fillLayer, fillMask, lastPriceLine, crosshairLayer].forEach {
            $0.frame = bounds
        }
        redraw(animated: false)
    }

    private func currentScale() -> ChartScale {
        ChartScale(candles: candles, range: viewport.range, rect: plotRect)
    }

    private func redraw(animated: Bool) {
        guard bounds.width > axisWidth, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        defer { CATransaction.commit() }

        emptyLabel.isHidden = !candles.isEmpty
        let scale = currentScale()
        drawGrid(scale)
        let visible = candles.isEmpty ? [] : Array(candles[scale.range])
        let trend = (visible.last?.close ?? 0) >= (visible.first?.open ?? 0)
        let trendColor = (trend ? Theme.Color.up : Theme.Color.down).resolvedColor(with: traitCollection)

        if style == .candles {
            drawCandles(scale)
            lineLayer.path = nil
            fillMask.path = nil
            fillLayer.isHidden = true
        } else {
            [upWicks, downWicks, upBodies, downBodies].forEach { $0.path = nil }
            drawLine(scale, color: trendColor)
        }
        // Line mode: the price tag matches the line (trend over the range); candles: the last candle's direction.
        let lastBullish = candles.last.map { $0.isBullish } ?? true
        let tagColor = style == .line ? trendColor : (lastBullish ? Theme.Color.up : Theme.Color.down).resolvedColor(with: traitCollection)
        drawLastPrice(scale, color: tagColor)

        if animated, style == .line {
            let reveal = CABasicAnimation(keyPath: "strokeEnd")
            reveal.fromValue = 0
            reveal.toValue = 1
            reveal.duration = 0.45
            reveal.timingFunction = CAMediaTimingFunction(name: .easeOut)
            lineLayer.add(reveal, forKey: "reveal")
        }
    }

    private func drawGrid(_ scale: ChartScale) {
        let ticks = candles.isEmpty ? [] : scale.ticks(count: 4)
        let path = CGMutablePath()
        for tick in ticks {
            let y = scale.y(tick).rounded() + 0.5
            path.move(to: CGPoint(x: scale.rect.minX, y: y))
            path.addLine(to: CGPoint(x: scale.rect.maxX, y: y))
        }
        gridLayer.path = path

        while axisLabels.count < ticks.count {
            let label = UILabel()
            label.font = Theme.Font.captionNumber
            label.textColor = Theme.Color.textTertiary
            label.textAlignment = .left
            insertSubview(label, belowSubview: lastPriceLabel)
            axisLabels.append(label)
        }
        for (index, label) in axisLabels.enumerated() {
            guard index < ticks.count else {
                label.isHidden = true
                continue
            }
            label.isHidden = false
            label.text = Format.price(ticks[index], decimals: ChartScale.decimals(for: ticks), currency: false)
            label.sizeToFit()
            label.frame.origin = CGPoint(x: scale.rect.maxX + 6, y: scale.y(ticks[index]) - label.bounds.height / 2)
        }
    }

    private func drawCandles(_ scale: ChartScale) {
        let upWickPath = CGMutablePath(), downWickPath = CGMutablePath()
        let upBodyPath = CGMutablePath(), downBodyPath = CGMutablePath()
        let width = scale.bodyWidth
        for index in scale.range {
            let candle = candles[index]
            let x = scale.x(index).rounded() + 0.5
            let wick = candle.isBullish ? upWickPath : downWickPath
            wick.move(to: CGPoint(x: x, y: scale.y(candle.high)))
            wick.addLine(to: CGPoint(x: x, y: scale.y(candle.low)))
            let top = scale.y(max(candle.open, candle.close))
            let bottom = scale.y(min(candle.open, candle.close))
            let body = CGRect(x: x - width / 2, y: top, width: width, height: max(1, bottom - top))
            (candle.isBullish ? upBodyPath : downBodyPath).addRect(body)
        }
        upWicks.path = upWickPath
        downWicks.path = downWickPath
        upBodies.path = upBodyPath
        downBodies.path = downBodyPath
    }

    private func drawLine(_ scale: ChartScale, color: UIColor) {
        guard !scale.range.isEmpty else {
            lineLayer.path = nil
            fillMask.path = nil
            return
        }
        let path = CGMutablePath()
        for (offset, index) in scale.range.enumerated() {
            let point = CGPoint(x: scale.x(index), y: scale.y(candles[index].close))
            if offset == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        lineLayer.path = path
        lineLayer.strokeColor = color.cgColor

        guard let fill = path.mutableCopy() else { return }
        fill.addLine(to: CGPoint(x: scale.x(scale.range.upperBound - 1), y: scale.rect.maxY))
        fill.addLine(to: CGPoint(x: scale.x(scale.range.lowerBound), y: scale.rect.maxY))
        fill.closeSubpath()
        fillMask.path = fill
        fillLayer.colors = [color.withAlphaComponent(0.22).cgColor, color.withAlphaComponent(0).cgColor]
        fillLayer.isHidden = false
    }

    private func drawLastPrice(_ scale: ChartScale, color: UIColor) {
        guard let last = candles.last, !scale.range.isEmpty else {
            lastPriceLine.path = nil
            lastPriceLabel.isHidden = true
            return
        }
        let y = scale.y(last.close)
        let visible = y >= scale.rect.minY && y <= scale.rect.maxY
        lastPriceLabel.isHidden = !visible
        guard visible else {
            lastPriceLine.path = nil
            return
        }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: scale.rect.minX, y: y.rounded() + 0.5))
        path.addLine(to: CGPoint(x: scale.rect.maxX, y: y.rounded() + 0.5))
        lastPriceLine.path = path
        lastPriceLine.strokeColor = color.withAlphaComponent(0.7).cgColor
        lastPriceLabel.backgroundColor = color
        lastPriceLabel.text = Format.price(last.close, decimals: decimals, currency: false)
        lastPriceLabel.sizeToFit()
        lastPriceLabel.frame.origin = CGPoint(x: scale.rect.maxX + 2, y: y - lastPriceLabel.bounds.height / 2)
    }

    // MARK: Gestures

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        guard !candles.isEmpty else { return }
        switch gesture.state {
        case .began:
            pinchStartViewport = viewport
            hideCrosshair()
        case .changed:
            guard var start = pinchStartViewport else { return }
            let anchor = (gesture.location(in: self).x - plotRect.minX) / max(plotRect.width, 1)
            start.zoom(scale: gesture.scale, anchor: anchor)
            if start != viewport {
                viewport = start
                redraw(animated: false)
            }
        default:
            pinchStartViewport = nil
        }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard !candles.isEmpty else { return }
        switch gesture.state {
        case .began:
            panStartViewport = viewport
        case .changed:
            guard var start = panStartViewport else { return }
            let candleWidth = plotRect.width / CGFloat(max(viewport.visibleCount, 1))
            start.pan(by: Double(gesture.translation(in: self).x / max(candleWidth, 0.1)))
            if start != viewport {
                viewport = start
                redraw(animated: false)
            }
        default:
            panStartViewport = nil
        }
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            if gesture.state == .began { Haptics.selection() }
            showCrosshair(at: gesture.location(in: self))
        default:
            hideCrosshair()
        }
    }

    @objc private func handleDoubleTap() {
        guard viewport.isZoomed else { return }
        Haptics.light()
        resetZoom()
    }

    private var inspectedIndex: Int?

    private func showCrosshair(at point: CGPoint) {
        let scale = currentScale()
        guard let index = scale.index(atX: point.x) else { return }
        if index != inspectedIndex, inspectedIndex != nil { Haptics.selection() }
        inspectedIndex = index
        let candle = candles[index]
        let x = scale.x(index)
        let y = scale.y(candle.close)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x, y: scale.rect.minY))
        path.addLine(to: CGPoint(x: x, y: scale.rect.maxY))
        path.move(to: CGPoint(x: scale.rect.minX, y: y))
        path.addLine(to: CGPoint(x: scale.rect.maxX, y: y))
        path.addEllipse(in: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        crosshairLayer.path = path
        crosshairLayer.isHidden = false
        CATransaction.commit()

        tooltip.configure(candle, decimals: decimals, showsTime: showsTime)
        tooltip.isHidden = false
        let size = tooltip.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let originX = x + 12 + size.width < scale.rect.maxX ? x + 12 : x - 12 - size.width
        tooltip.frame = CGRect(x: max(0, originX), y: scale.rect.minY, width: size.width, height: size.height)
        onInspect?(candle)
    }

    private func hideCrosshair() {
        inspectedIndex = nil
        crosshairLayer.isHidden = true
        tooltip.isHidden = true
        onInspect?(nil)
    }

    private func updateAccessibility() {
        guard let first = candles.first, let last = candles.last else {
            accessibilityLabel = "График: нет данных"
            return
        }
        let change = (last.close - first.open) / first.open * 100
        let low = candles.map(\.low).min() ?? last.low
        let high = candles.map(\.high).max() ?? last.high
        accessibilityLabel = "График цены"
        accessibilityValue = "Изменение \(Format.percent(change)). "
            + "Минимум \(Format.price(low, decimals: decimals)), максимум \(Format.price(high, decimals: decimals))"
    }
}

extension CandleChartView: UIGestureRecognizerDelegate {
    /// Horizontal pans scroll the chart only when zoomed in; vertical pans go to the enclosing scroll view.
    override public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, pan.maximumNumberOfTouches == 1 else { return true }
        let velocity = pan.velocity(in: self)
        return viewport.isZoomed && abs(velocity.x) > abs(velocity.y)
    }
}

/// Floating OHLC card shown with the crosshair.
final class ChartTooltip: UIView {
    private let dateLabel = UILabel()
    private let valuesLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.Color.background.withAlphaComponent(0.94)
        layer.cornerRadius = 8
        layer.borderWidth = 1 / UIScreen.main.scale
        layer.borderColor = Theme.Color.separator.cgColor
        dateLabel.font = Theme.Font.caption
        dateLabel.textColor = Theme.Color.textSecondary
        valuesLabel.font = Theme.Font.captionNumber
        valuesLabel.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [dateLabel, valuesLabel])
        stack.axis = .vertical
        stack.spacing = 2
        addSubview(stack)
        stack.pinEdges(insets: UIEdgeInsets(top: 6, left: 8, bottom: 6, right: 8))
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ candle: Candle, decimals: Int, showsTime: Bool) {
        let calendar = Calendar.moscow
        var style = Date.FormatStyle(locale: Locale(identifier: "ru_RU"), calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        style = showsTime ? style.hour().minute() : style.year()
        dateLabel.text = candle.begin.formatted(style)
        let p = { (value: Double) in Format.price(value, decimals: decimals, currency: false) }
        valuesLabel.text = "О \(p(candle.open))  М \(p(candle.high))\nЗ \(p(candle.close))  Н \(p(candle.low))"
    }
}

/// Label with horizontal padding (price tag on the axis).
final class PaddedLabel: UILabel {
    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: UIEdgeInsets(top: 1, left: 4, bottom: 1, right: 4)))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + 8, height: size.height + 2)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let fit = super.sizeThatFits(size)
        return CGSize(width: fit.width + 8, height: fit.height + 2)
    }
}
