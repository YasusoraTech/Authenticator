//
//  EncryptedBackup.swift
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

import CommonCrypto
import CryptoKit
import Foundation
import OneTimePassword
import Security

struct TokenBackup: Codable {
    struct Entry: Codable {
        enum Factor: Codable {
            case counter(UInt64)
            case timer(period: TimeInterval)
        }

        enum Algorithm: String, Codable {
            case sha1, sha256, sha512
        }

        let name: String
        let issuer: String
        let secret: Data
        let factor: Factor
        let algorithm: Algorithm
        let digits: Int
        let tagIDs: Set<UUID>

        init(token: Token, tagIDs: Set<UUID>) {
            name = token.name
            issuer = token.issuer
            secret = token.generator.secret
            digits = token.generator.digits
            self.tagIDs = tagIDs
            switch token.generator.factor {
            case .counter(let count):
                factor = .counter(count)
            case .timer(let period):
                factor = .timer(period: period)
            }
            switch token.generator.algorithm {
            case .sha1:
                algorithm = .sha1
            case .sha256:
                algorithm = .sha256
            case .sha512:
                algorithm = .sha512
            }
        }

        func token() throws -> Token {
            let tokenFactor: Generator.Factor
            let tokenAlgorithm: Generator.Algorithm
            switch factor {
            case .counter(let count):
                tokenFactor = .counter(count)
            case .timer(let period):
                tokenFactor = .timer(period: period)
            }
            switch algorithm {
            case .sha1:
                tokenAlgorithm = .sha1
            case .sha256:
                tokenAlgorithm = .sha256
            case .sha512:
                tokenAlgorithm = .sha512
            }
            let generator = try Generator(factor: tokenFactor, secret: secret, algorithm: tokenAlgorithm, digits: digits)
            return Token(name: name, issuer: issuer, generator: generator)
        }
    }

    let tags: [TokenTag]
    let filters: [SavedTokenFilter]
    let entries: [Entry]

    func validatedTokens() throws -> [Token] {
        let tagIDs = Set(tags.map(\.id))
        guard tagIDs.count == tags.count,
              Set(filters.map(\.id)).count == filters.count,
              tags.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              filters.allSatisfy({ filter in
                  !filter.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      !filter.groups.isEmpty && filter.groups.allSatisfy { !$0.isEmpty } &&
                      filter.allTerms.allSatisfy { tagIDs.contains($0.tagID) }
              }),
              entries.allSatisfy({ $0.tagIDs.isSubset(of: tagIDs) }) else {
            throw EncryptedBackup.Error.invalidContents
        }
        do {
            return try entries.map { try $0.token() }
        } catch {
            throw EncryptedBackup.Error.invalidContents
        }
    }
}

enum EncryptedBackup {
    static let fileExtension = "authbackup"
    static let maximumFileSize = 10 * 1_024 * 1_024
    private static let header = Data("AuthenticatorBackup1\n".utf8)
    private static let saltSize = 16
    private static let rounds: UInt32 = 600_000

    enum Error: LocalizedError {
        case invalidContents, invalidFile, wrongPassphrase, encryptionFailed, fileTooLarge

        var errorDescription: String? {
            switch self {
            case .invalidContents:
                return "This backup is damaged and can’t be restored."
            case .invalidFile:
                return "This file isn’t an Authenticator backup."
            case .wrongPassphrase:
                return "Wrong passphrase, or the file was changed."
            case .encryptionFailed:
                return "The backup couldn’t be saved."
            case .fileTooLarge:
                return "This file is too large to be a backup."
            }
        }
    }

    static func seal(_ backup: TokenBackup, passphrase: String) throws -> Data {
        var salt = [UInt8](repeating: 0, count: saltSize)
        guard SecRandomCopyBytes(kSecRandomDefault, saltSize, &salt) == errSecSuccess else {
            throw Error.encryptionFailed
        }
        let prefix = header + Data(salt)
        let key = try deriveKey(passphrase: passphrase, salt: salt)
        let plaintext = try JSONEncoder().encode(backup)
        let box = try AES.GCM.seal(plaintext, using: key, authenticating: prefix)
        guard let combined = box.combined else { throw Error.encryptionFailed }
        guard prefix.count + combined.count <= maximumFileSize else { throw Error.fileTooLarge }
        return prefix + combined
    }

    static func open(_ file: Data, passphrase: String) throws -> TokenBackup {
        let prefixSize = header.count + saltSize
        guard file.count <= maximumFileSize else { throw Error.fileTooLarge }
        guard file.starts(with: header), file.count > prefixSize + 28 else { throw Error.invalidFile }
        let prefix = file.prefix(prefixSize)
        let key = try deriveKey(passphrase: passphrase, salt: Array(prefix.suffix(saltSize)))
        let plaintext: Data
        do {
            let box = try AES.GCM.SealedBox(combined: file.dropFirst(prefixSize))
            plaintext = try AES.GCM.open(box, using: key, authenticating: prefix)
        } catch {
            throw Error.wrongPassphrase
        }
        do {
            return try JSONDecoder().decode(TokenBackup.self, from: plaintext)
        } catch {
            throw Error.invalidContents
        }
    }

    private static func deriveKey(passphrase: String, salt: [UInt8]) throws -> SymmetricKey {
        var key = [UInt8](repeating: 0, count: 32)
        let passwordLength = passphrase.utf8.count
        let result = passphrase.withCString { password in
            salt.withUnsafeBufferPointer { saltBuffer in
                key.withUnsafeMutableBufferPointer { keyBuffer in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, passwordLength,
                                         saltBuffer.baseAddress, saltBuffer.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                         rounds, keyBuffer.baseAddress, keyBuffer.count)
                }
            }
        }
        guard result == kCCSuccess else { throw Error.encryptionFailed }
        return SymmetricKey(data: key)
    }
}
