//
//  OTPURIImportParser.swift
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

struct OTPURIImportParser: TokenImportParser {
    let format = ImportFormat.otpURI

    func matches(_ document: ImportDocument) -> Bool {
        if Self.isEncryptedEnteExport(document) { return true }
        guard !document.isJSON, !document.text.lowercased().hasPrefix("otpauth-migration:"),
              !BitwardenCSVImportParser().matches(document) else { return false }
        var containsURI = false
        document.text.enumerateLines { line, stop in
            if line.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("otpauth:") {
                containsURI = true
                stop = true
            }
        }
        return containsURI
    }

    /// Ente's plain-text export is a list of otpauth links; its encrypted export is JSON.
    private static func isEncryptedEnteExport(_ document: ImportDocument) -> Bool {
        document.object?["encryptedData"] != nil && document.object?["kdfParams"] != nil
    }

    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed {
        if Self.isEncryptedEnteExport(document) { throw TokenImport.Failure.encrypted }
        var lines: [String] = []
        var tooManyLines = false
        document.text.enumerateLines { line, stop in
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else {
                return
            }
            guard lines.count < TokenImport.maximumAccounts else {
                tooManyLines = true
                stop = true
                return
            }
            lines.append(line)
        }
        guard !tooManyLines else { throw TokenImport.Failure.tooLarge }
        return try TokenImport.readRows(lines) { try TokenImport.token(uri: $0) }
    }
}

struct GoogleMigrationImportParser: TokenImportParser {
    let format = ImportFormat.googleMigration

    func matches(_ document: ImportDocument) -> Bool {
        document.text.lowercased().hasPrefix("otpauth-migration:")
    }

    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed {
        try GoogleMigration.parse(document.text)
    }
}
