//
//  ImportModels.swift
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

struct ImportTokenParameters {
    let name: String
    let issuer: String
    let secret: String
    var type = "TOTP"
    var algorithm = "SHA1"
    var digits = 6
    var period = 30
    var counter: UInt64 = 0

    func token() throws -> Token {
        guard let decoded = OTPSecret.decode(secret) else { throw TokenImport.Failure.invalidAccount }
        let factor: Generator.Factor
        switch type.uppercased() {
        case "TOTP":
            guard period > 0 else { throw TokenImport.Failure.invalidAccount }
            factor = .timer(period: TimeInterval(period))
        case "HOTP":
            guard counter < UInt64.max else { throw TokenImport.Failure.invalidAccount }
            factor = .counter(counter)
        default:
            throw TokenImport.Failure.unsupported
        }
        let hash: Generator.Algorithm
        switch algorithm.uppercased().replacingOccurrences(of: "-", with: "") {
        case "SHA1":
            hash = .sha1
        case "SHA256":
            hash = .sha256
        case "SHA512":
            hash = .sha512
        default:
            throw TokenImport.Failure.unsupported
        }
        guard (6...8).contains(digits) else { throw TokenImport.Failure.unsupported }
        return Token(name: name, issuer: issuer,
                     generator: try Generator(factor: factor, secret: decoded, algorithm: hash, digits: digits))
    }
}

struct ImportReview {
    let parsed: TokenImport.Parsed
    let existing: [Token]
}

struct ImportPreview {
    let tokens: [Token]
    let existing: Set<Int>
    let duplicateCount: Int

    init(tokens: [Token], existing: [Token]) {
        var unique: [Token] = []
        var alreadyHere: Set<Int> = []
        var duplicates = 0
        for token in tokens {
            if let index = unique.firstIndex(where: { $0.matchesBackupToken(token) }) {
                duplicates += 1
                // A repeated HOTP account can carry a newer counter. Keep the latest
                // counter from the export; the store still preserves any live account.
                if case .counter(let count) = token.generator.factor,
                   case .counter(let previous) = unique[index].generator.factor, count > previous {
                    unique[index] = Token(name: unique[index].name, issuer: unique[index].issuer, generator: token.generator)
                }
                continue
            }
            if existing.contains(where: { $0.matchesBackupToken(token) }) { alreadyHere.insert(unique.count) }
            unique.append(token)
        }
        self.tokens = unique
        self.existing = alreadyHere
        duplicateCount = duplicates
    }
}

struct ImportSummary {
    let added: Int
    let unreadable: Int

    var message: String {
        let saved = added == 0 ? "These accounts are already here." : "Imported \(added) account\(added == 1 ? "" : "s")."
        if unreadable > 0 {
            return "\(saved) \(unreadable) account\(unreadable == 1 ? "" : "s") couldn’t be imported. Keep your old app."
        }
        return added == 0 ? saved : saved + " Check your codes before deleting the export."
    }
}
