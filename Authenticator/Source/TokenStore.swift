//
//  TokenStore.swift
//  Authenticator
//
//  Copyright (c) 2015-2023 Authenticator authors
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

protocol TokenStore {
    var persistentTokens: [PersistentToken] { get }
    var library: TokenLibrary { get }

    func addToken(_ token: Token, tags: TokenTagDraft) throws
    func saveToken(_ token: Token, toPersistentToken persistentToken: PersistentToken, tags: TokenTagDraft?) throws
    func updatePersistentToken(_ persistentToken: PersistentToken) throws
    func moveTokenFromIndex(_ origin: Int, toIndex destination: Int) throws
    func deletePersistentToken(_ persistentToken: PersistentToken) throws
    func saveLibrary(_ library: TokenLibrary) throws
    func restore(_ backup: TokenBackup) throws -> RestoreSummary
}

/// What a restore added. Anything that was already here is kept and not counted.
struct RestoreSummary: Equatable {
    var accounts = 0
    var tags = 0
    var filters = 0
    /// True when tags were put back on accounts that were already here.
    var retaggedAccounts = false

    var message: String {
        func count(_ number: Int, _ noun: String) -> String? {
            number == 0 ? nil : "\(number) \(noun)\(number == 1 ? "" : "s")"
        }
        let parts = [count(accounts, "account"), count(tags, "tag"), count(filters, "filter")].compactMap { $0 }
        guard let last = parts.last else {
            return retaggedAccounts ? "Restored the tags on your accounts." : "Everything was already here."
        }
        let list = parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last
        return "Restored \(list)."
    }
}

class KeychainTokenStore: TokenStore {
    private let keychain: Keychain
    private let userDefaults: UserDefaults
    private(set) var persistentTokens: [PersistentToken]
    private(set) var library: TokenLibrary

    // Throws an error if the initial state could not be loaded from the keychain.
    init(keychain: Keychain, userDefaults: UserDefaults) throws {
        self.keychain = keychain
        self.userDefaults = userDefaults
        if let libraryData = userDefaults.data(forKey: "TokenLibrary") {
            library = (try? JSONDecoder().decode(TokenLibrary.self, from: libraryData)) ?? TokenLibrary()
        } else {
            library = TokenLibrary()
        }

        // Try to load persistent tokens.
        let persistentTokenSet = try keychain.allPersistentTokens()
        let sortedIdentifiers = userDefaults.persistentIdentifiers()

        // Tokens keep their saved order. Tokens missing from the saved order (e.g. "lost" tokens recovered from the
        // keychain) go at the end. Sorting by a single key keeps the comparator a strict weak ordering, which the
        // previous pairwise comparison was not when unknown tokens were mixed with known ones.
        var savedPositions: [Data: Int] = [:]
        for (position, identifier) in sortedIdentifiers.enumerated() where savedPositions[identifier] == nil {
            savedPositions[identifier] = position
        }
        persistentTokens = persistentTokenSet.sorted {
            (savedPositions[$0.identifier] ?? Int.max) < (savedPositions[$1.identifier] ?? Int.max)
        }

        if persistentTokens.count > sortedIdentifiers.count {
            // If lost tokens were found and appended, save the full list of tokens
            saveTokenOrder()
        }
    }

    private func saveTokenOrder() {
        let persistentIdentifiers = persistentTokens.map { $0.identifier }
        userDefaults.savePersistentIdentifiers(persistentIdentifiers)
    }
}

extension KeychainTokenStore {
    // MARK: Actions

    func addToken(_ token: Token, tags: TokenTagDraft) throws {
        var updated = library
        let tagIDs = try updated.resolveTags(tags)
        let persistentToken = try keychain.add(token)
        updated.setTags(tagIDs, for: persistentToken.identifier)
        if updated != library {
            do {
                try saveLibrary(updated)
            } catch {
                // Remove the token if its tag changes could not be saved.
                try keychain.delete(persistentToken)
                throw error
            }
        }
        persistentTokens.append(persistentToken)
        saveTokenOrder()
    }

    func saveToken(_ token: Token, toPersistentToken persistentToken: PersistentToken, tags: TokenTagDraft?) throws {
        var updated = library
        if let tags {
            let tagIDs = try updated.resolveTags(tags)
            updated.setTags(tagIDs, for: persistentToken.identifier)
        }
        let libraryData = updated == library ? nil : try JSONEncoder().encode(updated)
        let updatedPersistentToken = try keychain.update(persistentToken, with: token)
        if let libraryData {
            userDefaults.set(libraryData, forKey: "TokenLibrary")
            library = updated
        }
        // Keep the Keychain identifier and order when editing the token.
        if let index = persistentTokens.firstIndex(where: { $0.identifier == updatedPersistentToken.identifier }) {
            persistentTokens[index] = updatedPersistentToken
        }
    }

    func updatePersistentToken(_ persistentToken: PersistentToken) throws {
        let newToken = persistentToken.token.updatedToken()
        try saveToken(newToken, toPersistentToken: persistentToken, tags: nil)
    }

    func moveTokenFromIndex(_ origin: Int, toIndex destination: Int) {
        let persistentToken = persistentTokens[origin]
        persistentTokens.remove(at: origin)
        persistentTokens.insert(persistentToken, at: destination)
        saveTokenOrder()
    }

