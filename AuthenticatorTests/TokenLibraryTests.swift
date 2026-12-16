//
//  TokenLibraryTests.swift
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
import OneTimePassword
import UIKit
import XCTest
@testable import Authenticator

final class TokenLibraryTests: XCTestCase {
    @MainActor
    func testSettingsShowsCurrentViewAndOffersEncryptedBackups() throws {
        var library = TokenLibrary()
        try library.saveTag(name: "personal", id: nil, color: nil)
        try library.saveFilter(name: "Personal accounts", expression: "personal", id: nil)
        let screen = LibraryViewController(library: library, selection: .tag(library.tags[0].id), digitGroupSize: 2, appLock: nil, onSelect: { _ in })
        screen.loadViewIfNeeded()

        let table: UITableView = screen.tableView
        let all = screen.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0))
        let tag = screen.tableView(table, cellForRowAt: IndexPath(row: 0, section: 1))
        let filter = screen.tableView(table, cellForRowAt: IndexPath(row: 0, section: 2))
        XCTAssertEqual((all.contentConfiguration as? UIListContentConfiguration)?.text, "All Accounts")
        XCTAssertFalse(all.accessibilityTraits.contains(.selected))
        XCTAssertEqual((tag.contentConfiguration as? UIListContentConfiguration)?.text, "personal")
        XCTAssertTrue(tag.accessibilityTraits.contains(.selected))
        XCTAssertEqual((filter.contentConfiguration as? UIListContentConfiguration)?.secondaryText, "Include personal")

        XCTAssertEqual(screen.tableView(table, titleForHeaderInSection: 3), "Import")
        let importCell = screen.tableView(table, cellForRowAt: IndexPath(row: 0, section: 3))
        XCTAssertEqual((importCell.contentConfiguration as? UIListContentConfiguration)?.text, "Import from Another App")
        XCTAssertEqual(screen.tableView(table, titleForHeaderInSection: 4), "Backup")
        let backupActions = (0..<screen.tableView(table, numberOfRowsInSection: 4)).map { row in
            let cell = screen.tableView(table, cellForRowAt: IndexPath(row: row, section: 4))
            return (cell.contentConfiguration as? UIListContentConfiguration)?.text
        }
        XCTAssertEqual(backupActions, ["Save Backup…", "Restore Backup…", "How Backups Work"])

        XCTAssertEqual(screen.title, "Settings")
        XCTAssertEqual(screen.tableView(table, titleForHeaderInSection: 5), "General")
        let settings = (0..<screen.tableView(table, numberOfRowsInSection: 5)).map { row in
            screen.tableView(table, cellForRowAt: IndexPath(row: row, section: 5))
        }
        XCTAssertEqual(settings.map { ($0.contentConfiguration as? UIListContentConfiguration)?.text },
                       ["Default View", "Digit Grouping"])
        XCTAssertEqual(screen.tableView(table, titleForHeaderInSection: 6), "About")
        let about = screen.tableView(table, cellForRowAt: IndexPath(row: 0, section: 6))
        XCTAssertEqual((about.contentConfiguration as? UIListContentConfiguration)?.text, "Acknowledgements")
        let grouping = try XCTUnwrap(settings[1].accessoryView as? UISegmentedControl)
        XCTAssertEqual(grouping.selectedSegmentIndex, 0)
    }

    func testAllAndSavedFiltersAcrossMultipleTags() throws {
        var library = TokenLibrary()
        try library.saveTag(name: "personal", id: nil, color: nil)
        try library.saveTag(name: "companyA", id: nil, color: nil)
        try library.saveTag(name: "old", id: nil, color: nil)
        let personal = library.tags[0].id
        let company = library.tags[1].id
        let old = library.tags[2].id
        let currentToken = Data([1])
        let oldToken = Data([2])
        let untaggedToken = Data([3])
        library.setTags([personal, company], for: currentToken)
        library.setTags([company, old], for: oldToken)
        try library.saveFilter(name: "Current personal work", expression: "personal & companyA & !old", id: nil)
        try library.saveFilter(name: "Current", expression: "!old", id: nil)

        XCTAssertTrue(library.includes(currentToken, in: .all))
        XCTAssertTrue(library.includes(oldToken, in: .all))
        XCTAssertTrue(library.includes(untaggedToken, in: .all))
        XCTAssertTrue(library.includes(currentToken, in: .tag(company)))
        XCTAssertTrue(library.includes(oldToken, in: .tag(company)))
        XCTAssertFalse(library.includes(untaggedToken, in: .tag(company)))
        XCTAssertTrue(library.includes(currentToken, in: .filter(library.filters[0].id)))
        XCTAssertFalse(library.includes(oldToken, in: .filter(library.filters[0].id)))
        XCTAssertTrue(library.includes(untaggedToken, in: .filter(library.filters[1].id)))
        XCTAssertFalse(library.includes(oldToken, in: .filter(library.filters[1].id)))

        try library.saveTag(name: "Company & Co", id: company, color: nil)
        XCTAssertEqual(library.expression(for: library.filters[0]), "personal & \"Company & Co\" & !old")
        try library.saveFilter(name: "Quoted", expression: library.expression(for: library.filters[0]), id: nil)
        XCTAssertEqual(library.filters[2].groups, library.filters[0].groups)
        XCTAssertEqual(try JSONDecoder().decode(TokenLibrary.self, from: JSONEncoder().encode(library)), library)
    }

    func testFilterGroupsMatchAnyGroup() throws {
        var library = TokenLibrary()
        try library.saveTag(name: "work", id: nil, color: nil)
        try library.saveTag(name: "old", id: nil, color: nil)
        try library.saveTag(name: "personal", id: nil, color: nil)
        let work = library.tags[0].id
        let old = library.tags[1].id
        let personal = library.tags[2].id
        let currentWork = Data([1])
        let oldWork = Data([2])
        let home = Data([3])
        let untagged = Data([4])
        library.setTags([work], for: currentWork)
        library.setTags([work, old], for: oldWork)
        library.setTags([personal], for: home)

        try library.saveFilter(name: "Today", groups: [
            [.init(tagID: work, isNegated: false), .init(tagID: old, isNegated: true)],
            [],
            [.init(tagID: personal, isNegated: false)],
        ], id: nil)
        let filter = library.filters[0]
        XCTAssertEqual(filter.groups.count, 2, "Empty groups are dropped")
        XCTAssertTrue(library.includes(currentWork, in: .filter(filter.id)))
        XCTAssertFalse(library.includes(oldWork, in: .filter(filter.id)))
        XCTAssertTrue(library.includes(home, in: .filter(filter.id)))
        XCTAssertFalse(library.includes(untagged, in: .filter(filter.id)))
        XCTAssertEqual(library.ruleDescription(for: filter), "Include work · Exclude old  or  Include personal")

        XCTAssertEqual(library.expression(for: filter), "work & !old | personal")
        try library.saveFilter(name: "Parsed", expression: library.expression(for: filter), id: nil)
        XCTAssertEqual(library.filters[1].groups, filter.groups)
        XCTAssertThrowsError(try library.saveFilter(name: "Empty", groups: [[], []], id: nil))

        try library.saveTag(name: "A | B", id: personal, color: nil)
        XCTAssertEqual(library.expression(for: filter), "work & !old | \"A | B\"")
        try library.saveFilter(name: "Quoted", expression: library.expression(for: filter), id: nil)
        XCTAssertEqual(library.filters[2].groups, filter.groups)
    }

    func testFiltersSavedBeforeGroupsStillLoad() throws {
        let tag = UUID()
        let filter = UUID()
        let legacy = Data("""
        {"tags":[{"id":"\(tag)","name":"work"}],
         "filters":[{"id":"\(filter)","name":"Work","terms":[{"tagID":"\(tag)","isNegated":false}]}],
         "assignments":[]}
        """.utf8)
        let library = try JSONDecoder().decode(TokenLibrary.self, from: legacy)
        XCTAssertEqual(library.filters[0].groups, [[.init(tagID: tag, isNegated: false)]])

        // New data still carries `terms` so an older version of the app can read the first group.
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(library.filters[0])) as? [String: Any]
        XCTAssertEqual((encoded?["terms"] as? [Any])?.count, 1)
        XCTAssertEqual((encoded?["groups"] as? [Any])?.count, 1)

        let backup = Data("""
        {"tags":[{"id":"\(tag)","name":"work"}],
         "filters":[{"id":"\(filter)","name":"Work","terms":[{"tagID":"\(tag)","isNegated":true}]}],
         "entries":[]}
        """.utf8)
        let restored = try JSONDecoder().decode(TokenBackup.self, from: backup)
        XCTAssertEqual(try restored.validatedTokens(), [])
        XCTAssertEqual(restored.filters[0].groups, [[.init(tagID: tag, isNegated: true)]])
    }

    @MainActor
    func testSettingsScreenRefreshesWhenLibraryChanges() throws {
        var library = TokenLibrary()
        let screen = LibraryViewController(library: library, selection: .all, digitGroupSize: 2, appLock: nil, onSelect: { _ in })
        screen.loadViewIfNeeded()
        XCTAssertEqual(screen.tableView(screen.tableView, numberOfRowsInSection: 1), 1)

        try library.saveTag(name: "work", id: nil, color: nil)
        screen.update(library: library, selection: .tag(library.tags[0].id), digitGroupSize: 3, appLock: nil)
        XCTAssertEqual(screen.tableView(screen.tableView, numberOfRowsInSection: 1), 2)
        let tag = screen.tableView(screen.tableView, cellForRowAt: IndexPath(row: 0, section: 1))
        XCTAssertTrue(tag.accessibilityTraits.contains(.selected))
    }

    @MainActor
    func testInfoPagesRenderAsNativeText() {
        let acknowledgements = InfoViewController.render(Info.licenseInfo().viewModel.blocks)
        XCTAssertTrue(acknowledgements.string.hasPrefix("Authenticator\n"))
        XCTAssertTrue(acknowledgements.string.contains("Copyright (c) 2013-2023 Authenticator authors"))
        XCTAssertTrue(acknowledgements.string.contains("The above copyright notice and this permission notice shall be included"))
        XCTAssertFalse(acknowledgements.string.contains("Google"))
        XCTAssertFalse(acknowledgements.string.contains("SVProgressHUD"))
        XCTAssertFalse(acknowledgements.string.contains("**"))
        var links: [URL] = []
        acknowledgements.enumerateAttribute(.link, in: NSRange(location: 0, length: acknowledgements.length)) { value, _, _ in
            if let url = value as? URL, links.last != url { links.append(url) }
        }
        XCTAssertEqual(links.first, URL(string: "https://github.com/mattrubin/Authenticator"))
        XCTAssertTrue(links.contains(URL(string: "https://unlicense.org")!))

        let backups = InfoViewController.render(Info.backupInfo().viewModel.blocks)
        XCTAssertTrue(backups.string.contains("Open Settings, tap Save Backup"))
        XCTAssertTrue(backups.string.contains("•\tA forgotten passphrase can’t be recovered"))

        let screen = InfoViewController(viewModel: Info.backupInfo().viewModel, dispatchAction: { _ in })
        screen.loadViewIfNeeded()
        XCTAssertEqual(screen.title, "Backups")
    }

    @MainActor
    func testFeedbackShowsToastSpinnerAndErrorAlert() throws {
        // Feedback goes in the app's main window, under the lock screen if the simulator has the app lock on.
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter { !($0.rootViewController is LockViewController) }
        let window = try XCTUnwrap(windows.first(where: \.isKeyWindow) ?? windows.first { $0.windowLevel == .normal })
        func findView(labelled label: String) -> UIView? {
            var queue: [UIView] = [window]
            while !queue.isEmpty {
                let view = queue.removeFirst()
                if view.accessibilityLabel == label {
                    return view
                }
                if (view as? UILabel)?.text == label {
                    return view
                }
                queue += view.subviews
            }
            return nil
        }

        Feedback.showSuccess("Backup saved.")
        XCTAssertNotNil(findView(labelled: "Backup saved."))

        Feedback.showProgress("Locking backup…")
        XCTAssertNotNil(findView(labelled: "Locking backup…"))
        Feedback.hideProgress()
        XCTAssertNil(findView(labelled: "Locking backup…"))

        Feedback.showError("The passphrases do not match.")
        let root = try XCTUnwrap(window.rootViewController)
        let alert = try XCTUnwrap(root.presentedViewController as? UIAlertController)
        XCTAssertEqual(alert.title, "The passphrases do not match.")
        XCTAssertEqual(alert.actions.map(\.title), ["OK"])
        // The alert is presented with animation. iOS 16 drops a dismissal requested before that
        // presentation ends, without calling its completion, so wait for the presentation first.
        let presented = expectation(description: "alert presented")
        if let coordinator = alert.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { _ in presented.fulfill() }
        } else {
            presented.fulfill()
        }
        wait(for: [presented], timeout: 2)
        let dismissed = expectation(description: "alert dismissed")
        root.dismiss(animated: false) { dismissed.fulfill() }
        wait(for: [dismissed], timeout: 2)
    }

    func testTokenFormTagsAndDefaultViewPersist() throws {
        let fixture = try makeBackup()
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let keychain = Keychain.sharedInstance
        let store = try KeychainTokenStore(keychain: keychain, userDefaults: defaults)

        try store.addToken(fixture.token, tags: TokenTagDraft(newNames: ["Work", "Old"]))
        let token = try XCTUnwrap(store.persistentTokens.first { $0.token == fixture.token })
        defer { try? keychain.delete(token) }
        var library = store.library
        let work = try XCTUnwrap(library.tags.first { $0.name == "Work" })
        let old = try XCTUnwrap(library.tags.first { $0.name == "Old" })
        try library.saveFilter(name: "Current work", terms: [
            .init(tagID: work.id, isNegated: false),
            .init(tagID: old.id, isNegated: true),
        ], id: nil)
        XCTAssertThrowsError(try library.saveFilter(name: "All", groups: library.filters[0].groups, id: nil))
        let filter = TokenSelection.filter(library.filters[0].id)
        library.defaultSelection = filter
        library.showsTags = true
        try store.saveLibrary(library)
        XCTAssertFalse(store.library.includes(token.identifier, in: filter))

        try store.saveToken(fixture.token, toPersistentToken: token, tags: TokenTagDraft(selected: [work.id]))
        let reopened = try KeychainTokenStore(keychain: keychain, userDefaults: defaults)
        XCTAssertEqual(reopened.library.startingView, filter)
        XCTAssertTrue(reopened.library.showsTags ?? false)
        XCTAssertTrue(reopened.library.includes(token.identifier, in: filter))

        var removed = reopened.library
        removed.removeTag(old.id)
        XCTAssertEqual(removed.startingView, .all)
        let legacy = Data(#"{"tags":[],"filters":[],"assignments":[]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(TokenLibrary.self, from: legacy).startingView, .all)
    }

    func testStoreKeepsSavedOrderAndAppendsUnknownTokens() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let keychain = Keychain.sharedInstance
        let marker = "Synthetic order \(UUID())"
        let records = try (0..<4).map { index in
            try keychain.add(Token(name: "\(marker) \(index)", issuer: "Order",
                                   generator: try Generator(factor: .timer(period: 30), secret: Data([UInt8(index), 9, 9]),
                                                            algorithm: .sha1, digits: 6)))
        }
        defer { records.forEach { try? keychain.delete($0) } }

        // Only some of the tokens have a saved position; the others must follow them, whatever the keychain order.
        defaults.set([records[3].identifier, records[1].identifier], forKey: "OTPKeychainEntries")
        let store = try KeychainTokenStore(keychain: keychain, userDefaults: defaults)
        let names = store.persistentTokens.map(\.token.name).filter { $0.hasPrefix(marker) }
        XCTAssertEqual(Array(names.prefix(2)), ["\(marker) 3", "\(marker) 1"])
        XCTAssertEqual(Set(names.dropFirst(2)), ["\(marker) 0", "\(marker) 2"])

        // The recovered tokens are saved in the order, so the order is stable from then on.
        let reopened = try KeychainTokenStore(keychain: keychain, userDefaults: defaults)
        XCTAssertEqual(reopened.persistentTokens.map(\.identifier), store.persistentTokens.map(\.identifier))
    }
}
