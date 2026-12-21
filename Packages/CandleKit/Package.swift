// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CandleKit",
    defaultLocalization: "ru",
    platforms: [.iOS(.v17)],
    products: [
        .library(
            name: "CandleKit",
            targets: ["CoreKit", "DesignSystem"]
        )
    ],
    targets: [
        .target(name: "CoreKit"),
        .target(name: "DesignSystem", dependencies: ["CoreKit"]),

        .testTarget(name: "CoreKitTests", dependencies: ["CoreKit"])
    ]
)
