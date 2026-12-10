//
//  AppLock.swift
//  Authenticator
//
//  Copyright (c) 2026 Yasusora Technologies AB
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import LocalAuthentication
import UIKit

/// The kind of biometrics a device offers, used to name the lock in Settings and on the lock screen.
enum BiometryKind {
    case none
    case touchID
    case faceID
    case opticID

    /// The name of the method used to unlock: the biometrics, or the device passcode when there are none.
    var unlockMethodName: String {
        switch self {
        case .none:
            return "Passcode"
        case .touchID:
            return "Touch ID"
        case .faceID:
            return "Face ID"
        case .opticID:
            return "Optic ID"
        }
    }
}

/// What the Settings screen shows for the lock: whether it's on, and what unlocks it on this device.
struct AppLockSetting: Equatable {
    var isEnabled: Bool
    var biometryKind: BiometryKind

    /// The Settings row, such as "Require Face ID".
    var title: String {
        "Require \(biometryKind.unlockMethodName)"
    }

    /// The explanation under the Settings row.
    var footer: String {
        let method = biometryKind == .none
            ? "your device passcode"
            : "\(biometryKind.unlockMethodName) or your device passcode"
        return "Ask for \(method) each time you open Authenticator."
    }
}

/// Asks the device owner to prove who they are, with biometrics or the device passcode.
protocol DeviceOwnerAuthenticator: AnyObject {
    /// Whether the device can authenticate its owner right now. Returns `nil` when it can, or the error that stops it.
    func availabilityError() -> Error?
    /// The biometrics this device offers.
    var biometryKind: BiometryKind { get }
    /// Shows the system prompt. `completion` is called once, on the main queue.
    func authenticate(reason: String, completion: @escaping (Result<Void, Error>) -> Void)
    /// Dismisses a prompt that is on screen, if any. Its completion may still be called, with an error.
    func cancel()
}

/// Authenticates with LocalAuthentication: Face ID, Touch ID or Optic ID, falling back to the device passcode.
final class LocalDeviceOwnerAuthenticator: DeviceOwnerAuthenticator {
    private let policy = LAPolicy.deviceOwnerAuthentication
    private var context: LAContext?

    func availabilityError() -> Error? {
        biometryKind = Self.currentBiometryKind()
        var error: NSError?
        guard !LAContext().canEvaluatePolicy(policy, error: &error) else {
            return nil
        }
        if let error {
            return error
        }
        return LAError(.passcodeNotSet)
    }

    /// Settings asks for this each time the accounts refresh, so it's worked out once and again after each check of
    /// `availabilityError()`, in case the person set up biometrics since.
    private(set) lazy var biometryKind: BiometryKind = Self.currentBiometryKind()

    private static func currentBiometryKind() -> BiometryKind {
        let probe = LAContext()
        // `biometryType` is only set once `canEvaluatePolicy` has been called.
        _ = probe.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch probe.biometryType {
        case .faceID:
            return .faceID
        case .touchID:
            return .touchID
        case .none:
            return .none
        default:
            if #available(iOS 17.0, *), probe.biometryType == .opticID {
                return .opticID
            }
            return .none
        }
    }

    func authenticate(reason: String, completion: @escaping (Result<Void, Error>) -> Void) {
        cancel()
        let prompt = LAContext()
        context = prompt
        prompt.evaluatePolicy(policy, localizedReason: reason) { [weak self, weak prompt] success, error in
            DispatchQueue.main.async {
                if let self, let prompt, self.context === prompt {
                    self.context = nil
                }
                if success {
                    completion(.success(()))
                } else if let error {
                    completion(.failure(error))
                } else {
                    completion(.failure(LAError(.authenticationFailed)))
                }
            }
        }
    }

    func cancel() {
        context?.invalidate()
        context = nil
    }
}

/// Keeps the accounts hidden behind Face ID, Touch ID or the device passcode when the app opens, if the person
/// turned that on in Settings.
///
/// The lock closes when the app launches and each time it goes to the background. It asks to unlock once each time
/// the app becomes active while locked; if the person cancels, the lock screen offers a button to try again.
final class AppLock {
    private let settings: Settings
    private let authenticator: DeviceOwnerAuthenticator
    /// Whether the lock can be turned on at all. It can't in the demo and screenshot builds.
    let isAvailable: Bool

    /// Whether the accounts are hidden behind the lock screen.
    private(set) var isLocked = false
    /// Whether a system prompt is on screen.
    private(set) var isAuthenticating = false
    /// Why the last attempt to unlock failed, to show on the lock screen.
    private(set) var failureMessage: String?

    /// Called on the main queue whenever `isLocked`, `isAuthenticating` or `failureMessage` change.
    var didChangeState: (() -> Void)?

    /// Whether the next time the app becomes active should open the system prompt on its own.
    private var promptsWhenActive = false
    /// Counts the times the lock has closed, so a prompt from an earlier time can't open a later one.
    private var lockCount = 0
    private var actionsAfterUnlock: [() -> Void] = []

    /// - Parameter isAvailable: `false` turns the lock off entirely, as in the demo and screenshot builds.
    init(settings: Settings, authenticator: DeviceOwnerAuthenticator, isAvailable: Bool) {
        self.settings = settings
        self.authenticator = authenticator
        self.isAvailable = isAvailable
    }

    /// Whether the person turned the lock on in Settings.
    var isEnabled: Bool {
        isAvailable && settings.requiresDeviceOwnerAuthentication
    }

