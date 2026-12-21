import UIKit
import CoreKit
import DesignSystem

/// Horizontal stacked bar of portfolio weights, drawn with CALayers.
final class AllocationBarView: UIView {
    static let palette: [UIColor] = [Theme.Color.accent, .systemTeal, .systemOrange, .systemPurple, .systemPink, .systemGray3]

    private var segments: [(weight: CGFloat, color: UIColor)] = []
    private var layers: [CALayer] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        heightAnchor.constraint(equalToConstant: 10).isActive = true
        isAccessibilityElement = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: AllocationBarView, _: UITraitCollection) in
            view.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(weights: [CGFloat]) {
        segments = weights.enumerated().map { ($1, Self.palette[min($0, Self.palette.count - 1)]) }
        layers.forEach { $0.removeFromSuperlayer() }
        layers = segments.map { _ in
            let layer = CALayer()
            layer.cornerRadius = 3
            layer.cornerCurve = .continuous
            self.layer.addSublayer(layer)
            return layer
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let gap: CGFloat = 2
        let available = bounds.width - gap * CGFloat(max(segments.count - 1, 0))
        var x: CGFloat = 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, segment) in zip(layers, segments) {
            let width = max(2, available * segment.weight)
            layer.frame = CGRect(x: x, y: 0, width: min(width, bounds.width - x), height: bounds.height)
            layer.backgroundColor = segment.color.resolvedColor(with: traitCollection).cgColor
            x += width + gap
        }
        CATransaction.commit()
    }

}

/// Top card: total value, all-time and daily result, allocation.
final class PortfolioSummaryCell: UICollectionViewCell {
    static let reuseIdentifier = "PortfolioSummaryCell"

    private let captionLabel = UILabel()
    private let valueLabel = UILabel()
    private let profitLabel = UILabel()
    private let dayLabel = UILabel()
    private let bar = AllocationBarView()
    private let legend = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        captionLabel.font = Theme.Font.footnote
        captionLabel.textColor = Theme.Color.textSecondary
        captionLabel.text = "Стоимость портфеля"
        valueLabel.font = Theme.Font.largePrice
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.6
        valueLabel.accessibilityIdentifier = "portfolio.value"
        profitLabel.font = Theme.Font.subheadlineNumber
        profitLabel.accessibilityIdentifier = "portfolio.profit"
        dayLabel.font = Theme.Font.subheadlineNumber
        legend.axis = .vertical
        legend.spacing = 6
        let stack = UIStackView(arrangedSubviews: [captionLabel, valueLabel, profitLabel, dayLabel, bar, legend])
        stack.axis = .vertical
        stack.spacing = 4
        stack.setCustomSpacing(Theme.Spacing.l, after: dayLabel)
        stack.setCustomSpacing(Theme.Spacing.m, after: bar)
        contentView.addSubview(stack)
        stack.pinEdges(insets: UIEdgeInsets(top: Theme.Spacing.s, left: Theme.Spacing.l, bottom: Theme.Spacing.l, right: Theme.Spacing.l))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ summary: PortfolioSummary, caption: String) {
        captionLabel.text = caption
        valueLabel.text = Format.money(summary.value)
        profitLabel.text = "\(Format.signedMoney(summary.profit)) (\(Format.percent(summary.profitPercent))) за всё время"
        profitLabel.textColor = Theme.Color.change(NSDecimalNumber(decimal: summary.profit).doubleValue)
        dayLabel.text = "\(Format.signedMoney(summary.dayChange)) (\(Format.percent(summary.dayChangePercent))) за день"
        dayLabel.textColor = Theme.Color.change(NSDecimalNumber(decimal: summary.dayChange).doubleValue)

        let top = Array(summary.positions.prefix(5))
        let rest = summary.positions.dropFirst(5).reduce(Decimal(0)) { $0 + $1.weight }
        var entries = top.map { ($0.position.shortName, $0.weight) }
        if rest > 0 { entries.append(("Другое", rest)) }
        bar.configure(weights: entries.map { CGFloat(NSDecimalNumber(decimal: $0.1).doubleValue) })
        legend.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, entry) in entries.enumerated() {
            let color = AllocationBarView.palette[min(index, AllocationBarView.palette.count - 1)]
            legend.addArrangedSubview(Self.legendRow(name: entry.0, weight: entry.1, color: color))
        }
        isAccessibilityElement = true
        accessibilityLabel = "Стоимость портфеля \(Format.money(summary.value))"
        accessibilityValue = profitLabel.text
    }

    private static func legendRow(name: String, weight: Decimal, color: UIColor) -> UIView {
        let dot = UIView()
        dot.backgroundColor = color
        dot.layer.cornerRadius = 4
        dot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 8).isActive = true
        let nameLabel = UILabel()
        nameLabel.text = name
        nameLabel.font = Theme.Font.footnote
        let percentLabel = UILabel()
        percentLabel.text = Format.percent(weight * 100).replacingOccurrences(of: "+", with: "")
        percentLabel.font = Theme.Font.captionNumber
        percentLabel.textColor = Theme.Color.textSecondary
        let row = UIStackView(arrangedSubviews: [dot, nameLabel, UIView(), percentLabel])
        row.spacing = Theme.Spacing.s
        row.alignment = .center
        return row
    }
}

/// Position row: name and size on the left, value and result on the right.
final class PositionCell: UICollectionViewListCell {
    private let nameLabel = UILabel()
    private let detailLabel = UILabel()
    private let valueLabel = UILabel()
    private let profitLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        nameLabel.font = Theme.Font.headline
        detailLabel.font = Theme.Font.footnote
        detailLabel.textColor = Theme.Color.textSecondary
        valueLabel.font = Theme.Font.bodyNumber
        valueLabel.textAlignment = .right
        profitLabel.font = Theme.Font.captionNumber
        profitLabel.textAlignment = .right
        let left = UIStackView(arrangedSubviews: [nameLabel, detailLabel])
        left.axis = .vertical
        left.spacing = 2
        let right = UIStackView(arrangedSubviews: [valueLabel, profitLabel])
        right.axis = .vertical
        right.alignment = .trailing
        right.spacing = 2
        right.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [left, right])
        row.alignment = .center
        row.spacing = Theme.Spacing.m
        contentView.addSubview(row)
        row.pinEdges(insets: UIEdgeInsets(top: 12, left: Theme.Spacing.l, bottom: 12, right: Theme.Spacing.l))
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ valuation: PositionValuation, decimals: Int) {
        let position = valuation.position
        nameLabel.text = position.shortName
        detailLabel.text = "\(Format.quantity(position.quantity)) шт. · ср. \(Format.money(position.averagePrice, decimals: decimals))"
        valueLabel.text = Format.money(valuation.marketValue)
        if valuation.price == nil {
            profitLabel.text = "нет котировки"
            profitLabel.textColor = Theme.Color.textSecondary
        } else {
            profitLabel.text = "\(Format.signedMoney(valuation.profit)) · \(Format.percent(valuation.profitPercent))"
            profitLabel.textColor = Theme.Color.change(NSDecimalNumber(decimal: valuation.profit).doubleValue)
        }
        accessibilityIdentifier = "position.\(position.secid)"
        accessibilityLabel = "\(position.shortName), \(detailLabel.text ?? "")"
        accessibilityValue = "\(valueLabel.text ?? ""), \(profitLabel.text ?? "")"
    }
}
