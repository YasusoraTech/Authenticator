//
//  ImportViewControllerTests.swift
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

import CoreImage
import OneTimePassword
import XCTest
@testable import Authenticator

final class ImportViewControllerTests: XCTestCase {
    private let secret = "JBSWY3DPEHPK3PXP"
    private let uri = "otpauth://totp/Example:alex%40example.test?secret=JBSWY3DPEHPK3PXP&issuer=Example"

    private func parse(_ text: String) throws -> TokenImport.Parsed {
        try TokenImport.parse(Data(text.utf8))
    }

    @MainActor
    func testUnreadableEntriesStayVisibleBeforeAccountsAndCannotBeSelected() throws {
        let tokens = try (0..<50).map { try TokenImport.token(uri: uri + "&period=\($0 + 30)") }
        let issue = TokenImport.Issue(row: 51, reason: "Unsupported account")
        var saved: [Token] = []
        let screen = ImportPreviewViewController(parsed: .init(tokens: tokens, issues: [issue]), existing: []) { saved = $0 }
        screen.loadViewIfNeeded()
        let table = try XCTUnwrap(screen.tableView)
        XCTAssertEqual(screen.tableView(table, numberOfRowsInSection: 0), 1)
        XCTAssertEqual(screen.tableView(table, numberOfRowsInSection: 1), 50)
        XCTAssertEqual(screen.tableView(table, titleForHeaderInSection: 0), "1 Entry Needs Attention")
        let warning = screen.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual((warning.contentConfiguration as? UIListContentConfiguration)?.secondaryText, issue.reason)
        screen.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(screen.navigationItem.rightBarButtonItem?.title, "Import (50)")
        screen.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 1))
        let button = try XCTUnwrap(screen.navigationItem.rightBarButtonItem)
        _ = button.target?.perform(try XCTUnwrap(button.action), with: button)
        XCTAssertEqual(saved, Array(tokens.dropFirst()))
    }

    func testPartialImportSummaryKeepsOriginalAccountsAndExport() {
        for added in [0, 50] {
            let message = ImportSummary(added: added, unreadable: 1).message
            XCTAssertTrue(message.contains("1 account couldn’t be imported"))
            XCTAssertTrue(message.contains("Keep your old app"))
            XCTAssertFalse(message.contains("delet"))
        }
    }

    @MainActor
    func testAppPickerOpensGoogleGuideAndPhotoFallbackScanner() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try KeychainTokenStore(keychain: .sharedInstance, userDefaults: defaults)
        let picker = ImportViewController(store: store, didChange: {})
        let navigation = UnanimatedNavigationController(rootViewController: picker)
        picker.loadViewIfNeeded()
        let index = try XCTUnwrap(TokenImport.Source.allCases.firstIndex(of: .google))
        picker.tableView(picker.tableView, didSelectRowAt: IndexPath(row: index, section: 0))
        let guide = try XCTUnwrap(navigation.topViewController as? ImportViewController)
        guide.loadViewIfNeeded()
        XCTAssertFalse(guide.tableView(guide.tableView, shouldHighlightRowAt: IndexPath(row: 0, section: 0)))
        guide.tableView(guide.tableView, didSelectRowAt: IndexPath(row: 0, section: 1))
        let scanner = try XCTUnwrap(navigation.topViewController as? TokenScannerViewController)
        XCTAssertEqual(scanner.entryMode, .qrPhoto)
    }

    @MainActor
    func testLateCameraResultsCannotReopenCancelledOrManualImport() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try KeychainTokenStore(keychain: .sharedInstance, userDefaults: defaults)
        let initialCount = store.persistentTokens.count
        for exit in 0..<3 {
            let controller = ImportViewController(store: store, source: .other, didChange: {})
            let navigation = UnanimatedNavigationController(rootViewController: controller)
            controller.loadViewIfNeeded()
            controller.tableView(controller.tableView, didSelectRowAt: IndexPath(row: 1, section: 1))
            let camera = try XCTUnwrap(navigation.topViewController as? TokenScannerViewController)
            XCTAssertEqual(camera.entryMode, .setupLinks)
            switch exit {
            case 0:
                camera.cancel()
            case 1:
                camera.addTokenManually()
            default:
                navigation.popViewController(animated: false)
                controller.tableView(controller.tableView, didSelectRowAt: IndexPath(row: 1, section: 1))
                XCTAssertNotIdentical(navigation.topViewController, camera)
            }
            let destination = navigation.topViewController
            camera.handleDecodedText(uri)
            XCTAssertIdentical(navigation.topViewController, destination)
        }
        XCTAssertEqual(store.persistentTokens.count, initialCount)
    }

    func testPreviewCombinesDuplicatesAndRecognizesRenamedAccounts() throws {
        let original = try TokenImport.token(uri: uri)
        let renamed = Token(name: "Renamed", issuer: "Renamed", generator: original.generator)
        let differentPeriod = try TokenImport.token(uri: uri + "&period=60")
        let preview = ImportPreview(tokens: [original, original, differentPeriod], existing: [renamed])
        XCTAssertEqual(preview.tokens, [original, differentPeriod])
        XCTAssertEqual(preview.existing, [0])
        XCTAssertEqual(preview.duplicateCount, 1)
    }

    func testMissingHOTPCountersAreReportedAndRepeatedCountersKeepLatest() throws {
        let invalid = try parse("""
        {"db":{"entries":[{"type":"hotp","info":{"secret":"\(secret)"}}]}}
        """)
        XCTAssertTrue(invalid.tokens.isEmpty)
        XCTAssertEqual(invalid.issues.count, 1)
        let first = try TokenImport.token(uri: "otpauth://hotp/Example?secret=\(secret)&counter=7")
        let latest = try TokenImport.token(uri: "otpauth://hotp/Renamed?secret=\(secret)&counter=10")
        let preview = ImportPreview(tokens: [first, latest], existing: [])
        XCTAssertEqual(preview.tokens.count, 1)
        XCTAssertEqual(preview.tokens[0].name, "Example")
        XCTAssertEqual(preview.tokens[0].generator.factor, .counter(10))
    }

    @MainActor
    func testFileImportWaitsForReviewAndOnlySavesSelectedAccounts() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let keychain = Keychain.sharedInstance
        let store = try KeychainTokenStore(keychain: keychain, userDefaults: defaults)
        let marker = "Import \(UUID())"
        // A unique secret ensures this fixture never matches an account from another test.
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        let uniqueSecret = UUID().uuidString.utf8.filter { $0 != 45 }.map { String(alphabet[Int($0 % 32)]) }.joined()
        let first = "otpauth://totp/\(marker)?secret=\(uniqueSecret)"
        let second = first + "&period=60"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        try Data("\(first)\n\(second)".utf8).write(to: file)
        XCTAssertEqual(try TokenImport.parse(Data(contentsOf: file)).tokens.count, 2)
        XCTAssertEqual(try ImportInputReader.read(.file(file), registry: .all).first?.tokens.count, 2)
        defer {
            try? FileManager.default.removeItem(at: file)
            for record in store.persistentTokens where record.token.name == marker { try? keychain.delete(record) }
        }
        var changes = 0
        let controller = ImportViewController(store: store) { changes += 1 }
        let navigation = AuthenticatorNavigationController(rootViewController: controller)
        let window = try show(controller, in: navigation)
        defer { window.isHidden = true }
        let initialCount = store.persistentTokens.count
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.plainText])
        controller.documentPicker(picker, didPickDocumentsAt: [file])
        let preview = try reviewedScreen(in: navigation)
        XCTAssertEqual(store.persistentTokens.count, initialCount)
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(preview.navigationItem.rightBarButtonItem?.title, "Import (2)")
        preview.tableView(preview.tableView, didSelectRowAt: IndexPath(row: 1, section: 0))
        XCTAssertEqual(preview.navigationItem.rightBarButtonItem?.title, "Import (1)")
        let button = try XCTUnwrap(preview.navigationItem.rightBarButtonItem)
        _ = button.target?.perform(try XCTUnwrap(button.action), with: button)
        XCTAssertEqual(changes, 1)
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            navigation.topViewController === controller && navigation.transitionCoordinator == nil
        }, object: nil)
        wait(for: [closed], timeout: 5)
        XCTAssertIdentical(controller.navigationController, navigation,
                           "Import root left its navigation stack: \(navigation.viewControllers.map { String(describing: type(of: $0)) })")
        XCTAssertEqual(store.persistentTokens.count, initialCount + 1)
        let reopened = try KeychainTokenStore(keychain: keychain, userDefaults: defaults)
        XCTAssertEqual(reopened.persistentTokens.filter { $0.token.name == marker }.map(\.token.generator.factor), [.timer(period: 30)])
        // Importing the same account again presents it as already here.
        try Data(first.utf8).write(to: file)
        controller.documentPicker(picker, didPickDocumentsAt: [file])
        let repeated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            navigation.topViewController?.loadViewIfNeeded()
            return navigation.topViewController !== preview && navigation.topViewController?.title == "Review Accounts"
        }, object: nil)
        wait(for: [repeated], timeout: 10)
        navigation.topViewController?.loadViewIfNeeded()
        XCTAssertEqual(navigation.topViewController?.navigationItem.rightBarButtonItem?.isEnabled, false)
        XCTAssertEqual(store.persistentTokens.count, initialCount + 1)
    }

    @MainActor
    func testQRImageIsDecodedLocallyAndPresentedForReview() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try KeychainTokenStore(keychain: .sharedInstance, userDefaults: defaults)
        let controller = ImportViewController(store: store, didChange: {})
        let navigation = AuthenticatorNavigationController(rootViewController: controller)
        let window = try show(controller, in: navigation)
        defer { window.isHidden = true }
        let generator = try XCTUnwrap(CIFilter(name: "CIQRCodeGenerator"))
        generator.setValue(Data(uri.replacingOccurrences(of: "otpauth:", with: "OTPAUTH:").utf8), forKey: "inputMessage")
        let output = try XCTUnwrap(generator.outputImage).transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let cgImage = try XCTUnwrap(CIContext().createCGImage(output, from: output.extent))
        let size = CGSize(width: cgImage.width + 64, height: cgImage.height + 64)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIImage(cgImage: cgImage).draw(at: CGPoint(x: 32, y: 32))
        }
        let png = try XCTUnwrap(image.pngData())
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try png.write(to: file)
        XCTAssertEqual(try ImportInputReader.read(.file(file), registry: .all).first?.tokens.count, 1)
        defer { try? FileManager.default.removeItem(at: file) }
        let initialCount = store.persistentTokens.count
        controller.documentPicker(UIDocumentPickerViewController(forOpeningContentTypes: [.image]), didPickDocumentsAt: [file])
        let preview = try reviewedScreen(in: navigation)
        XCTAssertEqual(preview.tableView(preview.tableView, numberOfRowsInSection: 0), 1)
        XCTAssertEqual(store.persistentTokens.count, initialCount)
    }

    @MainActor
    func testEncryptedExportAsksForPasswordAgainAfterAWrongOneThenOpensReview() throws {
        // Synthetic 2FAS export (see ImportDecryptionTests). Password: "correct horse ✓".
        let export = #"{"services":[],"schemaVersion":4,"servicesEncrypted":"ylHRzo0pcu29dgMM/DdK+GXdI8s8uo/jOSti752G/6LX4upwV8neWY8eU+H3I3uBU49cuKUX3FiNCh8VWfEKydIzTU6K3xWAGQAkLzLiwUQJwgGCRVHzLyg1EZXXBgfR8+Wy1UpA61Uu+5YnuvCli3TumUQoMZvcVD/0xjSLOEngmBQRvvQ0E1DGIVgfz+KX0p1t0NYBLD7M8H2bSQZjmogDKa6AisLHYOuLAVFZgnSp1yT8NvgYwPM=:5m2jtljmYO4il0a9moHmZosV5CRSh2oiNdmLw+nHGnU=:2vjY61QjBLCxsdG2"}"#
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try KeychainTokenStore(keychain: .sharedInstance, userDefaults: defaults)
        let controller = ImportViewController(store: store, didChange: {})
        let navigation = AuthenticatorNavigationController(rootViewController: controller)
        let window = try show(controller, in: navigation)
        defer { window.isHidden = true }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".2fas")
        try Data(export.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let initialCount = store.persistentTokens.count
        controller.documentPicker(UIDocumentPickerViewController(forOpeningContentTypes: [.item]), didPickDocumentsAt: [file])

        let first = try passwordAlert(in: navigation)
        XCTAssertEqual(first.message, TokenImport.Failure.passwordRequired.localizedDescription)
        XCTAssertEqual(first.textFields?.first?.isSecureTextEntry, true)
        try submit("wrongpass", to: first)

        let second = try passwordAlert(in: navigation)
        XCTAssertEqual(second.message, TokenImport.Failure.wrongPassword.localizedDescription)
        try submit("correct horse ✓", to: second)

        let preview = try reviewedScreen(in: navigation)
        XCTAssertEqual(preview.tableView(preview.tableView, numberOfRowsInSection: 0), 1)
        XCTAssertEqual(store.persistentTokens.count, initialCount)
    }

    @MainActor
    private func passwordAlert(in navigation: UINavigationController) throws -> UIAlertController {
        var found: UIAlertController?
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let alert = navigation.topViewController?.presentedViewController as? UIAlertController
            guard alert?.title == "Enter Export Password", alert !== found, alert?.isBeingPresented == false else { return false }
            found = alert
            return true
        }, object: nil)
        wait(for: [shown], timeout: 10)
        return try XCTUnwrap(found)
    }

    /// Types into the alert's field and runs its Import action, as a tap would.
    @MainActor
    private func submit(_ password: String, to alert: UIAlertController) throws {
        alert.textFields?.first?.text = password
        let action = try XCTUnwrap(alert.actions.first { $0.title == "Import" })
        typealias Handler = @convention(block) (UIAlertAction) -> Void
        let handler = unsafeBitCast(try XCTUnwrap(action.value(forKey: "handler") as AnyObject?), to: Handler.self)
        let dismissed = expectation(description: "alert dismissed")
        alert.dismiss(animated: false) { dismissed.fulfill() }
        wait(for: [dismissed], timeout: 5)
        handler(action)
    }

    @MainActor
    private func show(_ controller: ImportViewController, in navigation: UINavigationController) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = UIScreen.main.bounds
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        navigation.loadViewIfNeeded()
        controller.loadViewIfNeeded()
        navigation.view.layoutIfNeeded()
        XCTAssertIdentical(controller.navigationController, navigation)
        return window
    }

    @MainActor
    private func reviewedScreen(in navigation: UINavigationController) throws -> UITableViewController {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            navigation.topViewController?.loadViewIfNeeded()
            return navigation.topViewController?.title == "Review Accounts" && navigation.transitionCoordinator == nil
        }, object: nil)
        wait(for: [ready], timeout: 10)
        XCTAssertNil(navigation.topViewController?.presentedViewController as? UIAlertController,
                     (navigation.topViewController?.presentedViewController as? UIAlertController)?.message ?? "No import alert")
        let preview = try XCTUnwrap(navigation.topViewController as? UITableViewController)
        preview.loadViewIfNeeded()
        return preview
    }
}

/// Changes its stack without animation. UIKit can defer an animated change while the navigation controller is outside
/// a window, leaving `topViewController` out of date. Routing tests stay outside a window because showing the scanner
/// would ask for camera access.
private final class UnanimatedNavigationController: AuthenticatorNavigationController {
    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        super.pushViewController(viewController, animated: false)
    }

    @discardableResult
    override func popViewController(animated: Bool) -> UIViewController? {
        super.popViewController(animated: false)
    }
}
