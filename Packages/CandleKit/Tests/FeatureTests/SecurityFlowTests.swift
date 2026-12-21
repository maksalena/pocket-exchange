import XCTest
import Combine
import Persistence
import SecurityKit
@testable import LockFeature
@testable import SettingsFeature

@MainActor
final class PasscodeViewModelTests: XCTestCase {
    private func service(code: String? = nil) throws -> PasscodeService {
        let service = PasscodeService(store: InMemorySecureStore(), iterations: 1_000)
        if let code { try service.setPasscode(code) }
        return service
    }

    private func type(_ code: String, into viewModel: PasscodeViewModel) {
        code.compactMap(\.wholeNumberValue).forEach(viewModel.input)
    }

    func testCreateRequiresMatchingConfirmation() throws {
        let passcode = try service()
        let viewModel = PasscodeViewModel(purpose: .create, passcode: passcode, biometrics: nil)
        var outcome: PasscodeViewModel.Outcome?
        var events: [PasscodeViewModel.Event] = []
        let subscription = viewModel.events.sink { events.append($0) }
        viewModel.onFinish = { outcome = $0 }
        XCTAssertEqual(viewModel.state.title, "Придумайте код из 4 цифр")
        XCTAssertTrue(viewModel.state.canCancel)

        type("1234", into: viewModel)
        XCTAssertEqual(viewModel.state.title, "Повторите код")
        XCTAssertEqual(viewModel.state.filled, 0)
        type("1243", into: viewModel)
        XCTAssertEqual(viewModel.state.message, "Коды не совпали. Придумайте код заново")
        XCTAssertEqual(events, [.wrongCode])
        XCTAssertFalse(passcode.isPasscodeSet)

        type("5678", into: viewModel)
        type("5678", into: viewModel)
        XCTAssertEqual(outcome, .created)
        XCTAssertEqual(passcode.verify("5678"), .success)
        subscription.cancel()
    }

    func testDeleteAndInputBounds() throws {
        let viewModel = PasscodeViewModel(purpose: .create, passcode: try service(), biometrics: nil)
        viewModel.input(1)
        viewModel.input(2)
        viewModel.deleteLast()
        XCTAssertEqual(viewModel.state.filled, 1)
        viewModel.input(42)
        XCTAssertEqual(viewModel.state.filled, 1)
    }

    func testUnlockWrongThenRightAndCannotCancel() throws {
        let viewModel = PasscodeViewModel(purpose: .unlock(allowBiometrics: false), passcode: try service(code: "2580"), biometrics: nil)
        var outcome: PasscodeViewModel.Outcome?
        viewModel.onFinish = { outcome = $0 }
        XCTAssertFalse(viewModel.state.canCancel)
        XCTAssertNil(viewModel.state.biometricSymbol)
        viewModel.cancel()
        XCTAssertNil(outcome)
        type("0000", into: viewModel)
        XCTAssertEqual(viewModel.state.message, "Неверный код. Осталось попыток: 4")
        XCTAssertTrue(viewModel.state.isError)
        type("2580", into: viewModel)
        XCTAssertEqual(outcome, .unlocked)
    }

    func testLockoutDisablesInput() throws {
        let viewModel = PasscodeViewModel(purpose: .unlock(allowBiometrics: false), passcode: try service(code: "2580"), biometrics: nil)
        for _ in 0..<5 { type("0000", into: viewModel) }
        XCTAssertFalse(viewModel.state.isInputEnabled)
        XCTAssertTrue(viewModel.state.message?.hasPrefix("Слишком много попыток. Повторите через") == true)
        viewModel.input(2)
        XCTAssertEqual(viewModel.state.filled, 0)
        XCTAssertEqual(PasscodeViewModel.duration(29.2), "30 с")
        XCTAssertEqual(PasscodeViewModel.duration(125), "2:05")
    }

    func testBiometricUnlockPromptsOnceOnAppear() async throws {
        let biometrics = StubBiometricAuthenticator(kind: .faceID, result: true)
        let viewModel = PasscodeViewModel(purpose: .unlock(allowBiometrics: true), passcode: try service(code: "2580"), biometrics: biometrics)
        var outcome: PasscodeViewModel.Outcome?
        viewModel.onFinish = { outcome = $0 }
        XCTAssertEqual(viewModel.state.biometricSymbol, "faceid")
        await viewModel.onAppear()
        await viewModel.onAppear()
        XCTAssertEqual(biometrics.requests, 1)
        XCTAssertEqual(outcome, .unlocked)
    }

    func testFailedBiometricsFallsBackToCode() async throws {
        let biometrics = StubBiometricAuthenticator(kind: .faceID, result: false)
        let viewModel = PasscodeViewModel(purpose: .unlock(allowBiometrics: true), passcode: try service(code: "2580"), biometrics: biometrics)
        var outcome: PasscodeViewModel.Outcome?
        viewModel.onFinish = { outcome = $0 }
        await viewModel.onAppear()
        XCTAssertNil(outcome)
        XCTAssertTrue(viewModel.state.isInputEnabled)
    }

