//
//  ImportViewController.swift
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

import PhotosUI
import UIKit
import UniformTypeIdentifiers

final class ImportViewController: UITableViewController, UIDocumentPickerDelegate, PHPickerViewControllerDelegate {
    private let coordinator: ImportCoordinator
    private let didChange: () -> Void
    private var source: TokenImport.Source? { coordinator.source }
    private var working: Bool { operationID != nil }
    private var operationID: UUID?
    private var operationProgress: Feedback.Progress?
    private var scanner: TokenScannerViewController?
    private var scanSession: UUID?
    private var lastScannedText: String?

    convenience init(store: TokenStore, didChange: @escaping () -> Void) {
        self.init(store: store, source: nil, didChange: didChange)
    }

    convenience init(store: TokenStore, source: TokenImport.Source?, didChange: @escaping () -> Void) {
        self.init(coordinator: ImportCoordinator(store: store, source: source), didChange: didChange)
    }

    private init(coordinator: ImportCoordinator, didChange: @escaping () -> Void) {
        self.coordinator = coordinator
        self.didChange = didChange
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = source?.rawValue ?? "Import from Another App"
        navigationItem.largeTitleDisplayMode = .never
        addCancelButtonIfPresented(action: #selector(cancel))
        view.backgroundColor = .canvas
    }

    @objc
    private func cancel() { closeEditor() }

    override func numberOfSections(in tableView: UITableView) -> Int { source == nil ? 1 : 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let source else {
            return TokenImport.Source.allCases.count
        }
        return section == 0 ? source.steps.count : source.methods.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard let source else {
            return "Which app has your accounts?"
        }
        return section == 0 ? "First, in \(source.rawValue)" : "Then, import here"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard let source else {
            return nil
        }
        if section == 0 {
            return source.exportNotice
        }
        return coordinator.progress
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.backgroundColor = .card
        var content = cell.defaultContentConfiguration()
        if let source {
            if indexPath.section == 0 {
                content.text = source.steps[indexPath.row]
                content.image = UIImage(systemName: "\(indexPath.row + 1).circle")
                content.imageProperties.tintColor = .secondaryLabel
                cell.selectionStyle = .none
                cell.accessibilityLabel = "Step \(indexPath.row + 1). \(source.steps[indexPath.row])"
            } else {
                let method = source.methods[indexPath.row]
                content.text = method.title
                content.textProperties.color = .authenticatorAccent
                content.image = UIImage(systemName: method.symbol)
                content.imageProperties.tintColor = .authenticatorAccent
                cell.accessibilityTraits.insert(.button)
            }
        } else {
            content.text = TokenImport.Source.allCases[indexPath.row].rawValue
            cell.accessoryType = .disclosureIndicator
        }
        content.textProperties.numberOfLines = 0
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !working else {
            return
        }
        guard let source else {
            let guide = ImportViewController(coordinator: coordinator.selecting(TokenImport.Source.allCases[indexPath.row]), didChange: didChange)
            navigationController?.pushViewController(guide, animated: true)
            return
        }
        guard indexPath.section == 1 else {
            return
        }
        switch source.methods[indexPath.row] {
        case .file:
            chooseFile()
        case .scan:
            scan()
        case .image:
            chooseImage()
        case .paste:
            paste()
        }
    }

    override func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
        source == nil || indexPath.section == 1
    }

    private func chooseFile() {
        // .item also allows exports with app-specific extensions such as .2fas.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
        picker.delegate = self
        present(picker, animated: true)
    }

    private func finishReading(_ result: Result<ImportCoordinator.Outcome, Error>) {
        guard navigationController?.viewControllers.contains(self) == true else {
            return
        }
        do {
            let outcome = try result.get()
            tableView.reloadData()
            switch outcome {
            case .review(let review):
                showPreview(review)
            case .waiting(let progress):
                showMessage(title: "Continue Transfer", message: progress)
            }
        } catch {
            if case TokenImport.Failure.cancelled = error {
                return
            }
            showMessage(title: "Couldn’t Import", message: (error as? TokenImport.Failure)?.localizedDescription
                        ?? TokenImport.Failure.invalidFile.localizedDescription)
        }
    }

    private func read(_ input: ImportInput, password: String? = nil) {
        guard !working else {
            return
        }
        let id = UUID()
        let progress = Feedback.showProgress(password == nil ? "Reading accounts…" : "Decrypting export…")
        operationID = id
        operationProgress = progress
        process(input, id: id, origin: navigationController?.topViewController, progress: progress, password: password)
    }

    private func process(_ input: ImportInput, id: UUID, origin: UIViewController?, progress: Feedback.Progress,
                         password: String? = nil) {
        guard operationID == id, let origin, navigationController?.topViewController === origin else {
            complete(.failure(TokenImport.Failure.cancelled), id: id, progress: progress)
            return
        }
        coordinator.read(input, password: password, acceptingIf: { [weak self, weak origin] in
            self?.operationID == id && self?.navigationController?.topViewController === origin
        }, completion: { [weak self] result in
            guard let self else {
                progress.hide()
                return
            }
            if case .failure(let error) = result, let request = error as? ImportCoordinator.PasswordRequest {
                progress.hide()
                guard self.operationID == id else {
                    return
                }
                self.operationID = nil
                self.operationProgress = nil
                self.askForPassword(request.input, message: request.failure.localizedDescription)
                return
            }
            self.complete(result, id: id, progress: progress)
        })
    }

