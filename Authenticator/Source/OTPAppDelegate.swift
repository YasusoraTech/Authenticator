//
//  OTPAppDelegate.swift
//  Authenticator
//
//  Copyright (c) 2013-2023 Authenticator authors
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
import OneTimePassword

@main
class OTPAppDelegate: UIResponder, UIApplicationDelegate {
    let app = AppController()

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Info.deviceName = UIDevice.current.model
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = OTPSceneDelegate.self
        return configuration
    }
}

/// Owns the app's single window. The token store and UI state live in the app delegate's `AppController`.
final class OTPSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var lockScreen: LockScreenPresenter?

    private var app: AppController? {
        (UIApplication.shared.delegate as? OTPAppDelegate)?.app
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene, let app else {
            return
        }
        let newWindow = UIWindow(windowScene: windowScene)
        newWindow.tintColor = .authenticatorAccent
        if CommandLine.isScreenshotDark {
            newWindow.overrideUserInterfaceStyle = .dark
        }
        newWindow.rootViewController = app.rootViewController
        newWindow.makeKeyAndVisible()
        self.window = newWindow

        // Cover the accounts before the first frame, if the person asked for Face ID or the passcode on opening.
        let presenter = LockScreenPresenter(appLock: app.appLock, mainWindow: newWindow)
        app.appLock.didChangeState = { [weak presenter] in presenter?.update() }
        self.lockScreen = presenter
        app.appLock.lock()

        if let url = connectionOptions.urlContexts.first?.url {
            DispatchQueue.main.async { [weak self] in self?.handleWhenUnlocked(url) }
        }
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        // Ensure the UI is updated with the latest view model whenever the app returns from the background.
        app?.updateView()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        app?.appLock.appDidBecomeActive()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // Lock now, so the app switcher's snapshot shows the lock screen and opening the app asks again.
        app?.appLock.lock()
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let url = URLContexts.first?.url {
            handleWhenUnlocked(url)
        }
    }

    /// Asks to add the token in `url` once the person has unlocked the app, so it can't be added from behind the lock.
    private func handleWhenUnlocked(_ url: URL) {
        guard let app else {
            return
        }
        app.appLock.whenUnlocked { [weak self] in self?.handle(url) }
    }

    private func handle(_ url: URL) {
        guard let app else {
            return
        }
        guard let token = try? Token(url: url) else {
            Feedback.showError("This link doesn’t contain a valid token.")
            return
        }
        let message: String
        if let displayName = token.displayName {
            message = "Do you want to add a token for “\(displayName)”?"
        } else {
            message = "Do you want to add this token?"
        }
        let alert = UIAlertController(title: "Add Token", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak app] _ in
            app?.addTokenFromURL(token)
        })
        var presenter = window?.rootViewController
        while let presented = presenter?.presentedViewController { presenter = presented }
        presenter?.present(alert, animated: true)
    }
}
