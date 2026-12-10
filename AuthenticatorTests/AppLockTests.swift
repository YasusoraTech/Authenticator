//
//  AppLockTests.swift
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
import XCTest
@testable import Authenticator

private final class MockAuthenticator: DeviceOwnerAuthenticator {
    var availability: Error?
    var biometryKind: BiometryKind = .faceID
    private(set) var reasons: [String] = []
    private(set) var cancelCount = 0
    private var completions: [(Result<Void, Error>) -> Void] = []

    func availabilityError() -> Error? { availability }

    func authenticate(reason: String, completion: @escaping (Result<Void, Error>) -> Void) {
        reasons.append(reason)
        completions.append(completion)
    }

    func cancel() { cancelCount += 1 }

    /// Answers the oldest prompt that hasn't been answered yet.
    func finish(_ result: Result<Void, Error>) {
        XCTAssertFalse(completions.isEmpty, "No prompt is waiting for an answer")
        guard !completions.isEmpty else {
            return
        }
        completions.removeFirst()(result)
    }

    var promptCount: Int { reasons.count }
}

final class AppLockTests: XCTestCase {
    // XCTest makes a new instance for each test, so each test starts with its own empty settings.
    private let suiteName = "AppLockTests.\(UUID().uuidString)"
    // A unique suite name always yields a store.
    // swiftlint:disable:next force_unwrapping
    private lazy var defaults = UserDefaults(suiteName: suiteName)!
    private lazy var settings = Settings(userDefaults: defaults)
    private let authenticator = MockAuthenticator()

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeLock(enabled: Bool, isAvailable: Bool = true) -> AppLock {
        settings.requiresDeviceOwnerAuthentication = enabled
        return AppLock(settings: settings, authenticator: authenticator, isAvailable: isAvailable)
    }

    func testSettingIsOffByDefault() {
        XCTAssertFalse(settings.requiresDeviceOwnerAuthentication)
        let lock = AppLock(settings: settings, authenticator: authenticator, isAvailable: true)
        XCTAssertFalse(lock.isEnabled)
        XCTAssertEqual(lock.setting, AppLockSetting(isEnabled: false, biometryKind: .faceID))
    }

    func testDisabledLockNeverLocks() {
        let lock = makeLock(enabled: false)
        lock.lock()
        lock.appDidBecomeActive()
        XCTAssertFalse(lock.isLocked)
        XCTAssertEqual(authenticator.promptCount, 0)

        var ran = false
        lock.whenUnlocked { ran = true }
        XCTAssertTrue(ran)
    }

    func testUnavailableLockNeverLocksAndIsHiddenFromSettings() {
        let lock = makeLock(enabled: true, isAvailable: false)
        XCTAssertFalse(lock.isEnabled)
        XCTAssertNil(lock.setting)
        lock.lock()
        XCTAssertFalse(lock.isLocked)
    }

    func testOpeningTheAppAsksOnceAndUnlocksOnSuccess() {
        let lock = makeLock(enabled: true)
        var changes = 0
        lock.didChangeState = { changes += 1 }

        lock.lock()
        XCTAssertTrue(lock.isLocked)
        XCTAssertEqual(authenticator.promptCount, 0, "The prompt waits until the app is active")

        lock.appDidBecomeActive()
        XCTAssertEqual(authenticator.promptCount, 1)
        XCTAssertTrue(lock.isAuthenticating)

        // The prompt makes the app inactive and active again; that must not open a second prompt.
        lock.appDidBecomeActive()
        XCTAssertEqual(authenticator.promptCount, 1)

        var ran = false
        lock.whenUnlocked { ran = true }
        XCTAssertFalse(ran, "Actions wait for the unlock")

        authenticator.finish(.success(()))
        XCTAssertFalse(lock.isLocked)
        XCTAssertFalse(lock.isAuthenticating)
        XCTAssertNil(lock.failureMessage)
        XCTAssertTrue(ran)
        XCTAssertGreaterThan(changes, 0)

        // Becoming active again while unlocked doesn't ask.
        lock.appDidBecomeActive()
        XCTAssertEqual(authenticator.promptCount, 1)
    }

    func testCancellingKeepsTheLockAndDoesNotAskAgainOnItsOwn() {
        let lock = makeLock(enabled: true)
        lock.lock()
        lock.appDidBecomeActive()
        authenticator.finish(.failure(LAError(.userCancel)))

        XCTAssertTrue(lock.isLocked)
        XCTAssertFalse(lock.isAuthenticating)
        XCTAssertNil(lock.failureMessage, "Cancelling isn't an error")

        lock.appDidBecomeActive()
        XCTAssertEqual(authenticator.promptCount, 1, "Cancelling the prompt must not reopen it in a loop")

        // The button on the lock screen asks again.
        lock.unlock()
        XCTAssertEqual(authenticator.promptCount, 2)
        lock.unlock()
        XCTAssertEqual(authenticator.promptCount, 2, "Only one prompt at a time")
        authenticator.finish(.success(()))
        XCTAssertFalse(lock.isLocked)
    }

