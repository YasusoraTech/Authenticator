//
//  TokenImportTests.swift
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

import XCTest
import OneTimePassword
import CoreImage
@testable import Authenticator

final class TokenImportTests: XCTestCase {
    private let secret = "JBSWY3DPEHPK3PXP"
    private let uri = "otpauth://totp/Example:alex%40example.test?secret=JBSWY3DPEHPK3PXP&issuer=Example"

    private func parse(_ json: String) throws -> TokenImport.Parsed {
        try TokenImport.parse(Data(json.utf8))
    }

    func testTwoFASPreservesAccountAndNondefaultSettings() throws {
        let parsed = try parse("""
        {"schemaVersion":4,"services":[{"name":"Example","secret":"\(secret)",
          "otp":{"account":"alex@example.test","issuer":"Example","tokenType":"TOTP","algorithm":"SHA512","digits":8,"period":60}}]}
        """)
        let token = try XCTUnwrap(parsed.tokens.first)
        XCTAssertEqual(token.name, "alex@example.test")
        XCTAssertEqual(token.issuer, "Example")
        XCTAssertEqual(token.generator.factor, .timer(period: 60))
        XCTAssertEqual(token.generator.algorithm, .sha512)
        XCTAssertEqual(token.generator.digits, 8)
        XCTAssertTrue(parsed.issues.isEmpty)
    }

    func testAegisPreservesCounterAndReportsUnsupportedSteam() throws {
        let parsed = try parse("""
        {"version":1,"db":{"version":3,"entries":[
          {"type":"hotp","name":"alex","issuer":"Example","info":{"secret":"\(secret)","algo":"SHA256","digits":8,"counter":4294967297}},
          {"type":"steam","name":"Other","info":{"secret":"\(secret)","algo":"SHA1","digits":5}}
        ]}}
        """)
        XCTAssertEqual(parsed.tokens.count, 1)
        XCTAssertEqual(parsed.tokens[0].generator.factor, .counter(4_294_967_297))
        XCTAssertEqual(parsed.tokens[0].generator.algorithm, .sha256)
        XCTAssertEqual(parsed.issues.count, 1)
        XCTAssertEqual(parsed.issues[0].row, 2)
        XCTAssertFalse(parsed.issues[0].reason.contains(secret))
    }

    func testBitwardenReadsURIsAndBareSecretsAndIgnoresPasswords() throws {
        let parsed = try parse("""
        {"encrypted":false,"items":[
          {"name":"Example","login":{"username":"alex","password":"do not import","totp":"\(secret)"}},
          {"name":"Fallback","login":{"username":"fallback","totp":"\(uri)&algorithm=SHA256&digits=8&period=45"}},
          {"name":"Password only","login":{"password":"not a code"}},
          {"name":"No code","login":{"totp":null}}
        ]}
        """)
        XCTAssertEqual(parsed.tokens.count, 2)
        XCTAssertEqual(parsed.tokens[0].name, "alex")
        XCTAssertEqual(parsed.tokens[0].issuer, "Example")
        XCTAssertEqual(parsed.tokens[1].name, "alex@example.test")
        XCTAssertEqual(parsed.tokens[1].issuer, "Example")
        XCTAssertEqual(parsed.tokens[1].generator.factor, .timer(period: 45))
        XCTAssertEqual(parsed.tokens[1].generator.algorithm, .sha256)
        XCTAssertTrue(parsed.issues.isEmpty)
    }

    func testLastPassPreservesSettings() throws {
        let parsed = try parse("""
        {"accounts":[{"userName":"alex@example.test","issuer":"Example","secret":"\(secret)","digits":8,"timeStep":60,"algorithm":"SHA256"}]}
        """)
        XCTAssertEqual(parsed.tokens.first?.name, "alex@example.test")
        XCTAssertEqual(parsed.tokens.first?.generator.digits, 8)
        XCTAssertEqual(parsed.tokens.first?.generator.factor, .timer(period: 60))
        XCTAssertEqual(parsed.tokens.first?.generator.algorithm, .sha256)
    }

    func testProtonObjectAndArrayExports() throws {
        let entry = """
        {"id":"synthetic","content":{"uri":"\(uri)","entry_type":"Totp","name":"Display title"}}
        """
        let object = try parse("{\"version\":1,\"entries\":[\(entry)]}")
        let array = try parse("[\(entry)]")
        XCTAssertEqual(object.tokens, array.tokens)
        XCTAssertEqual(object.tokens.first?.name, "alex@example.test")
        XCTAssertEqual(object.tokens.first?.issuer, "Example")
    }

