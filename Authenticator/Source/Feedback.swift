//
//  Feedback.swift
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

/// App-wide messages: errors as alerts, successes as a short toast, and a blocking spinner for
/// slow work such as encrypting a backup. Call from the main thread, like the rest of the UI code.
enum Feedback {
    private static weak var toast: UIView?
    private static weak var progress: UIView?

    // MARK: Errors

    /// Shows an error in an alert with an OK button, on top of whatever is on screen.
    static func showError(_ message: String) {
        hideProgress()
        guard let presenter = topViewController() else {
            return
        }
        let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        presenter.present(alert, animated: true)
    }

    // MARK: Successes

    /// Shows a short confirmation near the top of the screen. It doesn't block touches.
    static func showSuccess(_ message: String) {
        hideProgress()
        guard let window = keyWindow() else {
            return
        }
        toast?.removeFromSuperview()

        let banner = makeBanner(message, for: window)
        window.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.centerXAnchor.constraint(equalTo: window.centerXAnchor),
            banner.topAnchor.constraint(equalTo: window.safeAreaLayoutGuide.topAnchor, constant: 8),
            banner.leadingAnchor.constraint(greaterThanOrEqualTo: window.leadingAnchor, constant: 20),
        ])
        toast = banner

        banner.alpha = 0
        banner.transform = CGAffineTransform(translationX: 0, y: -16)
        UIView.animate(withDuration: 0.25) {
            banner.alpha = 1
            banner.transform = .identity
        }
        UIView.animate(withDuration: 0.3, delay: 2, options: [.beginFromCurrentState]) {
            banner.alpha = 0
            banner.transform = CGAffineTransform(translationX: 0, y: -16)
        } completion: { _ in
            banner.removeFromSuperview()
        }
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    /// The toast itself: a checkmark and the message on a card. The caller adds it to `window`.
    private static func makeBanner(_ message: String, for window: UIWindow) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
        icon.tintColor = .authenticatorAccent
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let label = UILabel()
        label.text = message
        label.font = .rounded(.subheadline, weight: .semibold)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false

        let banner = UIView()
        banner.backgroundColor = .card
        banner.layer.cornerRadius = 22
        banner.layer.cornerCurve = .continuous
        // A CGColor doesn't follow light and dark mode, so resolve it for the window's current appearance.
        banner.layer.borderColor = UIColor.cardBorder.resolvedColor(with: window.traitCollection).cgColor
        banner.layer.borderWidth = 1
        banner.layer.shadowColor = UIColor.black.cgColor
        banner.layer.shadowOpacity = 0.12
        banner.layer.shadowRadius = 12
        banner.layer.shadowOffset = CGSize(width: 0, height: 4)
        banner.isUserInteractionEnabled = false
        banner.isAccessibilityElement = true
        banner.accessibilityLabel = message
        banner.translatesAutoresizingMaskIntoConstraints = false
        banner.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: banner.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: banner.topAnchor, constant: 11),
            stack.bottomAnchor.constraint(equalTo: banner.bottomAnchor, constant: -11),
        ])
        return banner
    }

    // MARK: Progress

    struct Progress {
        private let remove: () -> Void

        init(view: UIView?) {
            remove = { [weak view] in view?.removeFromSuperview() }
        }

        func hide() { remove() }
    }

    /// Covers the screen with a spinner and a short message until `hideProgress()` is called.
    @discardableResult
    static func showProgress(_ message: String) -> Progress {
        guard let window = keyWindow() else {
            return Progress(view: nil)
        }
        progress?.removeFromSuperview()

        let spinner = UIActivityIndicatorView(style: .large)
        spinner.color = .authenticatorAccent
        spinner.startAnimating()
        let label = UILabel()
        label.text = message
        label.font = .rounded(.headline, weight: .semibold)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.textAlignment = .center
        label.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [spinner, label])
        stack.axis = .vertical
        stack.spacing = 14
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false

        let card = UIView()
        card.backgroundColor = .card
        card.layer.cornerRadius = 24
        card.layer.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        let overlay = UIView(frame: window.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.backgroundColor = UIColor.black.withAlphaComponent(0.2)
        overlay.accessibilityViewIsModal = true
        overlay.addSubview(card)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -22),
            card.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            card.widthAnchor.constraint(greaterThanOrEqualToConstant: 160),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: overlay.leadingAnchor, constant: 40),
        ])
        window.addSubview(overlay)
        progress = overlay
        UIAccessibility.post(notification: .screenChanged, argument: label)
        return Progress(view: overlay)
    }

    static func hideProgress() {
        progress?.removeFromSuperview()
    }

    // MARK: Finding the screen

    private static func keyWindow() -> UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            // Messages go under the lock screen, so they're still there once the person unlocks the app.
            .filter { !($0.rootViewController is LockViewController) }
        return windows.first(where: \.isKeyWindow) ?? windows.first { $0.windowLevel == .normal } ?? windows.first
    }

    private static func topViewController() -> UIViewController? {
        var top = keyWindow()?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}

/// Haptic feedback through one shared generator, so the Taptic Engine can be warmed up before it's needed.
enum Haptics {
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    /// Call when feedback is likely soon (e.g. a finger touches down on a card) to avoid a delay on the first tap.
    static func prepare() {
        notificationGenerator.prepare()
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        notificationGenerator.notificationOccurred(type)
    }
}