    func testBiometricsHiddenWhenNotAllowedOrUnavailable() throws {
        let unavailable = PasscodeViewModel(
            purpose: .unlock(allowBiometrics: true), passcode: try service(code: "2580"), biometrics: StubBiometricAuthenticator(kind: .none)
        )
        XCTAssertNil(unavailable.state.biometricSymbol)
        let disabled = PasscodeViewModel(
            purpose: .unlock(allowBiometrics: false), passcode: try service(code: "2580"), biometrics: StubBiometricAuthenticator()
        )
        XCTAssertNil(disabled.state.biometricSymbol)
    }

    func testChangeFlowVerifiesOldCode() throws {
        let passcode = try service(code: "1111")
        let viewModel = PasscodeViewModel(purpose: .change, passcode: passcode, biometrics: nil)
        var outcome: PasscodeViewModel.Outcome?
        viewModel.onFinish = { outcome = $0 }
        XCTAssertEqual(viewModel.state.title, "Введите текущий код")
        type("9999", into: viewModel)
        XCTAssertEqual(viewModel.state.title, "Введите текущий код")
        type("1111", into: viewModel)
        XCTAssertEqual(viewModel.state.title, "Придумайте код из 4 цифр")
        type("2222", into: viewModel)
        type("2222", into: viewModel)
        XCTAssertEqual(outcome, .changed)
        XCTAssertEqual(passcode.verify("2222"), .success)
    }

    func testDisableRemovesPasscode() throws {
        let passcode = try service(code: "1111")
        let viewModel = PasscodeViewModel(purpose: .disable, passcode: passcode, biometrics: nil)
        var outcome: PasscodeViewModel.Outcome?
        viewModel.onFinish = { outcome = $0 }
        type("1111", into: viewModel)
        XCTAssertEqual(outcome, .disabled)
        XCTAssertFalse(passcode.isPasscodeSet)
    }
}

@MainActor
final class SettingsViewModelTests: XCTestCase {
    private func make(
        passcode code: String? = nil,
        biometrics: StubBiometricAuthenticator = StubBiometricAuthenticator()
    ) throws -> (SettingsViewModel, SettingsStore, PasscodeService) {
        let defaults = UserDefaults(suiteName: "settings-tests")!
        defaults.removePersistentDomain(forName: "settings-tests")
        let settings = SettingsStore(defaults: defaults)
        let passcode = PasscodeService(store: InMemorySecureStore(), iterations: 1_000)
        if let code { try passcode.setPasscode(code) }
        var cache = 2_048_000
        let viewModel = SettingsViewModel(
            settings: settings, passcode: passcode, biometrics: biometrics, version: "1.0 (1)",
            cacheSize: { cache }, clearCache: { cache = 0 }
        )
        return (viewModel, settings, passcode)
    }

    func testPasscodeToggleRoutesToFlows() throws {
        let (viewModel, _, _) = try make()
        var created = false
        viewModel.onCreatePasscode = { created = true }
        XCTAssertFalse(viewModel.state.showsBiometrics)
        viewModel.setPasscodeEnabled(true)
        XCTAssertTrue(created)

        let (enabled, _, _) = try make(passcode: "1234")
        var disabled = false, changed = false
        enabled.onDisablePasscode = { disabled = true }
        enabled.onChangePasscode = { changed = true }
        XCTAssertTrue(enabled.state.showsBiometrics)
        enabled.setPasscodeEnabled(false)
        enabled.changePasscode()
        XCTAssertTrue(disabled)
        XCTAssertTrue(changed)
    }

    func testBiometricsRequireSuccessfulCheck() async throws {
        let biometrics = StubBiometricAuthenticator(kind: .faceID, result: false)
        let (viewModel, settings, _) = try make(passcode: "1234", biometrics: biometrics)
        await viewModel.setBiometricsEnabled(true)
        XCTAssertFalse(settings.biometricsEnabled)
        XCTAssertFalse(viewModel.state.biometricsEnabled)
        biometrics.result = true
        await viewModel.setBiometricsEnabled(true)
        XCTAssertTrue(settings.biometricsEnabled)
        await viewModel.setBiometricsEnabled(false)
        XCTAssertFalse(settings.biometricsEnabled)
    }

    func testRemovingPasscodeTurnsBiometricsOff() async throws {
        let (viewModel, settings, passcode) = try make(passcode: "1234")
        await viewModel.setBiometricsEnabled(true)
        try passcode.removePasscode()
        await viewModel.reload()
        XCTAssertFalse(viewModel.state.passcodeEnabled)
        XCTAssertFalse(settings.biometricsEnabled)
    }

    func testPreferencesAndCache() async throws {
        let (viewModel, settings, _) = try make()
        viewModel.setAutoLock(.fiveMinutes)
        viewModel.setRefreshInterval(30)
        viewModel.setRefreshInterval(7)
        XCTAssertEqual(settings.autoLock, .fiveMinutes)
        XCTAssertEqual(settings.refreshInterval, 30)
        await viewModel.reload()
        XCTAssertTrue(viewModel.state.cacheSizeText.contains("2"))
        var message: String?
        viewModel.onMessage = { message = $0 }
        await viewModel.clearCache()
        XCTAssertEqual(message, "Кэш очищен")
        XCTAssertEqual(viewModel.state.cacheSizeText, SettingsViewModel.bytes(0))
    }
}
