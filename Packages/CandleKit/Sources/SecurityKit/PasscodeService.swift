import Foundation
import CommonCrypto
import Security
import Persistence

/// Result of a passcode check.
public enum PasscodeVerification: Equatable, Sendable {
    case success
    /// Wrong code; `remainingAttempts` before the next lockout.
    case failure(remainingAttempts: Int)
    /// Too many wrong codes: input is blocked until the date.
    case lockedOut(until: Date)
}

public enum PasscodeError: Error, Equatable {
    case invalidFormat
    case storage
}

/// Stores a 4-digit code as a salted PBKDF2-SHA256 hash in the secure store (Keychain in the app).
/// Wrong attempts are persisted too, so restarting the app does not reset the lockout.
@MainActor
public final class PasscodeService {
    public static let length = 4
    public static let attemptsBeforeLockout = 5

    private enum Keys {
        static let hash = "passcode.hash"
        static let salt = "passcode.salt"
        static let failures = "passcode.failures"
        static let lockedUntil = "passcode.lockedUntil"
    }

    private let store: SecureStore
    private let iterations: UInt32
    private let now: () -> Date

    public init(store: SecureStore, iterations: UInt32 = 120_000, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.iterations = iterations
        self.now = now
    }

    public var isPasscodeSet: Bool {
        ((try? store.data(for: Keys.hash))) != nil
    }

    public func setPasscode(_ code: String) throws {
        guard Self.isValid(code) else { throw PasscodeError.invalidFormat }
        let salt = Self.randomSalt()
        do {
            try store.set(Self.derive(code, salt: salt, iterations: iterations), for: Keys.hash)
            try store.set(salt, for: Keys.salt)
            try resetFailures()
        } catch {
            throw PasscodeError.storage
        }
    }

    public func removePasscode() throws {
        do {
            for key in [Keys.hash, Keys.salt, Keys.failures, Keys.lockedUntil] { try store.remove(key) }
        } catch {
            throw PasscodeError.storage
        }
    }

    /// Seconds left until input is allowed again, or nil.
    public var lockoutRemaining: TimeInterval? {
        guard let until = lockedUntil else { return nil }
        let remaining = until.timeIntervalSince(now())
        return remaining > 0 ? remaining : nil
    }

    public func verify(_ code: String) -> PasscodeVerification {
        if let until = lockedUntil, until > now() { return .lockedOut(until: until) }
        guard let hash = try? store.data(for: Keys.hash), let salt = try? store.data(for: Keys.salt) else {
            return .failure(remainingAttempts: 0)
        }
        if Self.isValid(code), Self.constantTimeEqual(Self.derive(code, salt: salt, iterations: iterations), hash) {
            try? resetFailures()
            return .success
        }
        let failures = failureCount + 1
        try? store.set(Data(String(failures).utf8), for: Keys.failures)
        if failures % Self.attemptsBeforeLockout == 0 {
            let until = now().addingTimeInterval(Self.lockoutDuration(level: failures / Self.attemptsBeforeLockout))
            try? store.set(Data(String(until.timeIntervalSince1970).utf8), for: Keys.lockedUntil)
            return .lockedOut(until: until)
        }
        return .failure(remainingAttempts: Self.attemptsBeforeLockout - failures % Self.attemptsBeforeLockout)
    }

    /// 30 s, 1 min, 2 min, … capped at 15 min.
    public static func lockoutDuration(level: Int) -> TimeInterval {
        min(30 * pow(2, Double(max(level, 1) - 1)), 900)
    }

    public static func isValid(_ code: String) -> Bool {
        code.count == length && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    // MARK: - Private

    private var failureCount: Int {
        guard let data = try? store.data(for: Keys.failures) else { return 0 }
        return String(bytes: data, encoding: .utf8).flatMap { Int($0) } ?? 0
    }

    private var lockedUntil: Date? {
        guard let data = try? store.data(for: Keys.lockedUntil),
              let seconds = String(bytes: data, encoding: .utf8).flatMap({ Double($0) }) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    private func resetFailures() throws {
        try store.remove(Keys.failures)
        try store.remove(Keys.lockedUntil)
    }

    private static func randomSalt() -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(status == errSecSuccess, "SecRandomCopyBytes failed")
        return Data(bytes)
    }

    static func derive(_ code: String, salt: Data, iterations: UInt32) -> Data {
        var derived = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        let password = Array(code.utf8)
        let status = salt.withUnsafeBytes { saltBytes in
            password.withUnsafeBufferPointer { passwordBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBytes.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self) }, password.count,
                    saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations,
                    &derived, derived.count
                )
            }
        }
        precondition(status == kCCSuccess, "PBKDF2 failed")
        return Data(derived)
    }

    static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
