//
//  BackupControls.swift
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

import Foundation
import UIKit
import UniformTypeIdentifiers

final class BackupControls: NSObject, UIDocumentPickerDelegate {
    private let store: TokenStore
    private let presenter: () -> UIViewController?
    private let didChange: () -> Void
    private let backupType = UTType(exportedAs: "com.yasusora.authenticator.encrypted-backup", conformingTo: .data)
    private var exportDirectory: URL?
    private var working = false

    init(store: TokenStore, presenter: @escaping () -> UIViewController?, didChange: @escaping () -> Void) {
        self.store = store
        self.presenter = presenter
        self.didChange = didChange
    }

    func beginExport() {
        guard !working else {
            return
        }
        promptForPassphrase(exporting: true) { [weak self] passphrase in
            self?.export(passphrase: passphrase)
        }
    }

    func beginRestore() {
        guard !working else {
            return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [backupType], asCopy: false)
        picker.delegate = self
        presenter()?.present(picker, animated: true)
    }

    private func promptForPassphrase(exporting: Bool, submit: @escaping (String) -> Void) {
        let message = exporting ? "You’ll need it to restore. A forgotten passphrase can’t be recovered." : nil
        let alert = UIAlertController(title: exporting ? "Choose a Passphrase" : "Enter Passphrase", message: message, preferredStyle: .alert)
        alert.addTextField { field in self.configurePassword(field, placeholder: "Passphrase") }
        if exporting {
            alert.addTextField { field in self.configurePassword(field, placeholder: "Confirm passphrase") }
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: exporting ? "Continue" : "Unlock", style: .default) { [weak alert] _ in
            guard let fields = alert?.textFields, let passphrase = fields.first?.text, !passphrase.isEmpty else {
                Feedback.showError("Enter a passphrase.")
                return
            }
            guard !exporting || fields.last?.text == passphrase else {
                Feedback.showError("The passphrases do not match.")
                return
            }
            submit(passphrase)
        })
        presenter()?.present(alert, animated: true)
    }

    private func configurePassword(_ field: UITextField, placeholder: String) {
        field.placeholder = placeholder
        field.isSecureTextEntry = true
        field.autocorrectionType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
    }

    private func export(passphrase: String) {
        let library = store.library
        let entries = store.persistentTokens.map {
            TokenBackup.Entry(token: $0.token, tagIDs: library.tagIDs(for: $0.identifier))
        }
        let backup = TokenBackup(tags: library.tags, filters: library.filters, entries: entries)
        working = true
        Feedback.showProgress("Locking backup…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try EncryptedBackup.seal(backup, passphrase: passphrase) }
            DispatchQueue.main.async { self?.finishExport(result) }
        }
    }

    private func finishExport(_ result: Result<Data, Swift.Error>) {
        working = false
        Feedback.hideProgress()
        guard let host = presenter() else {
            return
        }
        do {
            let data = try result.get()
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            exportDirectory = folder
            let date = ISO8601DateFormatter()
            date.formatOptions = [.withFullDate, .withDashSeparatorInDate]
            let file = folder.appendingPathComponent("Authenticator-\(date.string(from: Date())).\(EncryptedBackup.fileExtension)")
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
            picker.delegate = self
            host.present(picker, animated: true)
        } catch {
            cleanUpExport()
            Feedback.showError(error.localizedDescription)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if exportDirectory != nil {
            cleanUpExport()
            Feedback.showSuccess("Backup saved.")
            return
        }
        guard let file = urls.first else {
            return
        }
        DispatchQueue.main.async { [weak self] in
            self?.promptForPassphrase(exporting: false) { [weak self] passphrase in
                self?.openBackup(file, passphrase: passphrase)
            }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        cleanUpExport()
    }

    private func cleanUpExport() {
        if let folder = exportDirectory { try? FileManager.default.removeItem(at: folder) }
        exportDirectory = nil
    }

    private func openBackup(_ file: URL, passphrase: String) {
        let hasAccess = file.startAccessingSecurityScopedResource()
        working = true
        Feedback.showProgress("Unlocking backup…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer { if hasAccess { file.stopAccessingSecurityScopedResource() } }
            let result = Result {
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                let data = try handle.read(upToCount: EncryptedBackup.maximumFileSize + 1) ?? Data()
                let backup = try EncryptedBackup.open(data, passphrase: passphrase)
                _ = try backup.validatedTokens()
                return backup
            }
            DispatchQueue.main.async { self?.confirmRestore(result) }
        }
    }

    private func confirmRestore(_ result: Result<TokenBackup, Swift.Error>) {
        working = false
        Feedback.hideProgress()
        do {
            let backup = try result.get()
            let count = backup.entries.count
            let alert = UIAlertController(title: "Restore Backup?",
                                          message: "This backup has \(count) account\(count == 1 ? "" : "s"), plus tags and filters. Everything already here is kept.",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Restore", style: .default) { [weak self] _ in
                self?.restore(backup)
            })
            presenter()?.present(alert, animated: true)
        } catch {
            Feedback.showError(error.localizedDescription)
        }
    }

    private func restore(_ backup: TokenBackup) {
        defer { didChange() }
        do {
            Feedback.showSuccess(try store.restore(backup).message)
        } catch {
            Feedback.showError(error.localizedDescription)
        }
    }
}
