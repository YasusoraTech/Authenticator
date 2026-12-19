//
//  ImportParserRegistryTests.swift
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

final class ImportParserRegistryTests: XCTestCase {
    private let uri = "otpauth://totp/Fixture?secret=JBSWY3DPEHPK3PXP"
    private let twoFAS = "{\"services\":[{\"secret\":\"JBSWY3DPEHPK3PXP\",\"otp\":{\"account\":\"alex\"}}]}"

    func testSelectedSourceStillImportsAnExportFromAnotherApp() throws {
        let aegis = Data("{\"db\":{\"entries\":[{\"type\":\"totp\",\"info\":{\"secret\":\"JBSWY3DPEHPK3PXP\"}}]}}".utf8)
        let selected = ImportParserRegistry(preferring: TokenImport.Source.twoFAS.definition.formats)
        XCTAssertEqual(try selected.parse(aegis).tokens.count, 1)
        let google = ImportParserRegistry(preferring: TokenImport.Source.google.definition.formats)
        XCTAssertEqual(try google.parse(Data(uri.utf8)).tokens.count, 1)
    }

    func testUnreadableInputStillReportsAnError() throws {
        let selected = ImportParserRegistry(preferring: TokenImport.Source.ente.definition.formats)
        XCTAssertThrowsError(try selected.parse(Data("This is an unrelated document".utf8)))
        XCTAssertThrowsError(try selected.parse(Data("{\"db\":\"ciphertext\"}".utf8))) { error in
            guard case TokenImport.Failure.encrypted = error else { return XCTFail("Expected the encrypted error, got \(error)") }
        }
        let mixed = try selected.parse(Data("bad line\n\(uri)".utf8))
        XCTAssertEqual(mixed.tokens.count, 1)
        XCTAssertEqual(mixed.issues.count, 1)
    }

    func testFallsBackWhenTheFirstMatchingParserFails() throws {
        let token = try TokenImport.token(uri: uri)
        let registry = ImportParserRegistry(parsers: [FailingImportParser(), FixtureImportParser(token: token)])
        XCTAssertEqual(try registry.parse(Data("fixture-format".utf8)).tokens, [token])
        let failing = ImportParserRegistry(parsers: [FailingImportParser()])
        XCTAssertThrowsError(try failing.parse(Data("fixture-format".utf8))) { error in
            guard case TokenImport.Failure.unsupported = error else { return XCTFail("Expected the parser's error, got \(error)") }
        }
    }

    func testEncryptedWinsOverUnreadableAccountsFromAnotherParser() throws {
        let registry = ImportParserRegistry(parsers: [IssuesOnlyImportParser(), EncryptedImportParser()])
        XCTAssertThrowsError(try registry.parse(Data("fixture-format".utf8))) { error in
            guard case TokenImport.Failure.encrypted = error else { return XCTFail("Expected encrypted, got \(error)") }
        }
        let ente = ImportParserRegistry(preferring: TokenImport.Source.ente.definition.formats)
        let export = "{\"kdfParams\":{},\"encryptedData\":\"x\",\"encryptionNonce\":\"y\"}"
        XCTAssertThrowsError(try ente.parse(Data(export.utf8))) { error in
            guard case TokenImport.Failure.encrypted = error else { return XCTFail("Expected encrypted, got \(error)") }
        }
    }

    func testRegistryCanUseAnIndependentParser() throws {
        let token = try TokenImport.token(uri: uri)
        let parser = FixtureImportParser(token: token)
        let registry = ImportParserRegistry(parsers: [parser])
        XCTAssertEqual(try registry.parse(Data("fixture-format".utf8)).tokens, [token])
        XCTAssertThrowsError(try registry.parse(Data("not-the-fixture-format".utf8)))
    }

    func testCapturedPhotoProviderDataOutlivesItsTemporaryFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(twoFAS.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let captured = try ImportInputReader.capture(file)
        try FileManager.default.removeItem(at: file)
        let registry = ImportParserRegistry(formats: [.twoFAS])
        let parsed = try ImportInputReader.read(.data(captured), registry: registry)
        XCTAssertEqual(parsed.first?.tokens.first?.name, "alex")
    }

    func testFileCaptureRejectsOversizedInputBeforeDecoding() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(repeating: 65, count: TokenImport.maximumFileSize + 1).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertThrowsError(try ImportInputReader.capture(file)) { error in
            guard case TokenImport.Failure.tooLarge = error else {
                return XCTFail("Expected the input limit")
            }
        }
    }
}

private struct FixtureImportParser: TokenImportParser {
    let format = ImportFormat.otpURI
    let token: Token

    func matches(_ document: ImportDocument) -> Bool { document.text == "fixture-format" }

    func parse(_ document: ImportDocument) -> TokenImport.Parsed {
        TokenImport.Parsed(tokens: [token])
    }
}

private struct FailingImportParser: TokenImportParser {
    let format = ImportFormat.otpURI
    func matches(_ document: ImportDocument) -> Bool { document.text == "fixture-format" }
    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed { throw TokenImport.Failure.unsupported }
}

private struct IssuesOnlyImportParser: TokenImportParser {
    let format = ImportFormat.otpURI
    func matches(_ document: ImportDocument) -> Bool { document.text == "fixture-format" }
    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed {
        TokenImport.Parsed(issues: [.init(row: 1, reason: "Invalid")])
    }
}

private struct EncryptedImportParser: TokenImportParser {
    let format = ImportFormat.aegis
    func matches(_ document: ImportDocument) -> Bool { document.text == "fixture-format" }
    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed { throw TokenImport.Failure.encrypted }
}
