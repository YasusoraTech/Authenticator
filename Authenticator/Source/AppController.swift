//
//  AppController.swift
//  Authenticator
//
//  Copyright (c) 2016-2023 Authenticator authors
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

import Foundation
import UIKit
import SafariServices
import OneTimePassword

class AppController {
    private let store: TokenStore
    private let settings: Settings
    /// Hides the accounts behind Face ID, Touch ID or the device passcode, if the person turned that on.
    let appLock: AppLock
    private var component: Root {
        didSet {
            updateView()
        }
    }
    private lazy var libraryControls = TokenLibraryControls(
        store: store,
        settings: settings,
        appLock: appLock,
        presenter: { [weak self] in
            guard let self else {
                return nil
            }
            let top = self.topViewController(presentedFrom: self.rootViewController)
            // With nothing presented, use the accounts' navigation controller, so editors opened from
            // Settings push onto it.
            return top === self.container ? self.view : top
        },
        didChange: { [weak self] in self?.updateView() }
    )
    private lazy var view: RootViewController = {
        let controller = RootViewController(
            viewModel: currentViewModel(),
            dispatchAction: self.handleAction,
            dispatchLibraryAction: { [weak self] action in self?.libraryControls.handle(action) }
        )
        controller.updateLibrary(store.library, selection: libraryControls.selection, digitGroupSize: settings.digitGroupSize,
                                 appLock: appLock.setting)
        return controller
    }()
    private lazy var container: SplitLayoutViewController = {
        let sidebar = LibraryViewController(
            mode: .sidebar, library: store.library, selection: libraryControls.selection,
            digitGroupSize: settings.digitGroupSize, appLock: appLock.setting
        ) { [weak self] action in
            self?.libraryControls.handle(action)
        }
        return SplitLayoutViewController(main: view, sidebar: sidebar)
    }()
    private var refreshTimer: Timer? {
        willSet {
            // Invalidate the old timer
            refreshTimer?.invalidate()
        }
    }

    init() {
        do {
            if CommandLine.isDemo {
                // If this is a demo, use a token store of mock data, not backed by the keychain.
                store = DemoTokenStore()
            } else {
                store = try KeychainTokenStore(
                    keychain: Keychain.sharedInstance,
                    userDefaults: UserDefaults.standard
                )
            }
        } catch {
            // If the TokenStore could not be created, the app is unusable.
            fatalError("Failed to load token store: \(error)")
        }

        settings = Settings(userDefaults: .standard)
        // The demo and screenshot builds never lock, so they always show their accounts.
        appLock = AppLock(settings: settings, authenticator: LocalDeviceOwnerAuthenticator(), isAvailable: !CommandLine.isDemo)

        // If this is a demo, show the scanner even in the simulator.
        // The camera check is slow, so it isn't done during launch: it runs in the background and Root asks for the
        // result only when a token is being added.
        component = Root(deviceCanScan: QRScanner.deviceCanScan || CommandLine.isDemo)
        QRScanner.warmUp()
    }

    @objc
    func updateView() {
        let model = currentViewModel()
        view.update(with: model)
        view.updateLibrary(store.library, selection: libraryControls.selection, digitGroupSize: settings.digitGroupSize,
                           appLock: appLock.setting)
        container.updateSidebar(library: store.library, selection: libraryControls.selection,
                                digitGroupSize: settings.digitGroupSize, appLock: appLock.setting)
    }

    private func currentViewModel() -> Root.ViewModel {
        let selection = libraryControls.selection
        let library = store.library
        let tokens = store.persistentTokens.filter { library.includes($0.identifier, in: selection) }
        let (model, nextRefreshTime) = component.viewModel(with: tokens, at: .currentDisplayTime(),
                                                           digitGroupSize: settings.digitGroupSize,
                                                           canReorder: selection == .all, library: library,
                                                           showTags: library.showsTags != false)
        setTimer(withNextRefreshTime: nextRefreshTime)
        return model
    }

