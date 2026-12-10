//
//  LockScreen.swift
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

import UIKit

/// Covers the app's window with the lock screen while the app is locked.
final class LockScreenPresenter {
    private let appLock: AppLock
    private weak var mainWindow: UIWindow?
    private var window: UIWindow?
    private var lockViewController: LockViewController?

    init(appLock: AppLock, mainWindow: UIWindow) {
        self.appLock = appLock
        self.mainWindow = mainWindow
    }

    /// Shows, refreshes or hides the lock screen to match the lock.
    func update() {
        guard appLock.isLocked else {
            hide()
            return
        }
        if window == nil {
            show()
        }
        lockViewController?.update(isAuthenticating: appLock.isAuthenticating, message: appLock.failureMessage,
                                   unlockMethodName: appLock.unlockMethodName)
    }

    private func show() {
        guard let mainWindow, let scene = mainWindow.windowScene else {
            return
        }
        // Put away the keyboard, which would otherwise stay above the lock screen.
        mainWindow.endEditing(true)
        let controller = LockViewController { [weak appLock] in appLock?.unlock() }
        let lockWindow = UIWindow(windowScene: scene)
        lockWindow.windowLevel = .alert + 1
        lockWindow.tintColor = mainWindow.tintColor
        lockWindow.overrideUserInterfaceStyle = mainWindow.overrideUserInterfaceStyle
        lockWindow.rootViewController = controller
        lockWindow.makeKeyAndVisible()
        mainWindow.accessibilityElementsHidden = true
        self.window = lockWindow
        lockViewController = controller
    }

    private func hide() {
        guard let window else {
            return
        }
        window.isHidden = true
        self.window = nil
        lockViewController = nil
        mainWindow?.accessibilityElementsHidden = false
        mainWindow?.makeKey()
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }
}

/// The screen that hides the accounts while the app is locked, with a button to try unlocking again.
final class LockViewController: UIViewController {
    private let onUnlock: () -> Void
    private let messageLabel = UILabel()
    private let unlockButton = UIButton(type: .system)

    init(onUnlock: @escaping () -> Void) {
        self.onUnlock = onUnlock
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .canvas
        view.accessibilityIdentifier = "lockScreen"
        view.accessibilityViewIsModal = true

        let icon = UIImageView(image: UIImage(systemName: "lock.fill"))
        icon.tintColor = .authenticatorAccent
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .semibold)
        icon.isAccessibilityElement = false

        let titleLabel = UILabel()
        titleLabel.text = "Authenticator Is Locked"
        titleLabel.font = .preferredFont(forTextStyle: .title2)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityTraits = .header

        messageLabel.font = .preferredFont(forTextStyle: .body)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.textColor = .secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.isHidden = true

        var configuration = UIButton.Configuration.filled()
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = .authenticatorAccent
        configuration.baseForegroundColor = .onAccent
        configuration.buttonSize = .large
        unlockButton.configuration = configuration
        unlockButton.accessibilityIdentifier = "unlock"
        unlockButton.addAction(UIAction { [weak self] _ in self?.onUnlock() }, for: .primaryActionTriggered)

        let stack = UIStackView(arrangedSubviews: [icon, titleLabel, messageLabel, unlockButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.setCustomSpacing(28, after: messageLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let margins = view.layoutMarginsGuide
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
        ])
        update(isAuthenticating: false, message: nil, unlockMethodName: "Passcode")
    }

    func update(isAuthenticating: Bool, message: String?, unlockMethodName: String) {
        loadViewIfNeeded()
        messageLabel.text = message
        messageLabel.isHidden = message == nil
        unlockButton.configuration?.title = "Unlock with \(unlockMethodName)"
        unlockButton.isEnabled = !isAuthenticating
    }
}
