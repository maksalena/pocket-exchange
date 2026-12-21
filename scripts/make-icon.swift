// Renders the 1024×1024 app icon: three white candlesticks on the brand blue.
// Usage: swift scripts/make-icon.swift App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import AppKit

let size = 1024
let output = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// Background: subtle vertical gradient of the accent color.
let gradient = CGGradient(colorsSpace: space, colors: [color(0x3A5FE6), color(0x1F3FB8)] as CFArray, locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(size)), end: .zero, options: [])

// Candles: (center x, wick low, wick high, body low, body high, filled)
let candles: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, Bool)] = [
    (322, 300, 640, 380, 560, false),
    (512, 360, 760, 450, 690, true),
    (702, 250, 600, 300, 520, true),
]
let bodyWidth: CGFloat = 120
let wick: CGFloat = 22
for (x, low, high, bodyLow, bodyHigh, filled) in candles {
    context.setFillColor(color(0xFFFFFF))
    context.fill(CGRect(x: x - wick / 2, y: low, width: wick, height: high - low))
    let body = CGRect(x: x - bodyWidth / 2, y: bodyLow, width: bodyWidth, height: bodyHigh - bodyLow)
    let path = CGPath(roundedRect: body, cornerWidth: 18, cornerHeight: 18, transform: nil)
    if filled {
        context.addPath(path)
        context.fillPath()
    } else {
        // Hollow candle: white outline with the background showing through.
        context.addPath(path)
        context.fillPath()
        context.setFillColor(color(0x2C4FD3))
        context.addPath(CGPath(roundedRect: body.insetBy(dx: 22, dy: 22), cornerWidth: 6, cornerHeight: 6, transform: nil))
        context.fillPath()
    }
}

let image = context.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
print("Wrote \(output)")