    /// The biometrics this device offers, if any, to unlock the app with.
    var biometryKind: BiometryKind {
        authenticator.biometryKind
    }

    /// What unlocks the app on this device, such as "Face ID", or "Passcode" on a device without biometrics.
    var unlockMethodName: String {
        biometryKind.unlockMethodName
    }

    /// What the Settings screen shows for the lock, or `nil` when it can't be turned on.
    var setting: AppLockSetting? {
        isAvailable ? AppLockSetting(isEnabled: isEnabled, biometryKind: biometryKind) : nil
    }

    // MARK: App lifecycle

    /// Closes the lock if it's turned on. Call it when the app launches and when it goes to the background.
    func lock() {
        guard isEnabled else {
            return
        }
        lockCount += 1
        if isAuthenticating {
            authenticator.cancel()
            isAuthenticating = false
        }
        isLocked = true
        promptsWhenActive = true
        failureMessage = nil
        didChangeState?()
    }

    /// Opens the system prompt if the app is locked and hasn't asked since it was locked. Call it each time the app
    /// becomes active: the prompt itself makes the app inactive and then active again, so asking every time would
    /// open the prompt again as soon as the person cancels it.
    func appDidBecomeActive() {
        guard isLocked, promptsWhenActive, !isAuthenticating else {
            return
        }
        promptsWhenActive = false
        unlock()
    }

    /// Opens the system prompt and, if the person passes it, the lock.
    func unlock() {
        guard isLocked, !isAuthenticating else {
            return
        }
        guard isEnabled else {
            finishUnlocking()
            return
        }
        if let error = authenticator.availabilityError() {
            if LAError.Code(error) == .passcodeNotSet {
                // Without a passcode the device can't ask for anything, so the lock would never open.
                finishUnlocking()
            } else {
                failureMessage = Self.message(for: error)
                didChangeState?()
            }
            return
        }

        isAuthenticating = true
        failureMessage = nil
        didChangeState?()
        let attempt = lockCount
        authenticator.authenticate(reason: "Unlock to see your accounts.") { [weak self] result in
            // Ignore a prompt that was cancelled because the app went to the background and locked again.
            guard let self, self.isAuthenticating, attempt == self.lockCount else {
                return
            }
            self.isAuthenticating = false
            switch result {
            case .success:
                self.finishUnlocking()
            case .failure(let error):
                self.failureMessage = Self.message(for: error)
                self.didChangeState?()
            }
        }
    }

    /// Runs `action` now, or once the person unlocks the app.
    func whenUnlocked(_ action: @escaping () -> Void) {
        if isLocked {
            actionsAfterUnlock.append(action)
        } else {
            action()
        }
    }

    private func finishUnlocking() {
        isLocked = false
        isAuthenticating = false
        promptsWhenActive = false
        failureMessage = nil
        didChangeState?()
        let actions = actionsAfterUnlock
        actionsAfterUnlock = []
        actions.forEach { $0() }
    }

    // MARK: Settings

    /// Turns the lock on or off. Turning it on asks the person to authenticate first, to be sure they can unlock the
    /// app later. `completion` is called on the main queue with a message to show if the setting didn't change, or
    /// `nil` if it changed or the person cancelled.
    func setEnabled(_ enabled: Bool, completion: @escaping (_ errorMessage: String?) -> Void) {
        guard isAvailable else {
            completion(nil)
            return
        }
        guard enabled else {
            settings.requiresDeviceOwnerAuthentication = false
            if isLocked { finishUnlocking() }
            completion(nil)
            return
        }
        guard !settings.requiresDeviceOwnerAuthentication else {
            completion(nil)
            return
        }
        guard !isAuthenticating else {
            completion(nil)
            return
        }
        if let error = authenticator.availabilityError() {
            if LAError.Code(error) == .passcodeNotSet {
                completion("Set a passcode for this device in the Settings app to lock Authenticator.")
            } else {
                completion(Self.message(for: error) ?? "This device can't lock Authenticator right now.")
            }
            return
        }

        isAuthenticating = true
        let method = unlockMethodName
        authenticator.authenticate(reason: "Confirm that you can unlock Authenticator with \(method).") { [weak self] result in
            guard let self else {
                return
            }
            self.isAuthenticating = false
            switch result {
            case .success:
                self.settings.requiresDeviceOwnerAuthentication = true
                completion(nil)
            case .failure(let error):
                completion(Self.message(for: error))
            }
        }
    }

    // MARK: Messages

    /// A message to show for a failed attempt, or `nil` when the person or the system simply cancelled the prompt.
    static func message(for error: Error) -> String? {
        guard let code = LAError.Code(error) else {
            return "Couldn't unlock: \(error.localizedDescription)"
        }
        switch code {
        case .userCancel, .appCancel, .systemCancel, .userFallback:
            return nil
        case .authenticationFailed:
            return "Authentication failed. Try again."
        case .passcodeNotSet:
            return "Set a passcode for this device in the Settings app."
        case .biometryLockout:
            return "Biometrics are locked. Unlock with your device passcode."
        default:
            return "Couldn't unlock: \(error.localizedDescription)"
        }
    }
}

private extension LAError.Code {
    /// The LocalAuthentication code of `error`, or `nil` if it came from somewhere else.
    init?(_ error: Error) {
        guard let laError = error as? LAError else {
            return nil
        }
        self = laError.code
    }
}
