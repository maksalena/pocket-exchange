import UIKit

/// Section header: title on the left, caption (data freshness / count) under it.
public final class SectionHeaderView: UICollectionReusableView {
    public static let reuseIdentifier = "SectionHeaderView"

    private let titleLabel = UILabel()
    private let captionLabel = UILabel()

    override public init(frame: CGRect) {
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

public extension NSCollectionLayoutSection {
    /// Plain list whose header scrolls with the content instead of sticking to the top.
    /// On iOS 26 a pinned header sits under the Liquid Glass scroll-edge effect and never matches it:
    /// a clear header lets rows show through, an opaque one looks like a separate band.
    static func listWithScrollingHeader(
        using configuration: UICollectionLayoutListConfiguration,
        layoutEnvironment: NSCollectionLayoutEnvironment
    ) -> NSCollectionLayoutSection {
        let section = list(using: configuration, layoutEnvironment: layoutEnvironment)
        section.boundarySupplementaryItems.forEach { $0.pinToVisibleBounds = false }
        return section
    }
}