    /// Asks for the export's password and reads the same input again. The password is
    /// only held for that read; cancelling leaves the import screen as it was.
    private func askForPassword(_ input: ImportInput, message: String) {
        guard navigationController?.viewControllers.contains(self) == true else {
            return
        }
        let alert = UIAlertController(title: "Enter Export Password", message: message, preferredStyle: .alert)
        alert.addTextField { field in
            field.isSecureTextEntry = true
            field.placeholder = "Password"
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Import", style: .default) { [weak self, weak alert] _ in
            self?.read(input, password: alert?.textFields?.first?.text ?? "")
        })
        (navigationController?.topViewController ?? self).present(alert, animated: true)
    }

    private func complete(_ result: Result<ImportCoordinator.Outcome, Error>, id: UUID, progress: Feedback.Progress) {
        progress.hide()
        guard operationID == id else {
            return
        }
        operationID = nil
        operationProgress = nil
        finishReading(result)
    }

    private func cancelInput() {
        coordinator.cancelReading()
        operationID = nil
        operationProgress?.hide()
        operationProgress = nil
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true {
            cancelInput()
        }
    }

    private func stopScanning() {
        cancelInput()
        scanner?.update(with: .init(isScanning: false))
        scanner = nil
        scanSession = nil
        lastScannedText = nil
    }

    private func showPreview(_ review: ImportReview) {
        stopScanning()
        // Back returns to the import choices. Secret-bearing text and a stopped camera
        // don't remain under the review screen.
        if let navigation = navigationController, let index = navigation.viewControllers.firstIndex(of: self),
           index + 1 < navigation.viewControllers.count {
            navigation.setViewControllers(Array(navigation.viewControllers.prefix(through: index)), animated: false)
        }
        let preview = ImportPreviewViewController(parsed: review.parsed, existing: review.existing) { [weak self] tokens in
            guard let self else {
                return
            }
            defer { self.didChange() }
            do {
                let summary = try self.coordinator.save(tokens, unreadable: review.parsed.issues.count)
                Feedback.showSuccess(summary.message)
                if let navigation = self.navigationController,
                   let index = navigation.viewControllers.firstIndex(of: self) {
                    if index > 0 {
                        navigation.setViewControllers(Array(navigation.viewControllers.prefix(upTo: index)), animated: true)
                    } else {
                        navigation.setViewControllers([self], animated: false)
                        navigation.dismiss(animated: true)
                    }
                }
                self.scanner = nil
            } catch {
                Feedback.showError(error.localizedDescription)
            }
        }
        navigationController?.pushViewController(preview, animated: true)
    }

    private func showMessage(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        (navigationController?.topViewController ?? self).present(alert, animated: true)
    }
}

// MARK: Input choices

extension ImportViewController {
    private func scan() {
        stopScanning()
        guard QRScanner.authorizationStatus != .restricted else {
            chooseCameraFallback()
            return
        }
        let session = UUID()
        scanSession = session
        let camera = TokenScannerViewController(viewModel: .init(isScanning: true)) { [weak self] action in
            guard let self, self.scanSession == session, let scanner = self.scanner,
                  self.navigationController?.topViewController === scanner else { return }
            switch action {
            case .scannerDecodedText(let text):
                guard !self.working, self.lastScannedText != text, scanner.presentedViewController == nil else {
                    return
                }
                self.lastScannedText = text
                self.read(.text(text))
            case .cancel:
                self.stopScanning()
                self.navigationController?.popViewController(animated: true)
            case .beginManualTokenEntry:
                self.stopScanning()
                self.navigationController?.popViewController(animated: false)
                self.chooseCameraFallback()
            case .showApplicationSettings:
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            case .scannerError:
                self.showMessage(title: "Camera Unavailable", message: "Choose a photo of the QR code instead.")
            }
        }
        camera.entryMode = source == .google ? .qrPhoto : .setupLinks
        scanner = camera
        navigationController?.pushViewController(camera, animated: true)
    }

    private func paste() {
        let editor = ImportTextViewController { [weak self] text in
            self?.read(.text(text))
        }
        navigationController?.pushViewController(editor, animated: true)
    }

    private func chooseCameraFallback() {
        if source == .google { chooseImage() } else { paste() }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let file = urls.first, !working else {
            return
        }
        if controller.presentingViewController != nil {
            controller.dismiss(animated: true) { [weak self] in self?.readFile(file) }
        } else {
            readFile(file)
        }
    }

    private func readFile(_ file: URL) {
        read(.file(file))
    }

    private func chooseImage() {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            guard let self, let provider = results.first?.itemProvider, !self.working else {
                return
            }
            let id = UUID()
            let progress = Feedback.showProgress("Reading QR image…")
            let origin = self.navigationController?.topViewController
            self.operationID = id
            self.operationProgress = progress
            // Read the provider's file while the callback owns it. No copy of the
            // unencrypted QR image is kept in the app's documents or temporary files.
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] file, _ in
                let result = Result { () -> ImportInput in
                    guard let file else { throw TokenImport.Failure.invalidFile }
                    return .data(try ImportInputReader.capture(file))
                }
                DispatchQueue.main.async {
                    guard let self else {
                        progress.hide()
                        return
                    }
                    switch result {
                    case .success(let input):
                        self.process(input, id: id, origin: origin, progress: progress)
                    case .failure(let error):
                        self.complete(.failure(error), id: id, progress: progress)
                    }
                }
            }
        }
    }
}
