//
//  BitwardenCSVImportParser.swift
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

struct BitwardenCSVImportParser: TokenImportParser {
    let format = ImportFormat.bitwardenCSV

    func matches(_ document: ImportDocument) -> Bool {
        let header = document.text.prefix { !$0.isNewline }
        return !document.isJSON && header.contains("login_totp") && header.contains(",") && !document.text.lowercased().hasPrefix("otpauth:")
    }

    private struct CSVColumns {
        let count: Int
        let otp: Int
        let name: Int?
        let issuer: Int?
    }

    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed {
        let text = document.text
        var columns: CSVColumns?
        var parsed = TokenImport.Parsed()
        try CSVRows.decode(text) { row, index in
            guard let columns else {
                // Repeated column names only matter for the columns that are read.
                let read = ["login_totp", "login_username", "name"]
                guard let otp = row.firstIndex(of: "login_totp"),
                      read.allSatisfy({ name in row.filter { $0 == name }.count <= 1 }) else { throw TokenImport.Failure.invalidFile }
                columns = CSVColumns(count: row.count, otp: otp, name: row.firstIndex(of: "login_username"),
                                     issuer: row.firstIndex(of: "name"))
                return
            }
            try TokenImport.append(row: index, to: &parsed) {
                guard row.count == columns.count else { throw TokenImport.Failure.invalidAccount }
                let secret = row[columns.otp]
                guard !secret.isEmpty else {
                    return nil
                }
                let name = columns.name.map { row[$0] } ?? ""
                let issuer = columns.issuer.map { row[$0] } ?? ""
                if secret.lowercased().hasPrefix("otpauth:") {
                    return try TokenImport.token(uri: secret, fallbackName: name, fallbackIssuer: issuer)
                }
                return try ImportTokenParameters(name: name, issuer: issuer, secret: secret, type: "TOTP", algorithm: "SHA1", digits: 6, period: 30, counter: 0).token()
            }
        }
        guard columns != nil else { throw TokenImport.Failure.invalidFile }
        guard !parsed.tokens.isEmpty || !parsed.issues.isEmpty else { throw TokenImport.Failure.noAccounts }
        return parsed
    }
}

/// RFC 4180 quoting, including embedded commas, quotes and newlines.
private enum CSVRows {
    static func decode(_ text: String, onRow: ([String], Int) throws -> Void) throws {
        var characters = text.makeIterator()
        var current = characters.next()
        var index = 0
        var row: [String] = []
        var field = ""
        var quoted = false
        var closedQuote = false
        while let char = current {
            var next = characters.next()
            if quoted {
                if char == "\"" {
                    if next == "\"" {
                        field.append("\"")
                        next = characters.next()
                    } else {
                        quoted = false
                        closedQuote = true
                    }
                } else { field.append(char) }
            } else if char == "," {
                guard row.count + 1 < TokenImport.maximumCSVColumns else { throw TokenImport.Failure.invalidFile }
                row.append(field)
                field = ""
                closedQuote = false
            } else if char == "\n" || char == "\r\n" || char == "\r" {
                row.append(field)
                if row != [""] {
                    try onRow(row, index)
                    index += 1
                }
                row = []
                field = ""
                closedQuote = false
            } else if char == "\"" && field.isEmpty && !closedQuote {
                quoted = true
            } else {
                guard !closedQuote && char != "\"" else { throw TokenImport.Failure.invalidFile }
                field.append(char)
            }
            current = next
        }
        guard !quoted else { throw TokenImport.Failure.invalidFile }
        row.append(field)
        if row != [""] { try onRow(row, index) }
    }
}
