import UIKit
import CoreKit
import DesignSystem

/// Compact card for an exchange index in the horizontal strip.
final class IndexCell: UICollectionViewCell {
    static let reuseIdentifier = "IndexCell"

    private let nameLabel = UILabel()
    private let valueLabel = UILabel()
    private let badge = ChangeBadge()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = Theme.Color.card
        contentView.layer.cornerRadius = Theme.Radius.m
        contentView.layer.cornerCurve = .continuous
        nameLabel.font = Theme.Font.caption
        nameLabel.textColor = Theme.Color.textSecondary
        nameLabel.numberOfLines = 1
        valueLabel.font = Theme.Font.bodyNumber
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.7
        let badgeRow = UIStackView(arrangedSubviews: [badge, UIView()])
        let stack = UIStackView(arrangedSubviews: [nameLabel, valueLabel, badgeRow])
        stack.axis = .vertical
        stack.spacing = 4
        contentView.addSubview(stack)
        stack.pinEdges(insets: UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12))
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ index: MarketIndex) {
        nameLabel.text = index.name
        valueLabel.text = Format.price(index.value, decimals: 2, currency: false)
        badge.configure(percent: index.changePercent)
        accessibilityIdentifier = "index.\(index.secid)"
        accessibilityLabel = index.name
        accessibilityValue = "\(Format.price(index.value, decimals: 2, currency: false)), \(Format.percent(index.changePercent))"
    }
}

