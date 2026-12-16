//
//  TokenScannerViewController.swift
//  Authenticator
//
//  Copyright (c) 2013-2026 Authenticator authors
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
import AVFoundation

final class TokenScannerViewController: UIViewController, QRScannerDelegate {
    enum EntryMode {
        case setupKey, setupLinks, qrPhoto

        var title: String {
            switch self {
            case .setupKey:
                return "Enter Setup Key"
            case .setupLinks:
                return "Paste Setup Links"
            case .qrPhoto:
                return "Choose Photo of QR"
            }
        }
        var accessibilityLabel: String { self == .setupKey ? "Manual token entry" : title }
        var permissionMessage: String {
            switch self {
            case .setupKey:
                return "Allow camera access to scan a setup QR code, or enter the key manually."
            case .setupLinks:
                return "Allow camera access to scan setup QR codes, or paste setup links."
            case .qrPhoto:
                return "Allow camera access to scan the transfer QR code, or choose a photo of it."
            }
        }
    }

    var entryMode: EntryMode = .setupKey
    private let scanner = QRScanner()
    private let videoLayer = AVCaptureVideoPreviewLayer()

    private var viewModel: TokenScanner.ViewModel
    private let dispatchAction: (TokenScanner.Action) -> Void

    private lazy var permissionView: UIView = makePermissionView()

    // MARK: Initialization

