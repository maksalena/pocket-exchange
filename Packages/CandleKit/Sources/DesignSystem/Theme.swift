import UIKit

/// Design tokens. Minimal palette: system backgrounds, one accent, semantic up/down colors.
public enum Theme {
    public enum Color {
        public static let background = UIColor.systemBackground
        public static let secondaryBackground = UIColor.secondarySystemBackground
        public static let groupedBackground = UIColor.systemGroupedBackground
        public static let card = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.11, alpha: 1) : UIColor(white: 0.965, alpha: 1) }
        public static let textPrimary = UIColor.label
        public static let textSecondary = UIColor.secondaryLabel
        public static let textTertiary = UIColor.tertiaryLabel
        public static let separator = UIColor.separator
        public static let accent = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x7C9CFF) : UIColor(hex: 0x2B50D8) }
        public static let up = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x3DD68C) : UIColor(hex: 0x17924F) }
        public static let down = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xFF6B6B) : UIColor(hex: 0xD63A3A) }
        public static let neutral = UIColor.secondaryLabel
        public static let upSoft = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x3DD68C, alpha: 0.18) : UIColor(hex: 0x17924F, alpha: 0.12) }
        public static let downSoft = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xFF6B6B, alpha: 0.18) : UIColor(hex: 0xD63A3A, alpha: 0.12) }
        public static let skeleton = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.18, alpha: 1) : UIColor(white: 0.91, alpha: 1) }

        /// Green / red / grey for a signed change.
        public static func change(_ value: Double?) -> UIColor {
            guard let value, abs(value) >= 0.005 else { return neutral }
            return value > 0 ? up : down
        }
    }

    public enum Font {
        public static let largePrice = UIFont.monospacedDigitSystemFont(ofSize: 34, weight: .semibold)
        public static let title = UIFont.systemFont(ofSize: 22, weight: .bold)
        public static let headline = UIFont.systemFont(ofSize: 17, weight: .semibold)
        public static let body = UIFont.systemFont(ofSize: 17, weight: .regular)
        public static let bodyNumber = UIFont.monospacedDigitSystemFont(ofSize: 17, weight: .medium)
        public static let subheadline = UIFont.systemFont(ofSize: 15, weight: .regular)
        public static let subheadlineNumber = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        public static let footnote = UIFont.systemFont(ofSize: 13, weight: .regular)
        public static let caption = UIFont.systemFont(ofSize: 12, weight: .medium)
        public static let captionNumber = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        public static let sectionTitle = UIFont.systemFont(ofSize: 13, weight: .semibold)

        /// Scales a font with Dynamic Type.
        public static func scaled(_ font: UIFont, style: UIFont.TextStyle = .body) -> UIFont {
            UIFontMetrics(forTextStyle: style).scaledFont(for: font)
        }
    }

    public enum Spacing {
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
        public static let xl: CGFloat = 24
        public static let xxl: CGFloat = 32
    }

    public enum Radius {
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
    }
}

public extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

public extension UIView {
    /// Pins the view to all edges of its superview (or its layout guide) with insets.
    func pinEdges(to guide: UILayoutGuide? = nil, insets: UIEdgeInsets = .zero) {
        guard let superview else { return }
        translatesAutoresizingMaskIntoConstraints = false
        let top = guide?.topAnchor ?? superview.topAnchor
        let bottom = guide?.bottomAnchor ?? superview.bottomAnchor
        let leading = guide?.leadingAnchor ?? superview.leadingAnchor
        let trailing = guide?.trailingAnchor ?? superview.trailingAnchor
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: top, constant: insets.top),
            bottomAnchor.constraint(equalTo: bottom, constant: -insets.bottom),
            leadingAnchor.constraint(equalTo: leading, constant: insets.left),
            trailingAnchor.constraint(equalTo: trailing, constant: -insets.right),
        ])
    }
}