    private func setTimer(withNextRefreshTime nextRefreshTime: Date) {
        guard !CommandLine.isDemo, nextRefreshTime != .distantFuture else {
            refreshTimer = nil
            return
        }
        // The view updates often (e.g. on every keystroke); keep the scheduled timer when it already fires on time.
        if let refreshTimer, refreshTimer.isValid, refreshTimer.fireDate == nextRefreshTime {
            return
        }
        let timer = Timer(fireAt: nextRefreshTime,
                          interval: 0,
                          target: self,
                          selector: #selector(updateView),
                          userInfo: nil,
                          repeats: false)
        // Add the new timer to the main run loop
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    // MARK: - Update

    private func handleAction(_ action: Root.Action) {
        do {
            let sideEffect = try component.update(with: action, library: store.library)
            if let effect = sideEffect {
                handleEffect(effect)
            }
        } catch {
            print("ERROR: \(error)")
        }
    }

    private func handleEvent(_ event: Root.Event) {
        let sideEffect = component.update(with: event)
        if let effect = sideEffect {
            handleEffect(effect)
        }
    }

    private func handleEffect(_ effect: Root.Effect) {
        switch effect {
        case let .addToken(token, tags, success, failure):
            do {
                try store.addToken(token, tags: tags)
                handleEvent(success)
            } catch {
                handleEvent(failure(error))
            }

        case let .saveToken(token, persistentToken, tags, success, failure):
            do {
                try store.saveToken(token, toPersistentToken: persistentToken, tags: tags)
                handleEvent(success)
            } catch {
                handleEvent(failure(error))
            }

        case let .updatePersistentToken(persistentToken, failure):
            do {
                try store.updatePersistentToken(persistentToken)
                updateView()
            } catch {
                handleEvent(failure(error))
            }

        case let .moveToken(fromIndex, toIndex, failure):
            do {
                try store.moveTokenFromIndex(fromIndex, toIndex: toIndex)
                updateView()
            } catch {
                handleEvent(failure(error))
            }

        case let .deletePersistentToken(persistentToken, failure):
            confirmDeletion(of: persistentToken, failure: failure)

        case let .showErrorMessage(message):
            Feedback.showError(message)
            generateHapticFeedback(for: .error)

        case let .showSuccessMessage(message):
            Feedback.showSuccess(message)
            generateHapticFeedback(for: .success)

        case .passwordCopied:
            // The token card animates its own "Copied" label.
            generateHapticFeedback(for: .success)
            UIAccessibility.post(notification: .announcement, argument: "Copied")

        case .showApplicationSettings:
            guard let applicationSettingsURL = URL(string: UIApplication.openSettingsURLString) else {
                handleEffect(.showErrorMessage("Failed to open application settings."))
                return
            }
            UIApplication.shared.open(applicationSettingsURL)

        case let .openURL(url):
            let safariViewController = SFSafariViewController(url: url)
            let presenter = topViewController(presentedFrom: rootViewController)
            presenter.present(safariViewController, animated: true)

        case let .setDigitGroupSize(digitGroupSize):
            settings.digitGroupSize = digitGroupSize
            updateView()
        }
    }

    private func topViewController(presentedFrom viewController: UIViewController) -> UIViewController {
        guard let presentedViewController = viewController.presentedViewController,
              !presentedViewController.isBeingDismissed else {
            return viewController
        }
        return topViewController(presentedFrom: presentedViewController)
    }

    private func generateHapticFeedback(for notificationFeedbackType: UINotificationFeedbackGenerator.FeedbackType) {
        Haptics.notify(notificationFeedbackType)
    }

    // MARK: - Public

    var rootViewController: UIViewController {
        return container
    }

    func addTokenFromURL(_ token: Token) {
        handleAction(.addTokenFromURL(token))
    }

    private func confirmDeletion(of persistentToken: PersistentToken, failure: @escaping (Error) -> Root.Event) {
        let messagePrefix = persistentToken.token.displayName.map({ "The token “\($0)”" }) ?? "The unnamed token"
        let message = messagePrefix + " will be permanently deleted from this device."

        let alert = UIAlertController(title: "Delete Token?", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive, handler: { [weak self] _ in
            self?.permanentlyDelete(persistentToken, failure: failure)
        }))
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        let presenter = topViewController(presentedFrom: rootViewController)
        presenter.present(alert, animated: true)
    }

    private func permanentlyDelete(_ persistentToken: PersistentToken, failure: @escaping (Error) -> Root.Event) {
        do {
            try store.deletePersistentToken(persistentToken)
            updateView()
        } catch {
            handleEvent(failure(error))
        }
    }
}

extension Token {
    /// The issuer and name, in a form suitable for alerts. Nil when the token has neither.
    var displayName: String? {
        switch (!name.isEmpty, !issuer.isEmpty) {
        case (true, true):
            return "\(issuer): \(name)"
        case (true, false):
            return name
        case (false, true):
            return issuer
        case (false, false):
            return nil
        }
    }
}

private extension DisplayTime {
    static func currentDisplayTime() -> DisplayTime {
        if CommandLine.isDemo {
            // If this is a demo, use a constant time.
            return DisplayTime.demoTime
        }
        return DisplayTime(date: Date())
    }
}
