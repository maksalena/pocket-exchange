import Foundation

/// Composition root: creates every service once and hands protocols to coordinators.
@MainActor
final class AppDependencies {
    let isUITesting: Bool

    private init(isUITesting: Bool) {
        self.isUITesting = isUITesting
    }

    static func make(arguments: [String]) -> AppDependencies {
        AppDependencies(isUITesting: arguments.contains("-uiTesting"))
    }
}