    func testFailureShowsAMessageAndStaysLocked() {
        let lock = makeLock(enabled: true)
        lock.lock()
        lock.appDidBecomeActive()
        authenticator.finish(.failure(LAError(.authenticationFailed)))
        XCTAssertTrue(lock.isLocked)
        XCTAssertEqual(lock.failureMessage, "Authentication failed. Try again.")

        lock.unlock()
        XCTAssertNil(lock.failureMessage, "The message clears while trying again")
    }

    func testGoingToTheBackgroundLocksAgainAndIgnoresTheOldPrompt() {
        let lock = makeLock(enabled: true)
        lock.lock()
        lock.appDidBecomeActive()
        authenticator.finish(.success(()))
        XCTAssertFalse(lock.isLocked)

        // Background, then back: asks again.
        lock.lock()
        XCTAssertTrue(lock.isLocked)
        lock.appDidBecomeActive()
        XCTAssertEqual(authenticator.promptCount, 2)

        // Background while the prompt is open: it's cancelled, and its late answer can't open the new lock.
        lock.lock()
        XCTAssertEqual(authenticator.cancelCount, 1)
        XCTAssertFalse(lock.isAuthenticating)
        authenticator.finish(.success(()))
        XCTAssertTrue(lock.isLocked, "An answer from before the app locked again must not unlock it")

        lock.appDidBecomeActive()
        XCTAssertEqual(authenticator.promptCount, 3)
        authenticator.finish(.success(()))
        XCTAssertFalse(lock.isLocked)
    }

    func testDeviceWithoutPasscodeDoesNotLockThePersonOut() {
        let lock = makeLock(enabled: true)
        lock.lock()
        authenticator.availability = LAError(.passcodeNotSet)
        lock.appDidBecomeActive()
        XCTAssertFalse(lock.isLocked)
        XCTAssertEqual(authenticator.promptCount, 0)
    }

    func testOtherUnavailabilityShowsAMessage() {
        let lock = makeLock(enabled: true)
        lock.lock()
        authenticator.availability = LAError(.notInteractive)
        lock.appDidBecomeActive()
        XCTAssertTrue(lock.isLocked)
        XCTAssertNotNil(lock.failureMessage)
        XCTAssertEqual(authenticator.promptCount, 0)

        authenticator.availability = nil
        lock.unlock()
        authenticator.finish(.success(()))
        XCTAssertFalse(lock.isLocked)
    }

    func testTurningOnAsksFirst() {
        let lock = makeLock(enabled: false)
        var messages: [String?] = []
        lock.setEnabled(true) { messages.append($0) }
        XCTAssertFalse(settings.requiresDeviceOwnerAuthentication, "Not on until the person authenticates")
        XCTAssertEqual(authenticator.promptCount, 1)
        XCTAssertFalse(lock.isLocked, "Turning the lock on doesn't lock the app")

        authenticator.finish(.success(()))
        XCTAssertTrue(settings.requiresDeviceOwnerAuthentication)
        XCTAssertTrue(lock.isEnabled)
        XCTAssertEqual(messages, [nil])
        XCTAssertFalse(lock.isLocked)
    }

    func testTurningOnStaysOffWhenCancelledOrFailed() {
        let lock = makeLock(enabled: false)
        var messages: [String?] = []
        lock.setEnabled(true) { messages.append($0) }
        authenticator.finish(.failure(LAError(.userCancel)))
        lock.setEnabled(true) { messages.append($0) }
        authenticator.finish(.failure(LAError(.authenticationFailed)))
        XCTAssertFalse(settings.requiresDeviceOwnerAuthentication)
        XCTAssertEqual(messages, [nil, "Authentication failed. Try again."])
    }

    func testTurningOnWithoutAPasscodeExplainsWhy() {
        let lock = makeLock(enabled: false)
        authenticator.availability = LAError(.passcodeNotSet)
        var message: String?
        lock.setEnabled(true) { message = $0 }
        XCTAssertEqual(authenticator.promptCount, 0)
        XCTAssertFalse(settings.requiresDeviceOwnerAuthentication)
        XCTAssertEqual(message, "Set a passcode for this device in the Settings app to lock Authenticator.")
    }

    func testTurningOff() {
        let lock = makeLock(enabled: true)
        var called = false
        lock.setEnabled(false) { message in
            XCTAssertNil(message)
            called = true
        }
        XCTAssertTrue(called)
        XCTAssertFalse(settings.requiresDeviceOwnerAuthentication)
        lock.lock()
        XCTAssertFalse(lock.isLocked)
    }

    func testSettingText() {
        XCTAssertEqual(AppLockSetting(isEnabled: true, biometryKind: .faceID).title, "Require Face ID")
        XCTAssertEqual(AppLockSetting(isEnabled: true, biometryKind: .faceID).footer,
                       "Ask for Face ID or your device passcode each time you open Authenticator.")
        XCTAssertEqual(AppLockSetting(isEnabled: true, biometryKind: .touchID).title, "Require Touch ID")
        XCTAssertEqual(AppLockSetting(isEnabled: false, biometryKind: .none).title, "Require Passcode")
        XCTAssertEqual(AppLockSetting(isEnabled: false, biometryKind: .none).footer,
                       "Ask for your device passcode each time you open Authenticator.")
    }

