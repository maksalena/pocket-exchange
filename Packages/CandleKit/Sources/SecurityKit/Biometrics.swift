import Foundation
import LocalAuthentication

public enum BiometryKind: Sendable, Equatable {
    case none, faceID, touchID, opticID

    public var title: String {
        switch self {
        case .none: "Биометрия"
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        case .opticID: "Optic ID"
        }
    }

    public var symbol: String {
        switch self {
        case .none: "lock"
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .opticID: "opticid"
        }
    }
}

/// Abstraction over LocalAuthentication so flows are testable and UI tests can stub the result.
@MainActor
public protocol BiometricAuthenticating: AnyObject {
    /// Available and enrolled biometry, or `.none`.
    var availableKind: BiometryKind { get }
    func authenticate(reason: String) async -> Bool
}

@MainActor
public final class LocalBiometricAuthenticator: BiometricAuthenticating {
    public init() {}

    public var availableKind: BiometryKind {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else { return .none }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .none
        }
    }

    public func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = "Ввести код"
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)
        } catch {
            return false
        }
    }
}

/// Deterministic authenticator for tests and UI-test mode.
@MainActor
public final class StubBiometricAuthenticator: BiometricAuthenticating {
    public var availableKind: BiometryKind
    public var result: Bool
    public private(set) var requests = 0

    public init(kind: BiometryKind = .faceID, result: Bool = true) {
        availableKind = kind
        self.result = result
    }

    public func authenticate(reason: String) async -> Bool {
        requests += 1
        return result
    }
}
