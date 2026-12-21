// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CandleKit",
    defaultLocalization: "ru",
    platforms: [.iOS(.v17)],
    products: [
        .library(
            name: "CandleKit",
            targets: ["CoreKit", "DesignSystem", "Networking", "Persistence", "MarketData", "TestSupport", "CatalogFeature", "WatchlistFeature", "ChartKit", "DetailFeature", "PortfolioFeature", "SecurityKit", "LockFeature", "SettingsFeature"]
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
        .target(name: "Persistence", dependencies: ["CoreKit"]),
        .target(name: "MarketData", dependencies: ["CoreKit", "Networking", "Persistence"]),
        /// Deterministic demo data: used by unit tests and by the app in UI-test mode.
        .target(name: "TestSupport", dependencies: ["CoreKit", "Networking", "Persistence", "MarketData"]),
        .target(name: "CatalogFeature", dependencies: ["CoreKit", "DesignSystem", "Networking", "MarketData", "Persistence"]),
        .target(name: "ChartKit", dependencies: ["CoreKit", "DesignSystem"]),
        .target(name: "DetailFeature", dependencies: ["CoreKit", "DesignSystem", "ChartKit", "Networking", "MarketData", "Persistence"]),
        .target(name: "PortfolioFeature", dependencies: ["CoreKit", "DesignSystem", "Networking", "MarketData", "Persistence"]),
        .target(name: "SecurityKit", dependencies: ["Persistence"]),
        .target(name: "LockFeature", dependencies: ["CoreKit", "DesignSystem", "SecurityKit"]),
        .target(name: "SettingsFeature", dependencies: ["CoreKit", "DesignSystem", "Persistence", "SecurityKit"]),
        .target(name: "WatchlistFeature", dependencies: ["CoreKit", "DesignSystem", "Networking", "MarketData", "Persistence"]),

        .testTarget(name: "CoreKitTests", dependencies: ["CoreKit"]),
        .testTarget(name: "NetworkingTests", dependencies: ["Networking"], resources: [.copy("Fixtures")]),
        .testTarget(name: "PersistenceTests", dependencies: ["Persistence"]),
        .testTarget(name: "MarketDataTests", dependencies: ["MarketData", "TestSupport"]),
        .testTarget(name: "ChartKitTests", dependencies: ["ChartKit"]),
        .testTarget(
            name: "SnapshotTests",
            dependencies: ["DesignSystem", "ChartKit", "CatalogFeature", "PortfolioFeature", "LockFeature", "SettingsFeature", "SecurityKit", "TestSupport"],
            exclude: ["__Snapshots__"]
        ),
        .testTarget(name: "SecurityKitTests", dependencies: ["SecurityKit", "Persistence"]),
        .testTarget(name: "FeatureTests", dependencies: ["CatalogFeature", "WatchlistFeature", "DetailFeature", "PortfolioFeature", "LockFeature", "SettingsFeature", "SecurityKit", "Persistence", "TestSupport"])
    ]
)