    func testMessages() {
        XCTAssertNil(AppLock.message(for: LAError(.userCancel)))
        XCTAssertNil(AppLock.message(for: LAError(.systemCancel)))
        XCTAssertNil(AppLock.message(for: LAError(.appCancel)))
        XCTAssertNotNil(AppLock.message(for: LAError(.biometryLockout)))
        XCTAssertNotNil(AppLock.message(for: NSError(domain: "Other", code: 1)))
    }
}

// MARK: Settings screen
extension AppLockTests {
    @MainActor
    func testSettingsScreenShowsTheLockSwitch() throws {
        var actions: [TokenLibraryAction] = []
        let screen = LibraryViewController(library: TokenLibrary(), selection: .all, digitGroupSize: 2,
                                           appLock: AppLockSetting(isEnabled: false, biometryKind: .faceID),
                                           onSelect: { actions.append($0) })
        screen.loadViewIfNeeded()
        let table: UITableView = screen.tableView
        XCTAssertEqual(screen.numberOfSections(in: table), 7)
        XCTAssertEqual(screen.tableView(table, titleForHeaderInSection: 4), "Security")
        XCTAssertEqual(screen.tableView(table, titleForFooterInSection: 4),
                       "Ask for Face ID or your device passcode each time you open Authenticator.")
        XCTAssertEqual(screen.tableView(table, titleForHeaderInSection: 5), "General")

        let path = IndexPath(row: 0, section: 4)
        let cell = screen.tableView(table, cellForRowAt: path)
        XCTAssertEqual((cell.contentConfiguration as? UIListContentConfiguration)?.text, "Require Face ID")
        XCTAssertFalse(screen.tableView(table, shouldHighlightRowAt: path))
        let toggle = try XCTUnwrap(cell.accessoryView as? UISwitch)
        XCTAssertFalse(toggle.isOn)

        toggle.isOn = true
        toggle.sendActions(for: .valueChanged)
        XCTAssertEqual(actions.count, 1)
        guard case .setAppLock(true)? = actions.first else {
            return XCTFail("Expected the switch to turn the lock on, got \(actions)")
        }

        // The screen follows the saved setting, so a cancelled prompt puts the switch back.
        screen.update(library: TokenLibrary(), selection: .all, digitGroupSize: 2,
                      appLock: AppLockSetting(isEnabled: true, biometryKind: .faceID))
        let refreshed = screen.tableView(table, cellForRowAt: path)
        XCTAssertEqual((refreshed.accessoryView as? UISwitch)?.isOn, true)
    }

    @MainActor
    func testSettingsScreenPutsTheSwitchBackWhenTheSettingDidNotChange() throws {
        let setting = AppLockSetting(isEnabled: false, biometryKind: .faceID)
        let screen = LibraryViewController(library: TokenLibrary(), selection: .all, digitGroupSize: 2, appLock: setting,
                                           onSelect: { _ in })
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 2_000))
        window.rootViewController = screen
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        screen.tableView.layoutIfNeeded()

        let cell = try XCTUnwrap(screen.tableView.cellForRow(at: IndexPath(row: 0, section: 4)))
        let toggle = try XCTUnwrap(cell.accessoryView as? UISwitch)
        toggle.isOn = true

        // Turning the lock on was cancelled: the app refreshes with the same, unchanged setting.
        screen.update(library: TokenLibrary(), selection: .all, digitGroupSize: 2, appLock: setting)
        XCTAssertFalse(toggle.isOn)
    }

    @MainActor
    func testSettingsScreenHidesTheLockWhenUnavailable() {
        let screen = LibraryViewController(library: TokenLibrary(), selection: .all, digitGroupSize: 2, appLock: nil, onSelect: { _ in })
        screen.loadViewIfNeeded()
        XCTAssertEqual(screen.numberOfSections(in: screen.tableView), 6)
        XCTAssertEqual(screen.tableView(screen.tableView, titleForHeaderInSection: 4), "General")
    }

    @MainActor
    func testLockScreenShowsTheUnlockMethod() throws {
        var taps = 0
        let screen = LockViewController { taps += 1 }
        screen.update(isAuthenticating: false, message: "Authentication failed. Try again.", unlockMethodName: "Face ID")
        let button = try XCTUnwrap(screen.view.findView(identifier: "unlock") as? UIButton)
        XCTAssertEqual(button.configuration?.title, "Unlock with Face ID")
        XCTAssertTrue(button.isEnabled)
        button.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(taps, 1)

        screen.update(isAuthenticating: true, message: nil, unlockMethodName: "Face ID")
        XCTAssertFalse(button.isEnabled)
    }
}

private extension UIView {
    func findView(identifier: String) -> UIView? {
        if accessibilityIdentifier == identifier {
            return self
        }
        for subview in subviews {
            if let found = subview.findView(identifier: identifier) {
                return found
            }
        }
        return nil
    }
}
