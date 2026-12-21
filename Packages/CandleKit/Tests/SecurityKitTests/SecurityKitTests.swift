import XCTest
import Persistence
@testable import SecurityKit

@MainActor
final class PasscodeServiceTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 1_000_000)
    private var store = InMemorySecureStore()

    private func service() -> PasscodeService {
        PasscodeService(store: store, iterations: 1_000, now: { [unowned self] in clock })
    }

    func testStoresSaltedHashNotTheCode() throws {
        let passcode = service()
        XCTAssertFalse(passcode.isPasscodeSet)
        try passcode.setPasscode("1234")
        XCTAssertTrue(passcode.isPasscodeSet)
        let hash = try XCTUnwrap(store.data(for: "passcode.hash"))
        let salt = try XCTUnwrap(store.data(for: "passcode.salt"))
        XCTAssertEqual(hash.count, 32)
        XCTAssertEqual(salt.count, 16)
        XCTAssertNil(hash.range(of: Data("1234".utf8)))

        // Same code, new salt → different hash.
        try passcode.setPasscode("1234")
        XCTAssertNotEqual(try store.data(for: "passcode.hash"), hash)
    }

    func testRejectsMalformedCodes() {
        let passcode = service()
        for code in ["123", "12345", "12a4", "١٢٣٤", ""] {
            XCTAssertThrowsError(try passcode.setPasscode(code)) { XCTAssertEqual($0 as? PasscodeError, .invalidFormat) }
        }
    }

    func testVerifyAndAttemptCounter() throws {
        let passcode = service()
        try passcode.setPasscode("2580")
        XCTAssertEqual(passcode.verify("0000"), .failure(remainingAttempts: 4))
        XCTAssertEqual(passcode.verify("1111"), .failure(remainingAttempts: 3))
        XCTAssertEqual(passcode.verify("2580"), .success)
        // Success resets the counter.
        XCTAssertEqual(passcode.verify("0000"), .failure(remainingAttempts: 4))
    }

    func testLockoutEscalatesAndSurvivesRestart() throws {
        try service().setPasscode("2580")
        for _ in 0..<4 { _ = service().verify("0000") }
        guard case .lockedOut(let until) = service().verify("0000") else { return XCTFail("expected lockout") }
        XCTAssertEqual(until.timeIntervalSince(clock), 30)
        // Even the right code is refused while locked (new instance = app restart).
        XCTAssertEqual(service().verify("2580"), .lockedOut(until: until))
        XCTAssertEqual(service().lockoutRemaining, 30)

        clock += 31
        XCTAssertNil(service().lockoutRemaining)
        for _ in 0..<4 { _ = service().verify("0000") }
        guard case .lockedOut(let second) = service().verify("0000") else { return XCTFail("expected second lockout") }
        XCTAssertEqual(second.timeIntervalSince(clock), 60)
        XCTAssertEqual(PasscodeService.lockoutDuration(level: 10), 900)
    }

    func testRemoveClearsEverything() throws {
        let passcode = service()
        try passcode.setPasscode("1234")
        _ = passcode.verify("0000")
        try passcode.removePasscode()
        XCTAssertFalse(passcode.isPasscodeSet)
        XCTAssertNil(try store.data(for: "passcode.failures"))
    }

    func testConstantTimeCompare() {
        XCTAssertTrue(PasscodeService.constantTimeEqual(Data([1, 2, 3]), Data([1, 2, 3])))
        XCTAssertFalse(PasscodeService.constantTimeEqual(Data([1, 2, 3]), Data([1, 2, 4])))
        XCTAssertFalse(PasscodeService.constantTimeEqual(Data([1, 2]), Data([1, 2, 3])))
    }

    func testProductionIterationCountIsFastEnough() throws {
        let passcode = PasscodeService(store: InMemorySecureStore())
        try passcode.setPasscode("1234")
        let start = Date()
        XCTAssertEqual(passcode.verify("1234"), .success)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }
}

@MainActor
final class AppLockControllerTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 0)

    private func make(passcodeSet: Bool, autoLock: AutoLockTimeout) throws -> AppLockController {
        let passcode = PasscodeService(store: InMemorySecureStore(), iterations: 1_000)
        if passcodeSet { try passcode.setPasscode("1234") }
        let defaults = UserDefaults(suiteName: "lock-tests")!
        defaults.removePersistentDomain(forName: "lock-tests")
        let settings = SettingsStore(defaults: defaults)
        settings.autoLock = autoLock
        return AppLockController(passcode: passcode, settings: settings, now: { [unowned self] in clock })
    }

    func testLockedOnLaunchOnlyWithPasscode() throws {
        XCTAssertTrue(try make(passcodeSet: true, autoLock: .thirtySeconds).isLocked)
        XCTAssertFalse(try make(passcodeSet: false, autoLock: .thirtySeconds).isLocked)
    }

    func testAutoLockRespectsTimeout() throws {
        let lock = try make(passcodeSet: true, autoLock: .thirtySeconds)
        lock.unlock()
        lock.didEnterBackground()
        clock += 10
        lock.willEnterForeground()
        XCTAssertFalse(lock.isLocked)
        lock.didEnterBackground()
        clock += 30
        lock.willEnterForeground()
        XCTAssertTrue(lock.isLocked)
    }

    func testImmediateLock() throws {
        let lock = try make(passcodeSet: true, autoLock: .immediately)
        lock.unlock()
        lock.didEnterBackground()
        lock.willEnterForeground()
        XCTAssertTrue(lock.isLocked)
    }

    func testForegroundWithoutBackgroundDoesNotLock() throws {
        let lock = try make(passcodeSet: true, autoLock: .immediately)
        lock.unlock()
        lock.willEnterForeground()
        XCTAssertFalse(lock.isLocked)
    }
}
