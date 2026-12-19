//
//  TokenImport.swift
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

import CoreFoundation
import Foundation
import OneTimePassword

/// Shared validation and normalized results for independently written import adapters.
enum TokenImport {
    static let maximumFileSize = 10 * 1_024 * 1_024
    static let maximumAccounts = 1_000
    static let maximumCSVColumns = 256

    struct Batch: Equatable {
        let format: ImportFormat
        let id: UInt64
        let count: Int
        let index: Int
    }

    struct Issue: Equatable {
        let row: Int
        let reason: String
    }

    struct Parsed {
        var tokens: [Token] = []
        var issues: [Issue] = []
        var batch: Batch?
    }

    static func parse(_ data: Data) throws -> Parsed {
        try ImportParserRegistry.all.parse(data)
    }

    typealias Object = [String: Any]

    static func readRows<Row>(_ rows: [Row], decode: (Row) throws -> Token?) throws -> Parsed {
        var parsed = Parsed()
        for (index, row) in rows.enumerated() {
            try append(row: index + 1, to: &parsed) { try decode(row) }
        }
        guard !parsed.tokens.isEmpty || !parsed.issues.isEmpty else { throw Failure.noAccounts }
        return parsed
    }

    static func append(row: Int, to parsed: inout Parsed, decode: () throws -> Token?) throws {
        do {
            if let token = try decode() { parsed.tokens.append(token) }
        } catch {
            let reason = (error as? Failure)?.localizedDescription ?? Failure.invalidAccount.localizedDescription
            parsed.issues.append(Issue(row: row, reason: reason))
        }
        guard parsed.tokens.count + parsed.issues.count <= maximumAccounts else { throw Failure.tooLarge }
    }

    static func token(uri: String) throws -> Token {
        try token(uri: uri, fallbackName: "", fallbackIssuer: "")
    }

    static func token(uri: String, fallbackName: String, fallbackIssuer: String) throws -> Token {
        guard let url = URLComponents(string: uri.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "otpauth", let type = url.host else { throw Failure.invalidAccount }
        // Unknown, empty or repeated parameters are ignored, unless a repeated parameter
        // that affects the code has conflicting values.
        var values: [String: String] = [:]
        for item in url.queryItems ?? [] {
            guard let value = item.value else { continue }
            let key = item.name.lowercased()
            if let existing = values[key] {
                if existing != value && codeParameters.contains(key) { throw Failure.invalidAccount }
                continue
            }
            values[key] = value
        }
        // A nonzero time origin changes the code, and is not supported by the generator.
        if let origin = values["t0"], origin != "0" { throw Failure.unsupported }
        if let encoder = values["encoder"], !encoder.isEmpty { throw Failure.unsupported }
        let label = String(url.path.dropFirst())
        let pieces = label.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let labelIssuer = pieces.count == 2 ? String(pieces[0]) : ""
        let name = pieces.count == 2 ? String(pieces[1]) : label
        return try ImportTokenParameters(name: name.isEmpty ? fallbackName : name,
                                         issuer: values["issuer"] ?? (labelIssuer.isEmpty ? fallbackIssuer : labelIssuer),
                                         secret: requiredString(values, "secret"), type: type,
                                         algorithm: values["algorithm"] ?? "SHA1", digits: integer(values, "digits", default: 6),
                                         period: type.lowercased() == "totp" ? integer(values, "period", default: 30) : 30,
                                         counter: type.lowercased() == "hotp" ? counter(values, "counter") : 0).token()
    }

    private static let codeParameters: Set = ["secret", "algorithm", "digits", "period", "counter", "t0", "encoder"]

    static func string(_ object: Object, _ key: String) -> String? { object[key] as? String }

    static func requiredString(_ object: Object, _ key: String) throws -> String {
        guard let value = string(object, key) else { throw Failure.invalidAccount }
        return value
    }

    /// A missing or null setting uses the default.
    static func setting(_ object: Object, _ key: String, default defaultValue: String) throws -> String {
        guard let raw = object[key], !(raw is NSNull) else {
            return defaultValue
        }
        return try requiredString(object, key)
    }

    private static func numberText(_ value: Any) throws -> String {
        if let text = value as? String {
            return text
        }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            throw Failure.invalidAccount
        }
        return number.stringValue
    }

    /// A missing or null setting uses the default.
    static func integer(_ object: Object, _ key: String, default defaultValue: Int) throws -> Int {
        guard let raw = object[key], !(raw is NSNull) else {
            return defaultValue
        }
        guard let value = Int(try numberText(raw)) else { throw Failure.invalidAccount }
        return value
    }

    static func counter(_ object: Object, _ key: String) throws -> UInt64 {
        guard let raw = object[key], let value = UInt64(try numberText(raw)) else { throw Failure.invalidAccount }
        return value
    }
}
