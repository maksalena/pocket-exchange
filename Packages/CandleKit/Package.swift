// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CandleKit",
    defaultLocalization: "ru",
    platforms: [.iOS(.v17)],
    products: [
        .library(
            name: "CandleKit",
            targets: ["CoreKit", "DesignSystem", "Networking"]
        )
    ],
    targets: [
        .target(name: "CoreKit"),
        .target(name: "DesignSystem", dependencies: ["CoreKit"]),
        .target(
            name: "Networking",
            dependencies: ["CoreKit"],
            resources: [.copy("Resources/RussianTrustedRootCA.cer")]
        ),

        .testTarget(name: "CoreKitTests", dependencies: ["CoreKit"]),
        .testTarget(name: "NetworkingTests", dependencies: ["Networking"], resources: [.copy("Fixtures")])
    ]
)
