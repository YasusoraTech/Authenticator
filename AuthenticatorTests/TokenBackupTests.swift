//
//  TokenBackupTests.swift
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
import XCTest
@testable import Authenticator

final class TokenBackupTests: XCTestCase {
    func testEncryptedBackupPreservesTokensTagsAndFilters() throws {
        let fixture = try makeBackup()
        let passphrase = "synthetic example passphrase"
        let data = try EncryptedBackup.seal(fixture.backup, passphrase: passphrase)
        XCTAssertNil(data.range(of: Data(fixture.token.name.utf8)))
        XCTAssertThrowsError(try EncryptedBackup.open(data, passphrase: "incorrect"))
        var modified = data
        modified[modified.count - 1] ^= 1
        XCTAssertThrowsError(try EncryptedBackup.open(modified, passphrase: passphrase))

        let restored = try EncryptedBackup.open(data, passphrase: passphrase)
        XCTAssertEqual(try restored.validatedTokens(), [fixture.token])
        XCTAssertEqual(restored.tags, fixture.backup.tags)
        XCTAssertEqual(restored.filters, fixture.backup.filters)
        XCTAssertEqual(restored.entries[0].tagIDs, fixture.backup.entries[0].tagIDs)
    }

    func testRestoreMergesTagsAndKeepsExistingCounter() throws {
        let fixture = try makeBackup()
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let keychain = Keychain.sharedInstance
        let store = try KeychainTokenStore(keychain: keychain, userDefaults: defaults)
        defer {
            for record in store.persistentTokens where record.token.name == fixture.token.name {
                try? keychain.delete(record)
            }
        }

        XCTAssertEqual(try store.restore(fixture.backup), RestoreSummary(accounts: 1, tags: 2, filters: 1))
        let record = try XCTUnwrap(store.persistentTokens.first { $0.token == fixture.token })
        try store.updatePersistentToken(record)
        XCTAssertEqual(try store.restore(fixture.backup), RestoreSummary())

        // Tags and filters deleted since the backup come back, and the summary says so.
        var cleared = store.library
        for tag in cleared.tags { cleared.removeTag(tag.id) }
        try store.saveLibrary(cleared)
        XCTAssertEqual(try store.restore(fixture.backup), RestoreSummary(tags: 2, filters: 1, retaggedAccounts: true))
        let reopened = try KeychainTokenStore(keychain: keychain, userDefaults: defaults)
        let restored = try XCTUnwrap(reopened.persistentTokens.first { $0.identifier == record.identifier })
        XCTAssertEqual(restored.token.generator.factor, .counter(8))
        XCTAssertEqual(reopened.library.tagIDs(for: restored.identifier), fixture.backup.entries[0].tagIDs)
        XCTAssertEqual(reopened.library.filters, fixture.backup.filters)
    }

    func testRestoreMatchesRenamedAccountsBySecretAndSettings() throws {
        let fixture = try makeBackup()
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let keychain = Keychain.sharedInstance
        let store = try KeychainTokenStore(keychain: keychain, userDefaults: defaults)
        let marker = "Synthetic restore \(UUID())"
        let timer = Token(name: "alice", issuer: "\(marker) Mail",
                          generator: try Generator(factor: .timer(period: 30), secret: Data([5, 4, 3, 2, 1]), algorithm: .sha1, digits: 6))
        let secrets = [timer.generator.secret, fixture.token.generator.secret]
        defer {
            for record in store.persistentTokens where secrets.contains(record.token.generator.secret) {
                try? keychain.delete(record)
            }
        }
        let backup = TokenBackup(tags: fixture.backup.tags, filters: fixture.backup.filters,
                                 entries: fixture.backup.entries + [TokenBackup.Entry(token: timer, tagIDs: [])])
        XCTAssertEqual(try store.restore(backup).accounts, 2)

        // Rename both accounts and advance the counter, as if they were edited after the backup.
        let mail = try XCTUnwrap(store.persistentTokens.first { $0.token == timer })
        try store.saveToken(Token(name: "alice.new", issuer: "\(marker) Webmail", generator: timer.generator),
                            toPersistentToken: mail, tags: nil)
        let counter = try XCTUnwrap(store.persistentTokens.first { $0.token == fixture.token })
        try store.saveToken(Token(name: "Renamed counter", issuer: "Renamed", generator: fixture.token.generator.successor()),
                            toPersistentToken: counter, tags: nil)

        XCTAssertEqual(try store.restore(backup), RestoreSummary())
        let reopened = try KeychainTokenStore(keychain: keychain, userDefaults: defaults)
        let restoredMail = reopened.persistentTokens.filter { $0.token.generator.secret == timer.generator.secret }
        XCTAssertEqual(restoredMail.map(\.token.name), ["alice.new"])
        XCTAssertEqual(restoredMail.map(\.token.issuer), ["\(marker) Webmail"])
        let restoredCounter = reopened.persistentTokens.filter { $0.token.generator.secret == fixture.token.generator.secret }
        XCTAssertEqual(restoredCounter.map(\.token.name), ["Renamed counter"])
        XCTAssertEqual(restoredCounter.first?.token.generator.factor, .counter(8))
        XCTAssertEqual(reopened.library.tagIDs(for: try XCTUnwrap(restoredCounter.first).identifier),
                       fixture.backup.entries[0].tagIDs)

        // The same secret with different code settings is a different account.
        let sixtySeconds = Token(name: "alice", issuer: "\(marker) Mail",
                                 generator: try Generator(factor: .timer(period: 60), secret: timer.generator.secret, algorithm: .sha1, digits: 6))
        let other = TokenBackup(tags: [], filters: [], entries: [TokenBackup.Entry(token: sixtySeconds, tagIDs: [])])
        XCTAssertEqual(try store.restore(other).accounts, 1)
    }

    func testRestoreSummaryMessages() {
        XCTAssertEqual(RestoreSummary().message, "Everything was already here.")
        XCTAssertEqual(RestoreSummary(retaggedAccounts: true).message, "Restored the tags on your accounts.")
        XCTAssertEqual(RestoreSummary(accounts: 1).message, "Restored 1 account.")
        XCTAssertEqual(RestoreSummary(tags: 2, filters: 1).message, "Restored 2 tags and 1 filter.")
        XCTAssertEqual(RestoreSummary(accounts: 3, tags: 1, filters: 2, retaggedAccounts: true).message,
                       "Restored 3 accounts, 1 tag and 2 filters.")
    }
}

extension XCTestCase {
    /// A synthetic backup with two tags, a saved filter and one counter-based account.
    func makeBackup() throws -> (backup: TokenBackup, token: Token) {
        var library = TokenLibrary()
        try library.saveTag(name: "companyA", id: nil, color: nil)
        try library.saveTag(name: "old", id: nil, color: nil)
        try library.saveFilter(name: "Company accounts", expression: "companyA & !old | old", id: nil)
        let generator = try Generator(factor: .counter(7), secret: Data([1, 2, 3, 4]), algorithm: .sha256, digits: 8)
        let token = Token(name: "Synthetic account \(UUID())", issuer: "Company", generator: generator)
        let entry = TokenBackup.Entry(token: token, tagIDs: Set(library.tags.map(\.id)))
        return (TokenBackup(tags: library.tags, filters: library.filters, entries: [entry]), token)
    }
}
