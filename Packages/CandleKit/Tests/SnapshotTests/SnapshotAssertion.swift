import XCTest
import UIKit

/// Dependency-free snapshot testing: renders a view controller offscreen and compares it
/// with a reference PNG next to this file (`__Snapshots__/<Suite>/<name>.png`).
///
/// - Missing reference → it is recorded and the test fails once (commit the PNG).
/// - `TEST_RUNNER_SNAPSHOT_RECORD=1` → re-record everything.
/// - Comparison tolerates tiny anti-aliasing differences (`perPixel`, `allowedFraction`).
@MainActor
func assertSnapshot(
    of controller: UIViewController,
    named name: String,
    size: CGSize = CGSize(width: 393, height: 852),
    style: UIUserInterfaceStyle = .light,
    settle: TimeInterval = 0.15,
    allowedFraction: Double = 0.002,
    beforeRender: (() -> Void)? = nil,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    let window = UIWindow(frame: CGRect(origin: .zero, size: size))
    window.overrideUserInterfaceStyle = style
    window.rootViewController = controller
    window.isHidden = false
    window.layoutIfNeeded()
    // Lets diffable snapshots, Combine sinks and layout passes settle.
    try? await Task.sleep(for: .seconds(settle))
    beforeRender?()
    window.layoutIfNeeded()
    let image = render(window)
    window.isHidden = true

    let suite = URL(fileURLWithPath: "\(file)").deletingPathExtension().lastPathComponent
    let directory = URL(fileURLWithPath: "\(file)").deletingLastPathComponent()
        .appendingPathComponent("__Snapshots__").appendingPathComponent(suite)
    let reference = directory.appendingPathComponent("\(name)-\(style == .dark ? "dark" : "light").png")
    let record = ProcessInfo.processInfo.environment["SNAPSHOT_RECORD"] == "1"

    guard let actualData = image.pngData() else { return XCTFail("Could not encode snapshot", file: file, line: line) }
    guard !record, let referenceData = try? Data(contentsOf: reference) else {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try actualData.write(to: reference)
            XCTFail("Recorded snapshot \(reference.lastPathComponent). Re-run to compare.", file: file, line: line)
        } catch {
            XCTFail("Could not record snapshot: \(error)", file: file, line: line)
        }
        return
    }
    guard let expected = UIImage(data: referenceData) else { return XCTFail("Broken reference \(reference.path)", file: file, line: line) }
    let difference = SnapshotDiff.compare(image, expected)
    if difference > allowedFraction {
        let activity = XCTContext.runActivity(named: "Snapshot mismatch: \(name)") { $0 }
        for (label, picture) in [("actual", image), ("expected", expected)] {
            let attachment = XCTAttachment(image: picture)
            attachment.name = "\(name)-\(label)"
            attachment.lifetime = .keepAlways
            activity.add(attachment)
        }
        XCTFail(String(format: "Snapshot %@ differs in %.2f%% of pixels", name, difference * 100), file: file, line: line)
    }
}

@MainActor
private func render(_ window: UIWindow) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    format.opaque = true
    return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { context in
        window.layer.render(in: context.cgContext)
    }
}

enum SnapshotDiff {
    /// Fraction of pixels whose channels differ by more than `perPixel` (0…255).
    static func compare(_ lhs: UIImage, _ rhs: UIImage, perPixel: Int = 12) -> Double {
        guard let a = pixels(lhs), let b = pixels(rhs), a.width == b.width, a.height == b.height else { return 1 }
        var different = 0
        for index in stride(from: 0, to: a.bytes.count, by: 4) {
            for channel in 0..<3 where abs(Int(a.bytes[index + channel]) - Int(b.bytes[index + channel])) > perPixel {
                different += 1
                break
            }
        }
        return Double(different) / Double(a.width * a.height)
    }

    private static func pixels(_ image: UIImage) -> (bytes: [UInt8], width: Int, height: Int)? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width, height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (bytes, width, height)
    }
}
