import UIKit

public extension UIScrollView {
    /// iOS 26: replaces the default soft Liquid Glass fade under the navigation bar (large title + search)
    /// with the more opaque hard style. Call it from `viewIsAppearing` or later: UIKit resets the style
    /// when the scroll view is attached to the navigation bar. Does nothing on earlier versions.
    func useHardTopEdgeEffect() {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            topEdgeEffect.style = .hard
        }
        #endif
    }
}
