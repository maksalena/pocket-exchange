import UIKit

/// Section header: title on the left, caption (data freshness / count) under it.
public final class SectionHeaderView: UICollectionReusableView {
    public static let reuseIdentifier = "SectionHeaderView"

    private let titleLabel = UILabel()
    private let captionLabel = UILabel()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = Theme.Font.scaled(Theme.Font.title, style: .title2)
        titleLabel.adjustsFontForContentSizeCategory = true
        captionLabel.font = Theme.Font.footnote
        captionLabel.textColor = Theme.Color.textSecondary
        captionLabel.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [titleLabel, captionLabel])
        stack.axis = .vertical
        stack.spacing = 2
        addSubview(stack)
        stack.pinEdges(insets: UIEdgeInsets(top: Theme.Spacing.m, left: Theme.Spacing.l, bottom: Theme.Spacing.s, right: Theme.Spacing.l))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public func configure(title: String?, caption: String?) {
        titleLabel.text = title
        titleLabel.isHidden = title == nil
        captionLabel.text = caption
        captionLabel.isHidden = caption == nil
        accessibilityIdentifier = "header.\(title ?? "caption")"
    }
}
