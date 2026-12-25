import Foundation
import Combine
import CoreKit
import SecurityKit

/// Drives every passcode flow: unlock, create, change, disable.
@MainActor
public final class PasscodeViewModel {
    public enum Purpose: Equatable {
        /// Lock screen; biometrics offered when allowed.
        case unlock(allowBiometrics: Bool)
        case create
        case change
        case disable
    }

    public enum Outcome: Equatable {
        case unlocked, created, changed, disabled, cancelled
    }

    enum Step: Equatable {
        case verifyCurrent
        case enterNew
        case confirmNew(String)
    }

    public struct State: Equatable {
        public var title: String
        public var message: String?
        public var isError: Bool
        public var filled: Int
        public var isInputEnabled: Bool
        public var biometricSymbol: String?
        public var canCancel: Bool
    }

    public enum Event: Equatable { case wrongCode, success }

    @Published public private(set) var state: State
    public let events = PassthroughSubject<Event, Never>()
    public var onFinish: ((Outcome) -> Void)?

    public let purpose: Purpose
    private let passcode: PasscodeService
    private let biometrics: BiometricAuthenticating?
    private var step: Step
    private var entered = ""
    private var didAutoPromptBiometrics = false

    public init(purpose: Purpose, passcode: PasscodeService, biometrics: BiometricAuthenticating?) {
        self.purpose = purpose
        self.passcode = passcode
        if case .unlock(let allowed) = purpose, allowed, let biometrics, biometrics.availableKind != .none {
            self.biometrics = biometrics
        } else {
            self.biometrics = nil
        }
        step = purpose == .create ? .enterNew : .verifyCurrent
        let isUnlock = purpose == .unlock(allowBiometrics: true) || purpose == .unlock(allowBiometrics: false)
        state = State(
            title: "", message: nil, isError: false, filled: 0,
            isInputEnabled: true, biometricSymbol: nil, canCancel: !isUnlock
        )
        render(message: nil)
        refreshLockout()
    }

    public var length: Int { PasscodeService.length }

    /// Lock screen shows the system biometric prompt once, right after appearing.
    public func onAppear() async {
        guard biometrics != nil, !didAutoPromptBiometrics, passcode.lockoutRemaining == nil else { return }
        didAutoPromptBiometrics = true
        await useBiometrics()
    }

    public func useBiometrics() async {
        guard let biometrics, state.isInputEnabled else { return }
        if await biometrics.authenticate(reason: "Вход в приложение «\(AppInfo.displayName)»") {
            events.send(.success)
            onFinish?(.unlocked)
        }
    }

    public func input(_ digit: Int) {
        guard state.isInputEnabled, entered.count < length, (0...9).contains(digit) else { return }
        entered.append(String(digit))
        state.filled = entered.count
        state.isError = false
        if entered.count == length { complete(entered) }
    }

    public func deleteLast() {
        guard state.isInputEnabled, !entered.isEmpty else { return }
        entered.removeLast()
        state.filled = entered.count
    }

    public func cancel() {
        guard state.canCancel else { return }
        onFinish?(.cancelled)
    }

    /// Called every second by the view while locked out; re-enables input when time is up.
    public func refreshLockout() {
        guard step == .verifyCurrent else { return }
        if let remaining = passcode.lockoutRemaining {
            state.isInputEnabled = false
            state.message = "Слишком много попыток. Повторите через \(Self.duration(remaining))"
            state.isError = true
        } else if !state.isInputEnabled {
            state.isInputEnabled = true
            render(message: nil)
        }
    }

    // MARK: - Private

    private func complete(_ code: String) {
        entered = ""
        switch step {
        case .verifyCurrent:
            switch passcode.verify(code) {
            case .success:
                if purpose == .change {
                    step = .enterNew
                    render(message: nil)
                } else {
                    events.send(.success)
                    finishVerified()
                }
            case .failure(let remaining):
                fail("Неверный код. Осталось попыток: \(remaining)")
            case .lockedOut:
                fail(nil)
                refreshLockout()
            }
        case .enterNew:
            step = .confirmNew(code)
            render(message: nil)
        case .confirmNew(let first):
            guard first == code else {
                step = .enterNew
                fail("Коды не совпали. Придумайте код заново")
                return
            }
            do {
                try passcode.setPasscode(code)
                events.send(.success)
                onFinish?(purpose == .change ? .changed : .created)
            } catch {
                step = .enterNew
                fail("Не удалось сохранить код")
            }
        }
    }

    private func finishVerified() {
        switch purpose {
        case .unlock: onFinish?(.unlocked)
        case .disable:
            try? passcode.removePasscode()
            onFinish?(.disabled)
        case .create, .change: break
        }
    }

    private func fail(_ message: String?) {
        state.filled = 0
        render(message: message)
        state.isError = message != nil
        events.send(.wrongCode)
    }

    private func render(message: String?) {
        state.filled = entered.count
        state.message = message
        state.isError = false
        state.biometricSymbol = step == .verifyCurrent ? biometrics.map { $0.availableKind.symbol } : nil
        switch (purpose, step) {
        case (.unlock, _): state.title = "Введите код"
        case (.disable, _): state.title = "Введите текущий код"
        case (.change, .verifyCurrent): state.title = "Введите текущий код"
        case (_, .enterNew): state.title = "Придумайте код из 4 цифр"
        case (_, .confirmNew): state.title = "Повторите код"
        case (.create, .verifyCurrent): state.title = "Введите код"
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return total >= 60 ? String(format: "%d:%02d", total / 60, total % 60) : "\(total) с"
    }
}
