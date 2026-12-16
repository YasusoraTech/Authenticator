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

    func testSelectedSourceRejectsAnOtherwiseValidDifferentExport() throws {
        let data = Data("{\"db\":{\"entries\":[{\"type\":\"totp\",\"info\":{\"secret\":\"JBSWY3DPEHPK3PXP\"}}]}}".utf8)
        XCTAssertEqual(try ImportParserRegistry.all.parse(data).tokens.count, 1)
        let selected = ImportParserRegistry(formats: TokenImport.Source.twoFAS.definition.formats)
        XCTAssertThrowsError(try selected.parse(data)) { error in
            guard case TokenImport.Failure.invalidFile = error else {
                return XCTFail("Expected a source mismatch")
            }
        }
    }

    func testEnteRejectsUnrelatedTextAndCSVWithOTPLinksInsideNotes() throws {
        let selected = ImportParserRegistry(formats: TokenImport.Source.ente.definition.formats)
        let csv = "name,login_totp,notes\nExample,JBSWY3DPEHPK3PXP,\"note\n\(uri)\nend\""
        XCTAssertEqual(try ImportParserRegistry.all.parse(Data(csv.utf8)).tokens.count, 1)
        for text in [csv, "This is an unrelated document"] {
            XCTAssertThrowsError(try selected.parse(Data(text.utf8)))
        }
        let mixed = try selected.parse(Data("bad line\n\(uri)".utf8))
        XCTAssertEqual(mixed.tokens.count, 1)
        XCTAssertEqual(mixed.issues.count, 1)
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
