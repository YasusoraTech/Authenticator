//
//  ImportParser.swift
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

enum ImportFormat: CaseIterable {
    case googleMigration, twoFAS, aegis, bitwardenJSON, bitwardenCSV, lastPass, proton, otpURI

    var parser: any TokenImportParser {
        switch self {
        case .googleMigration:
            return GoogleMigrationImportParser()
        case .twoFAS:
            return TwoFASImportParser()
        case .aegis:
            return AegisImportParser()
        case .bitwardenJSON:
            return BitwardenJSONImportParser()
        case .bitwardenCSV:
            return BitwardenCSVImportParser()
        case .lastPass:
            return LastPassImportParser()
        case .proton:
            return ProtonImportParser()
        case .otpURI:
            return OTPURIImportParser()
        }
    }
}

/// Parsers have no storage or presentation side effects.
protocol TokenImportParser {
    var format: ImportFormat { get }

    func matches(_ document: ImportDocument) -> Bool
    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed
}

struct ImportDocument {
    let text: String
    let object: TokenImport.Object?
    let array: [TokenImport.Object]?
    let isJSON: Bool

    init(_ data: Data) throws {
        guard data.count <= TokenImport.maximumFileSize else { throw TokenImport.Failure.tooLarge }
        guard let decoded = String(data: data, encoding: .utf8) else { throw TokenImport.Failure.invalidFile }
        text = decoded.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        guard !text.isEmpty else { throw TokenImport.Failure.noAccounts }
        isJSON = text.hasPrefix("{") || text.hasPrefix("[")
        if isJSON {
            guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else { throw TokenImport.Failure.invalidFile }
            object = json as? TokenImport.Object
            array = json as? [TokenImport.Object]
        } else {
            object = nil
            array = nil
        }
    }
}

struct ImportParserRegistry {
    static let all = ImportParserRegistry(formats: ImportFormat.allCases)
    private let parsers: [any TokenImportParser]

    init(formats: [ImportFormat]) {
        parsers = formats.map(\.parser)
    }

    init(parsers: [any TokenImportParser]) {
        self.parsers = parsers
    }

    func parse(_ data: Data) throws -> TokenImport.Parsed {
        let document = try ImportDocument(data)
        guard let parser = parsers.first(where: { $0.matches(document) }) else { throw TokenImport.Failure.invalidFile }
        return try parser.parse(document)
    }
}