    func testEnteTextAcceptsBOMBlankLinesAndCRLF() throws {
        let parsed = try parse("\u{FEFF}\(uri)\r\n\r\n\(uri)&period=60\r\n")
        XCTAssertEqual(parsed.tokens.count, 2)
        XCTAssertEqual(parsed.tokens[1].generator.factor, .timer(period: 60))
        XCTAssertTrue(parsed.issues.isEmpty)
    }

    func testCSVQuotingPreservesMultilineNamesAndDoesNotSplitURICommas() throws {
        let parsed = try parse("""
        name,login_username,login_totp,notes
        "Example, Inc.","alex
        second line",\(secret),"A quoted ""note"" value"
        Ignored,alex,,No code
        Example,alex,"otpauth://totp/Example:alex?secret=\(secret)&issuer=Example, Inc.",
        """)
        XCTAssertEqual(parsed.tokens.count, 2)
        XCTAssertEqual(parsed.tokens[0].issuer, "Example, Inc.")
        XCTAssertEqual(parsed.tokens[0].name, "alex\nsecond line")
        XCTAssertEqual(parsed.tokens[1].issuer, "Example, Inc.")
        XCTAssertTrue(parsed.issues.isEmpty)
        XCTAssertThrowsError(try parse("name,login_totp\n\"unclosed,\(secret)"))
    }

    func testQuotedCSVHeadersAndMalformedRowsPreserveEntryNumbers() throws {
        let parsed = try parse("""
        "name","login_username","login_totp"
        No code,alex,
        Example,alex,\(secret)
        Truncated,\(secret)
        Invalid,alex,INVALID0
        """)
        XCTAssertEqual(parsed.tokens.count, 1)
        XCTAssertEqual(parsed.tokens.first?.issuer, "Example")
        XCTAssertEqual(parsed.issues.map(\.row), [3, 4])
    }

    func testBitwardenIssuesKeepTheirOriginalItemNumbers() throws {
        let parsed = try parse("""
        {"items":[{"name":"Password only","login":{"password":"ignore"}},
        {"name":"Invalid code","login":{"totp":"INVALID0"}}]}
        """)
        XCTAssertTrue(parsed.tokens.isEmpty)
        XCTAssertEqual(parsed.issues.map(\.row), [2])
    }

    func testInvalidTextBeforeCommaContainingURIIsNotMistakenForCSV() throws {
        let parsed = try parse("invalid\notpauth://totp/Acme,Inc?secret=\(secret)")
        XCTAssertEqual(parsed.tokens.first?.name, "Acme,Inc")
        XCTAssertEqual(parsed.issues.map(\.row), [1])
    }

    func testMalformedOTPTypesAndAlgorithmsNeverBecomeDefaults() throws {
        let inputs = [
            "{\"services\":[{\"secret\":\"\(secret)\",\"otp\":{\"tokenType\":1,\"counter\":42}}]}",
            "{\"services\":[{\"secret\":\"\(secret)\",\"otp\":{\"algorithm\":256}}]}",
            "{\"db\":{\"entries\":[{\"type\":\"totp\",\"info\":{\"secret\":\"\(secret)\",\"algo\":256}}]}}",
            "{\"accounts\":[{\"secret\":\"\(secret)\",\"algorithm\":256}]}",
        ]
        for input in inputs {
            let parsed = try parse(input)
            XCTAssertTrue(parsed.tokens.isEmpty)
            XCTAssertEqual(parsed.issues.count, 1)
        }
    }

    func testUnusedMovingFactorFieldsDoNotRejectValidAccounts() throws {
        let timer = try parse("""
        {"services":[{"secret":"\(secret)","otp":{"tokenType":"TOTP","counter":null,"period":60}}]}
        """)
        XCTAssertEqual(timer.tokens.first?.generator.factor, .timer(period: 60))
        XCTAssertTrue(timer.issues.isEmpty)
        let counter = try parse("""
        {"db":{"entries":[{"type":"hotp","info":{"secret":"\(secret)","period":null,"counter":42}}]}}
        """)
        XCTAssertEqual(counter.tokens.first?.generator.factor, .counter(42))
        XCTAssertTrue(counter.issues.isEmpty)
        XCTAssertNoThrow(try TokenImport.token(uri: "otpauth://totp/Test?secret=\(secret)&counter=unused"))
        XCTAssertNoThrow(try TokenImport.token(uri: "otpauth://hotp/Test?secret=\(secret)&counter=42&period=unused"))
    }

