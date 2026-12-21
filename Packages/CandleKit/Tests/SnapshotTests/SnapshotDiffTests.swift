import XCTest
import UIKit

/// Guards the snapshot helper itself: identical images match, a small visual change is caught.
final class SnapshotDiffTests: XCTestCase {
    private func image(_ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100), format: format).image { draw($0.cgContext) }
    }

    func testIdenticalAndChangedImages() {
        let base = image { $0.setFillColor(UIColor.white.cgColor); $0.fill(CGRect(x: 0, y: 0, width: 100, height: 100)) }
        let same = image { $0.setFillColor(UIColor.white.cgColor); $0.fill(CGRect(x: 0, y: 0, width: 100, height: 100)) }
        let changed = image {
            $0.setFillColor(UIColor.white.cgColor); $0.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            $0.setFillColor(UIColor.red.cgColor); $0.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }
        let resized = UIGraphicsImageRenderer(size: CGSize(width: 50, height: 50)).image { _ in }
        XCTAssertEqual(SnapshotDiff.compare(base, same), 0)
        XCTAssertEqual(SnapshotDiff.compare(base, changed), 0.01, accuracy: 0.0001)
        XCTAssertEqual(SnapshotDiff.compare(base, resized), 1)
    }
}
