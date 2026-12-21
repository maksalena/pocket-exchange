import UIKit
import CoreKit

/// Row used by the catalog, watchlist and search: name + ticker on the left, price + change on the right.
public final class InstrumentCell: UICollectionViewListCell {
    public static let reuseIdentifier = "InstrumentCell"

    private let monogram = UILabel()
    private let nameLabel = UILabel()
    private let tickerLabel = UILabel()
    private let priceLabel = UILabel()
    private let badge = ChangeBadge()
    private var lastPrice: Double?
    private var lastSecid: String?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        monogram.font = .systemFont(ofSize: 13, weight: .bold)
        monogram.textAlignment = .center
        monogram.textColor = Theme.Color.textSecondary
        monogram.backgroundColor = Theme.Color.card
        monogram.layer.cornerRadius = 20
        monogram.layer.masksToBounds = true

        nameLabel.font = Theme.Font.scaled(Theme.Font.headline, style: .headline)
        nameLabel.adjustsFontForContentSizeCategory = true
        tickerLabel.font = Theme.Font.scaled(Theme.Font.footnote, style: .footnote)
        tickerLabel.textColor = Theme.Color.textSecondary
        tickerLabel.adjustsFontForContentSizeCategory = true
        priceLabel.font = Theme.Font.scaled(Theme.Font.bodyNumber)
        priceLabel.adjustsFontForContentSizeCategory = true
        priceLabel.textAlignment = .right
        priceLabel.layer.cornerRadius = 4
        priceLabel.layer.masksToBounds = true

        let left = UIStackView(arrangedSubviews: [nameLabel, tickerLabel])
        left.axis = .vertical
        left.spacing = 2
        let right = UIStackView(arrangedSubviews: [priceLabel, badge])
        right.axis = .vertical
        right.alignment = .trailing
        right.spacing = 4
        let row = UIStackView(arrangedSubviews: [monogram, left, right])
        row.alignment = .center
        row.spacing = Theme.Spacing.m
        left.setContentHuggingPriority(.defaultLow, for: .horizontal)
        right.setContentCompressionResistancePriority(.required, for: .horizontal)
        contentView.addSubview(row)
        row.pinEdges(insets: UIEdgeInsets(top: 10, left: Theme.Spacing.l, bottom: 10, right: Theme.Spacing.l))
        NSLayoutConstraint.activate([
            monogram.widthAnchor.constraint(equalToConstant: 40),
            monogram.heightAnchor.constraint(equalToConstant: 40),
        ])
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func prepareForReuse() {
        super.prepareForReuse()
        lastPrice = nil
        lastSecid = nil
    }

    /// `animateChanges`: flash the price when it moved since the previous configuration of the same instrument.
    public func configure(name: String, secid: String, price: Double?, decimals: Int, changePercent: Double?, animateChanges: Bool = true) {
        nameLabel.text = name
        tickerLabel.text = secid
        monogram.text = String(secid.prefix(2))
        priceLabel.text = Format.price(price, decimals: decimals)
        badge.isHidden = false
        badge.configure(percent: changePercent)
        if animateChanges, lastSecid == secid, let old = lastPrice, let new = price, old != new {
            priceLabel.flash(new > old ? Theme.Color.upSoft : Theme.Color.downSoft)
        }
        lastPrice = price
        lastSecid = secid
        accessibilityIdentifier = "instrument.\(secid)"
        accessibilityLabel = "\(name), \(secid)"
        accessibilityValue = "\(Format.price(price, decimals: decimals)), \(Format.percent(changePercent))"
    }

    /// Search hit without a quote.
    public func configure(name: String, secid: String, subtitle: String) {
        nameLabel.text = name
        tickerLabel.text = "\(secid) · \(subtitle)"
        monogram.text = String(secid.prefix(2))
        priceLabel.text = nil
        badge.isHidden = true
        lastSecid = nil
        accessibilityIdentifier = "search.\(secid)"
        accessibilityLabel = "\(name), \(secid)"
        accessibilityValue = nil
    }
}

/// Skeleton row shown while the first page loads.
public final class SkeletonCell: UICollectionViewCell {
    public static let reuseIdentifier = "SkeletonCell"

    public override init(frame: CGRect) {
        super.init(frame: frame)
        let circle = ShimmerView()
        circle.layer.cornerRadius = 20
        let line1 = ShimmerView()
        let line2 = ShimmerView()
        let price = ShimmerView()
        let badge = ShimmerView()
        [circle, line1, line2, price, badge].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview($0)
        }
        let inset = Theme.Spacing.l
        NSLayoutConstraint.activate([
            circle.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: inset),
            circle.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            circle.widthAnchor.constraint(equalToConstant: 40),
            circle.heightAnchor.constraint(equalToConstant: 40),
            line1.leadingAnchor.constraint(equalTo: circle.trailingAnchor, constant: Theme.Spacing.m),
            line1.topAnchor.constraint(equalTo: circle.topAnchor, constant: 3),
            line1.widthAnchor.constraint(equalToConstant: 120),
            line1.heightAnchor.constraint(equalToConstant: 14),
            line2.leadingAnchor.constraint(equalTo: line1.leadingAnchor),
            line2.bottomAnchor.constraint(equalTo: circle.bottomAnchor, constant: -3),
            line2.widthAnchor.constraint(equalToConstant: 56),
            line2.heightAnchor.constraint(equalToConstant: 11),
            price.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -inset),
            price.topAnchor.constraint(equalTo: line1.topAnchor),
            price.widthAnchor.constraint(equalToConstant: 76),
            price.heightAnchor.constraint(equalToConstant: 14),
            badge.trailingAnchor.constraint(equalTo: price.trailingAnchor),
            badge.bottomAnchor.constraint(equalTo: line2.bottomAnchor),
            badge.widthAnchor.constraint(equalToConstant: 54),
            badge.heightAnchor.constraint(equalToConstant: 14),
        ])
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