    func testEncryptedExportsAreDistinguishedFromEmptyFiles() throws {
        let inputs = [
            "{\"version\":1,\"db\":\"ciphertext\"}",
            "{\"encrypted\":true,\"items\":[]}",
            "{\"version\":1,\"salt\":\"salt\",\"content\":\"ciphertext\"}",
            "{\"version\":1,\"kdfParams\":{\"memLimit\":1,\"opsLimit\":1,\"salt\":\"salt\"},\"encryptedData\":\"ciphertext\",\"encryptionNonce\":\"nonce\"}",
        ]
        for input in inputs {
            XCTAssertThrowsError(try parse(input)) { error in
                guard case TokenImport.Failure.encrypted = error else {
                    return XCTFail("Expected encrypted export")
                }
            }
        }
        XCTAssertThrowsError(try parse("{\"services\":[],\"servicesEncrypted\":\"ciphertext\"}")) { error in
            XCTAssertEqual(error as? TokenImport.Failure, .passwordRequired)
        }
        XCTAssertThrowsError(try parse("{\"items\":[]}"))
        XCTAssertThrowsError(try parse("{}"))
        XCTAssertThrowsError(try parse(""))
    }

    func testMalformedAccountDoesNotChangeSettingsOrExposeSecrets() throws {
        let invalid = [
            "otpauth://totp/Bad?secret=INVALID0",
            uri + "&period=0",
            uri + "&period=nan",
            uri + "&digits=5",
            uri + "&algorithm=MD5",
            uri + "&digits=8&digits=6",
            uri + "&t0=10",
            "otpauth://hotp/Bad?secret=\(secret)",
            "otpauth://hotp/Bad?secret=\(secret)&counter=-1",
            "otpauth://hotp/Bad?secret=\(secret)&counter=18446744073709551615",
        ]
        let parsed = try parse(([uri] + invalid).joined(separator: "\n"))
        XCTAssertEqual(parsed.tokens.count, 1)
        XCTAssertEqual(parsed.issues.count, invalid.count)
        XCTAssertTrue(parsed.issues.allSatisfy { !$0.reason.contains(secret) })
        let bool = try parse("""
        {"accounts":[{"secret":"\(secret)","digits":true}]}
        """)
        XCTAssertTrue(bool.tokens.isEmpty)
        XCTAssertEqual(bool.issues.count, 1)
    }

    func testInputLimitsRejectOversizedFilesAndAccountLists() throws {
        XCTAssertThrowsError(try TokenImport.parse(Data(repeating: 65, count: TokenImport.maximumFileSize + 1)))
        XCTAssertThrowsError(try parse(Array(repeating: uri, count: TokenImport.maximumAccounts + 1).joined(separator: "\n")))
        XCTAssertThrowsError(try TokenImport.parse(Data([0xff, 0x00])))
    }

    func testCSVBoundsColumnsAndCountsOnlyImportedAccounts() throws {
        let header = ["name", "login_totp"] + (0..<TokenImport.maximumCSVColumns).map { "extra\($0)" }
        XCTAssertThrowsError(try parse(header.joined(separator: ",") + "\nExample,\(secret)"))
        let passwordRows = String(repeating: "Password only,\n", count: TokenImport.maximumAccounts + 1)
        let parsed = try parse("name,login_totp\n" + passwordRows + "Example,\(secret)")
        XCTAssertEqual(parsed.tokens.count, 1)
        XCTAssertTrue(parsed.issues.isEmpty)
    }

    func testIrrelevantURIParametersDoNotRejectAccounts() throws {
        let parsed = try parse("otpauth://totp/Example:alex?secret=\(secret)&image=&image=a&flag&issuer=Example&issuer=Other")
        XCTAssertEqual(parsed.tokens.first?.issuer, "Example")
        XCTAssertTrue(parsed.issues.isEmpty)
        XCTAssertEqual(try parse("otpauth://totp/x?secret=\(secret)&digits=6&digits=6").tokens.count, 1)
        let conflicting = try parse("otpauth://totp/x?secret=\(secret)&digits=6&digits=8\n\(uri)")
        XCTAssertEqual(conflicting.tokens.count, 1)
        XCTAssertEqual(conflicting.issues.count, 1)
    }

    func testNullSettingsUseDefaults() throws {
        let parsed = try parse("""
        {"services":[{"secret":"\(secret)","otp":{"tokenType":null,"algorithm":null,"digits":null,"period":null}}]}
        """)
        let token = try XCTUnwrap(parsed.tokens.first)
        XCTAssertEqual(token.generator.digits, 6)
        XCTAssertEqual(token.generator.algorithm, .sha1)
        XCTAssertEqual(token.generator.factor, .timer(period: 30))
    }

    func testCSVIgnoresRepeatedUnusedColumns() throws {
        let parsed = try parse("name,fields,fields,login_totp,,\nExample,a,b,\(secret),,")
        XCTAssertEqual(parsed.tokens.count, 1)
        XCTAssertThrowsError(try parse("name,login_totp,login_totp\nExample,\(secret),\(secret)"))
    }
}