    func deletePersistentToken(_ persistentToken: PersistentToken) throws {
        try keychain.delete(persistentToken)
        // Match by identifier: the caller's copy may be older than the stored token (e.g. a counter that has
        // advanced since), and a full equality check would then leave a row for an account that no longer exists.
        persistentTokens.removeAll { $0.identifier == persistentToken.identifier }
        if library.assignments[persistentToken.identifier] != nil {
            var updated = library
            updated.setTags([], for: persistentToken.identifier)
            try? saveLibrary(updated)
        }
        saveTokenOrder()
    }

    func saveLibrary(_ library: TokenLibrary) throws {
        let data = try JSONEncoder().encode(library)
        userDefaults.set(data, forKey: "TokenLibrary")
        self.library = library
    }

    func restore(_ backup: TokenBackup) throws -> RestoreSummary {
        let tokens = try backup.validatedTokens()
        var merged = library
        var summary = RestoreSummary()
        let tagMapping = Self.merge(backup, into: &merged, summary: &summary)

        var added: [PersistentToken] = []
        do {
            for (token, entry) in zip(tokens, backup.entries) {
                let target: PersistentToken
                var isNew = false
                if let existing = persistentTokens.first(where: { $0.token.matchesBackupToken(token) }) {
                    target = existing
                } else {
                    isNew = true
                    target = try keychain.add(token)
                    added.append(target)
                    persistentTokens.append(target)
                }
                let current = merged.tagIDs(for: target.identifier)
                let tagIDs = current.union(entry.tagIDs.compactMap { tagMapping[$0] })
                if !isNew && tagIDs != current { summary.retaggedAccounts = true }
                merged.setTags(tagIDs, for: target.identifier)
            }
            try saveLibrary(merged)
        } catch {
            var rollbackFailed = false
            for token in added.reversed() {
                do {
                    try keychain.delete(token)
                    persistentTokens.removeAll { $0.identifier == token.identifier }
                } catch {
                    rollbackFailed = true
                }
            }
            saveTokenOrder()
            throw RestoreError.failed(partial: rollbackFailed)
        }
        saveTokenOrder()
        summary.accounts = added.count
        return summary
    }

    /// Adds the backup's tags and saved filters to `merged`, matching tags by ID or name, and returns
    /// how each backup tag ID maps to a tag in `merged`.
    private static func merge(_ backup: TokenBackup, into merged: inout TokenLibrary,
                              summary: inout RestoreSummary) -> [UUID: UUID] {
        var tagMapping: [UUID: UUID] = [:]
        for tag in backup.tags {
            let existing = merged.tags.first { $0.id == tag.id }
                ?? merged.tags.first { TokenLibrary.sameName($0.name, tag.name) }
            if let existing {
                tagMapping[tag.id] = existing.id
            } else {
                merged.tags.append(tag)
                tagMapping[tag.id] = tag.id
                summary.tags += 1
            }
        }
        for filter in backup.filters where !merged.filters.contains(where: { $0.id == filter.id }) {
            var imported = filter
            imported.groups = filter.groups.map { group in
                group.compactMap { term in
                    tagMapping[term.tagID].map { SavedTokenFilter.Term(tagID: $0, isNegated: term.isNegated) }
                }
            }
            .filter { !$0.isEmpty }
            guard !imported.groups.isEmpty else { continue }
            if merged.filters.contains(where: { TokenLibrary.sameName($0.name, imported.name) && $0.groups == imported.groups }) {
                continue
            }
            var suffix = 2
            while merged.filters.contains(where: { TokenLibrary.sameName($0.name, imported.name) }) {
                imported.name = "\(filter.name) (\(suffix))"
                suffix += 1
            }
            merged.filters.append(imported)
            summary.filters += 1
        }
        return tagMapping
    }

    private enum RestoreError: LocalizedError {
        case failed(partial: Bool)

        var errorDescription: String? {
            switch self {
            case .failed(partial: true):
                return "The restore stopped partway. Restore the same backup again to finish."
            case .failed(partial: false):
                return "The accounts couldn’t be saved on this device."
            }
        }
    }
}

private extension Token {
    /// A backup account is already here when its secret and code settings match, whatever its
    /// name and issuer, so an account renamed since the backup keeps its new name.
    func matchesBackupToken(_ other: Token) -> Bool {
        guard generator.secret == other.generator.secret,
              generator.algorithm == other.generator.algorithm,
              generator.digits == other.generator.digits else { return false }
        switch (generator.factor, other.generator.factor) {
        case let (.timer(period), .timer(otherPeriod)):
            return period == otherPeriod
        case (.counter, .counter):
            // A restore must not replace the live counter with an older one.
            return true
        default:
            return false
        }
    }
}

// MARK: - Token Order Persistence

private let kOTPKeychainEntriesArray = "OTPKeychainEntries"

private extension UserDefaults {
    func persistentIdentifiers() -> [Data] {
        return array(forKey: kOTPKeychainEntriesArray) as? [Data] ?? []
    }

    func savePersistentIdentifiers(_ identifiers: [Data]) {
        set(identifiers, forKey: kOTPKeychainEntriesArray)
    }
}