    init(viewModel: TokenScanner.ViewModel, dispatchAction: @escaping (TokenScanner.Action) -> Void) {
        self.viewModel = viewModel
        self.dispatchAction = dispatchAction
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(with viewModel: TokenScanner.ViewModel) {
        self.viewModel = viewModel
    }

    // MARK: View Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = UIColor.black

        configureNavigationBar()

        videoLayer.videoGravity = .resizeAspectFill
        videoLayer.frame = view.layer.bounds
        view.layer.addSublayer(videoLayer)

        if CommandLine.isDemo {
            // If this is a demo, display an image in place of the AVCaptureVideoPreviewLayer.
            let imageView = UIImageView(frame: view.bounds)
            imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            imageView.contentMode = .scaleAspectFill
            imageView.image = UIImage.demoScannerImage()
            view.addSubview(imageView)
        }

        let overlayView = ScannerOverlayView(frame: view.bounds)
        overlayView.isUserInteractionEnabled = false
        view.addSubview(overlayView)

        var manual = UIButton.Configuration.filled()
        manual.title = entryMode.title
        manual.image = UIImage(systemName: "keyboard")
        manual.imagePadding = 8
        manual.cornerStyle = .capsule
        manual.baseBackgroundColor = .white
        manual.baseForegroundColor = .black
        manual.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 22)
        manual.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.rounded(.headline, weight: .semibold)
            return attributes
        }
        let manualButton = UIButton(configuration: manual)
        manualButton.addTarget(self, action: #selector(addTokenManually), for: .touchUpInside)
        manualButton.accessibilityLabel = entryMode.accessibilityLabel
        manualButton.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(manualButton)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            manualButton.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            manualButton.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -24),
        ])

        permissionView.frame = view.bounds
        permissionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        permissionView.isHidden = true
        view.addSubview(permissionView)
    }

    /// Shown instead of the camera when camera access is off, with a button to Settings.
    private func makePermissionView() -> UIView {
        let container = UIView()
        container.backgroundColor = .canvas

        let icon = UIImageView(image: UIImage(systemName: "camera.viewfinder",
                                              withConfiguration: UIImage.SymbolConfiguration(pointSize: 48, weight: .light)))
        icon.tintColor = .authenticatorAccent

        let heading = UILabel()
        heading.text = "Camera Access"
        heading.font = .rounded(.title2, weight: .bold)
        heading.adjustsFontForContentSizeCategory = true
        heading.textAlignment = .center

        let message = UILabel()
        message.text = entryMode.permissionMessage
        message.font = .preferredFont(forTextStyle: .body)
        message.adjustsFontForContentSizeCategory = true
        message.textColor = .secondaryLabel
        message.textAlignment = .center
        message.numberOfLines = 0

        var configuration = UIButton.Configuration.filled()
        configuration.title = "Open Settings"
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = .authenticatorAccent
        configuration.baseForegroundColor = .onAccent
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20)
        let settings = UIButton(configuration: configuration)
        settings.addTarget(self, action: #selector(editPermissions), for: .touchUpInside)

        // Typing the key doesn't need the camera, so it stays available without camera access.
        var manualConfiguration = UIButton.Configuration.plain()
        manualConfiguration.title = entryMode.title
        manualConfiguration.image = UIImage(systemName: "keyboard")
        manualConfiguration.imagePadding = 8
        manualConfiguration.baseForegroundColor = .authenticatorAccent
        let manual = UIButton(configuration: manualConfiguration)
        manual.accessibilityLabel = entryMode.accessibilityLabel
        manual.addTarget(self, action: #selector(addTokenManually), for: .touchUpInside)

        let content = UIStackView(arrangedSubviews: [icon, heading, message, settings, manual])
        content.axis = .vertical
        content.spacing = 14
        content.alignment = .center
        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.centerYAnchor.constraint(equalTo: container.safeAreaLayoutGuide.centerYAnchor),
            content.leadingAnchor.constraint(equalTo: container.layoutMarginsGuide.leadingAnchor, constant: 12),
            content.trailingAnchor.constraint(equalTo: container.layoutMarginsGuide.trailingAnchor, constant: -12),
            settings.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            manual.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        return container
    }

    private func configureNavigationBar() {
        title = "Scan QR Code"
        navigationItem.largeTitleDisplayMode = .never
        // The camera view is always dark, so keep the bar light-on-dark in either appearance.
        let bar = UINavigationBarAppearance()
        bar.configureWithTransparentBackground()
        bar.titleTextAttributes = [.foregroundColor: UIColor.white, .font: UIFont.rounded(.headline, weight: .semibold)]
        let button = UIBarButtonItemAppearance()
        button.normal.titleTextAttributes = [.foregroundColor: UIColor.white]
        bar.buttonAppearance = button
        bar.doneButtonAppearance = button
        navigationItem.standardAppearance = bar
        navigationItem.scrollEdgeAppearance = bar
        navigationItem.compactAppearance = bar
        let cancel = UIBarButtonItem.cancelButton(target: self, action: #selector(TokenScannerViewController.cancel))
        cancel.tintColor = .white
        navigationItem.leftBarButtonItem = cancel
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        videoLayer.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        if CommandLine.isDemo {
            return
        }
        switch QRScanner.authorizationStatus {
        case .notDetermined:
            QRScanner.requestAccess { [weak self] accessGranted in
                if accessGranted {
                    self?.startScanning()
                } else {
                    self?.showMissingAccessMessage()
                }
            }
        case .authorized:
            startScanning()
        case .denied:
            showMissingAccessMessage()
        case .restricted:
            // There's nothing we can do if camera access is restricted.
            // This should only ever be reached if camera restrictions are changed while the app is running, because if
            // the app is launched with restrictions already enabled, the deviceCanScan check will return false.
            dispatchAction(.beginManualTokenEntry)
        @unknown default:
            // In the event of an unknown future enum case, fall back to manual entry.
            dispatchAction(.beginManualTokenEntry)
        }
    }

    private func startScanning() {
        scanner.delegate = self
        scanner.start(success: { [weak self] captureSession in
            self?.videoLayer.session = captureSession
        }, failure: { [weak self] error in
            self?.dispatchAction(.scannerError(error))
        })
    }

    private func showMissingAccessMessage() {
        permissionView.isHidden = false
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        scanner.stop()
    }

    // MARK: Target Actions

    @objc
    func cancel() {
        dispatchAction(.cancel)
    }

    @objc
    func addTokenManually() {
        dispatchAction(.beginManualTokenEntry)
    }

    @objc
    func editPermissions() {
        dispatchAction(.showApplicationSettings)
    }

    // MARK: QRScannerDelegate

    private var lastScanTime = Date(timeIntervalSince1970: 0)
    private let minimumScanInterval: TimeInterval = 1

    func handleDecodedText(_ text: String) {
        guard viewModel.isScanning else {
            return
        }

        let now = Date()
        if now.timeIntervalSince(lastScanTime) > minimumScanInterval {
            lastScanTime = now
            dispatchAction(.scannerDecodedText(text))
        }
    }
}
