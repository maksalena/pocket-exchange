import Foundation
import Combine
import Persistence

/// Decides when the app must show the lock screen: on launch and after staying in background
/// longer than the auto-lock timeout. Only active while a passcode is set.
@MainActor
public final class AppLockController {
    @Published public private(set) var isLocked: Bool

    private let passcode: PasscodeService
    private let settings: SettingsStore
    private let now: () -> Date
    private var backgroundedAt: Date?

    public init(passcode: PasscodeService, settings: SettingsStore, now: @escaping () -> Date = Date.init) {
        self.passcode = passcode
        self.settings = settings
        self.now = now
        isLocked = passcode.isPasscodeSet
    }

    public func didEnterBackground() {
        backgroundedAt = now()
    }

    public func willEnterForeground() {
        defer { backgroundedAt = nil }
        guard passcode.isPasscodeSet, !isLocked, let backgroundedAt else { return }
        if now().timeIntervalSince(backgroundedAt) >= TimeInterval(settings.autoLock.rawValue) {
            isLocked = true
        }
    }

    public func unlock() {
        isLocked = false
    }

    /// Called after the passcode is removed so a pending lock is cleared.
    public func passcodeChanged() {
        if !passcode.isPasscodeSet { isLocked = false }
    }
}
