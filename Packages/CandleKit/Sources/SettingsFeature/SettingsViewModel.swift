import Foundation
import Combine
import CoreKit
import Persistence
import SecurityKit

/// Settings: security (passcode, biometrics, auto-lock), data (refresh rate, cache) and about.
@MainActor
public final class SettingsViewModel {
    public struct State: Equatable {
        public var passcodeEnabled: Bool
        public var biometricKind: BiometryKind
        public var biometricsEnabled: Bool
        public var autoLock: AutoLockTimeout
        public var refreshInterval: Int
        public var cacheSizeText: String
        public var version: String

        public var showsBiometrics: Bool { passcodeEnabled && biometricKind != .none }
    }

    @Published public private(set) var state: State
    /// Outputs handled by the coordinator (they present passcode flows).
    public var onCreatePasscode: (() -> Void)?
    public var onChangePasscode: (() -> Void)?
    public var onDisablePasscode: (() -> Void)?
    public var onMessage: ((String) -> Void)?

    private let settings: SettingsStore
    private let passcode: PasscodeService
    private let biometrics: BiometricAuthenticating
    private let cacheSize: () async -> Int
    private let clearCacheAction: () async -> Void

    public init(
        settings: SettingsStore,
        passcode: PasscodeService,
        biometrics: BiometricAuthenticating,
        version: String,
        cacheSize: @escaping () async -> Int,
        clearCache: @escaping () async -> Void
    ) {
        self.settings = settings
        self.passcode = passcode
        self.biometrics = biometrics
        self.cacheSize = cacheSize
        clearCacheAction = clearCache
        state = State(
            passcodeEnabled: passcode.isPasscodeSet,
            biometricKind: biometrics.availableKind,
            biometricsEnabled: settings.biometricsEnabled,
            autoLock: settings.autoLock,
            refreshInterval: settings.refreshInterval,
            cacheSizeText: "…",
            version: version
        )
    }

    /// Re-reads values that change outside this screen (passcode flows, cache growth).
    public func reload() async {
        state.passcodeEnabled = passcode.isPasscodeSet
        state.biometricKind = biometrics.availableKind
        if !state.passcodeEnabled, settings.biometricsEnabled { settings.biometricsEnabled = false }
        state.biometricsEnabled = settings.biometricsEnabled
        state.cacheSizeText = Self.bytes(await cacheSize())
    }

    public func setPasscodeEnabled(_ enabled: Bool) {
        guard enabled != state.passcodeEnabled else { return }
        if enabled {
            onCreatePasscode?()
        } else {
            onDisablePasscode?()
        }
    }

    public func changePasscode() {
        guard state.passcodeEnabled else { return }
        onChangePasscode?()
    }

    /// Turning biometrics on requires a successful biometric check first.
    public func setBiometricsEnabled(_ enabled: Bool) async {
        guard state.showsBiometrics else { return }
        if enabled {
            guard await biometrics.authenticate(reason: "Включить вход по \(state.biometricKind.title)") else {
                state.biometricsEnabled = false
                return
            }
        }
        settings.biometricsEnabled = enabled
        state.biometricsEnabled = enabled
    }

    public func setAutoLock(_ value: AutoLockTimeout) {
        settings.autoLock = value
        state.autoLock = value
    }

    public func setRefreshInterval(_ seconds: Int) {
        guard SettingsStore.refreshOptions.contains(seconds) else { return }
        settings.refreshInterval = seconds
        state.refreshInterval = seconds
    }

    public func clearCache() async {
        await clearCacheAction()
        state.cacheSizeText = Self.bytes(await cacheSize())
        onMessage?("Кэш очищен")
    }

    static func bytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }
}
