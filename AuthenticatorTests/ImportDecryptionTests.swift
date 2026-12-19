//
//  ImportDecryptionTests.swift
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

final class ImportDecryptionTests: XCTestCase {
    // Synthetic exports, encrypted with Python's hashlib and cryptography packages, an
    // implementation independent of the app's. Password: "correct horse ✓".
    private let password = "correct horse ✓"
    /// 2FAS export with the `reference` field the app writes, sharing the services salt.
    private let twoFASWithReference = #"{"services":[],"schemaVersion":4,"servicesEncrypted":"IeeZovkxuISNgU2NqjYFjwAJ2wNzFyOhyY9v0BgH43bI0udJpY6F8iU+0IoYyJq3TEC2l1PIA8K7tSNyRA3L0nLJ8G6UKL8hZ8vWhsY64IeWLI7mRjhKi6/xq/25EGkO0n2weFkHV/dzRyoE7Gt5Qkaj01ZvUnMabvdbi62tonz4NyNVVG9JoGexe3tf/KidQuUivn3e+egvOFNYCrm5idPKyIaeHwy33kjCAY/j3LPT9qChoiJ9en0=:AJTx9aTMSO9jtG3aO9X3NYkLIQjA15x2kXHZrqAc3Jg=:5VlqHra4hInMSRkI","reference":"jnIKPQJvonpHUHZzgwvimXY+tsTm50SFPHS18EMA5w==:AJTx9aTMSO9jtG3aO9X3NYkLIQjA15x2kXHZrqAc3Jg=:eMeeJQZ1biMNWTJ+"}"#
    private let twoFAS = #"{"services":[],"schemaVersion":4,"servicesEncrypted":"ylHRzo0pcu29dgMM/DdK+GXdI8s8uo/jOSti752G/6LX4upwV8neWY8eU+H3I3uBU49cuKUX3FiNCh8VWfEKydIzTU6K3xWAGQAkLzLiwUQJwgGCRVHzLyg1EZXXBgfR8+Wy1UpA61Uu+5YnuvCli3TumUQoMZvcVD/0xjSLOEngmBQRvvQ0E1DGIVgfz+KX0p1t0NYBLD7M8H2bSQZjmogDKa6AisLHYOuLAVFZgnSp1yT8NvgYwPM=:5m2jtljmYO4il0a9moHmZosV5CRSh2oiNdmLw+nHGnU=:2vjY61QjBLCxsdG2"}"#
    private let aegis = #"{"version":1,"header":{"slots":[{"type":2,"uuid":"75079bb6-0e7a-42f6-a404-3825a2acd500","key":"3e183ba97bee1197631b7a3a072f095986929fd9c59e4d2ea873eb06a990bf56","key_params":{"nonce":"555dafcd3886775ba2f9dd61","tag":"e41419d6c1065cc08a7105928b8e0ee2"}},{"type":1,"uuid":"baf45a1d-bf09-4ea0-8203-fee33ab05582","key":"a416f25c262af56c3dd5fa5edb030643d1b046d9dd98fb286e2368fdf60141ef","key_params":{"nonce":"d6fa643531095dc00c46aa17","tag":"d78c034b87872f7d74002d29a1119e7c"},"n":1024,"r":8,"p":1,"salt":"e7075e57a5c1538983a65320749dd3b6f69d13df36fc04c866cb7dbc22f0e3bc"}],"params":{"nonce":"f7da4be3cb82e8ea34a8fb11","tag":"1f75b758b0f8538c4235da624ee833b7"}},"db":"5vzA9AsoWJvh8JMXJ5PO//QvqtxPAe81lIBSBAZzCJq8XcDif/54DhXMI/ayI1pswSDyw2tmjWTvBiwg70Gwf3Tj10gL6rfE1U7ghdaIDCjqErWDfProeGwF77etxC1tJkT4xy6fLInpW5W6OYFR+ZXWhS6gEsPwEKYRDdgb6C7frj78HEQ5ca62z9jWsi+jIX0/0eaPwQdf2rxGsj7+HJAJDKwf"}"#

    func testScryptMatchesRFC7914Vectors() throws {
        XCTAssertEqual(try ImportDecryption.scrypt(Data(), salt: Data(), n: 16, r: 1, p: 1, length: 64).hexString,
                       "77d6576238657b203b19ca42c18a0497f16b4844e3074ae8dfdffa3fede21442fcd0069ded0948f8326a753a0fc81f17e8d3e0fb2e0d3628cf35e20c38d18906")
        XCTAssertEqual(try ImportDecryption.scrypt(Data("password".utf8), salt: Data("NaCl".utf8), n: 1_024, r: 8, p: 16, length: 64).hexString,
                       "fdbabe1c9d3472007856e7190d01e9fe7c6ad7cbc8237830e77376634b3731622eaf30d92e22a3886ff109279d9830dac727afb94a83ee6d8360cbdfa2cc0640")
    }

    func testScryptRejectsParametersThatCouldExhaustMemoryOrTime() {
        for (n, r, p) in [(1 << 20, 8, 1), (1_000, 8, 1), (1, 8, 1), (1_024, 0, 1), (1_024, 8, 0), (1 << 16, 8, 16)] {
            XCTAssertThrowsError(try ImportDecryption.scrypt(Data("x".utf8), salt: Data("y".utf8), n: n, r: r, p: p, length: 32), "\(n) \(r) \(p)")
        }
    }

    func testEncryptedTwoFASAsksForPasswordThenImports() throws {
        try assertPasswordFlow(twoFAS)
    }

    func testEncryptedTwoFASWithTheAppsOwn256ByteSaltImports() throws {
        // 2FAS Android generates 256-byte salts; same password and account as above.
        try assertPasswordFlow(#"{"services":[],"schemaVersion":4,"servicesEncrypted":"dQ8Oabsn0udPM0pw+2PbeHS5Iyz57i1UOP/Z3k3bPVNMRMxArscJ/VRRcaa+vI1K9l/BDcciRYPAPgyRafm3HSioX57/e+8pmbwctaG/wDeMFjyC0lkO/jOMBm5imkojrJtBeNj7bo3R0WqjBD64jPG8diClZt2t6VXV5xZhjWH7E3EKJ1Kuiv9a2YLPRs7Rqwwxoaltx1oLgx5YJe7s8OhkzitgkbRXS41XIVJtUenp9HOCaaq++VM=:CILkE3M/+nmYERj9eI0eIbnipJzgQU+POLCKhO8/jNv2OK0QtQPOXqtqW/Cc3kKmq0gtqKVlA4scTuWLrcHQ1E6UQPC9PJQPW2kH2s4vII9V1AVyTLLkbr9dTjmce5cHYF21gAPQ3fauAjC9Rv1k3VhiBjykZdhYTGvmY10wCltv1e4/fxoDUhib1hs9e4e6KE/lAApDwgmV4UahfqNCizIkwOFkM2+8np3xpA+Rw16/2PL/2kS4nvki7+VrZ3PJ/DA1hwU7nsEezqEqaV8r2GPgL1HN2UOWOweTl3/jmM5hzAsjfcBcKw19bZbjCE66tlfRNFuzRrls5jBVmLmkWw==:gkJEfQ8hxxHS9zZh"}"#)
    }

    func testEncryptedAegisSkipsBiometricSlotAndImports() throws {
        try assertPasswordFlow(aegis)
    }

    func testAegisVaultWithoutPasswordSlotIsReportedAsEncrypted() throws {
        var root = try object(aegis)
        var header = try XCTUnwrap(root["header"] as? TokenImport.Object)
        header["slots"] = (header["slots"] as? [TokenImport.Object])?.filter { $0["type"] as? Int != 1 }
        root["header"] = header
        assertFailure(.encrypted, try parse(json(root), password: password))
    }

    func testDamagedAegisVaultIsNotReportedAsAWrongPassword() throws {
        var root = try object(aegis)
        var header = try XCTUnwrap(root["header"] as? TokenImport.Object)
        header["params"] = ["nonce": "000000000000000000000000", "tag": "00000000000000000000000000000000"]
        root["header"] = header
        assertFailure(.invalidFile, try parse(json(root), password: password))
    }

    func testAegisRejectsOversizedScryptParametersWithoutTryingThem() throws {
        var root = try object(aegis)
        var header = try XCTUnwrap(root["header"] as? TokenImport.Object)
        header["slots"] = (header["slots"] as? [TokenImport.Object])?.map { slot in
            var slot = slot
            if slot["type"] as? Int == 1 { slot["n"] = 1 << 24 }
            return slot
        }
        root["header"] = header
        assertFailure(.invalidFile, try parse(json(root), password: password))
    }

    func testAegisTriesOnlyALimitedNumberOfPasswordSlots() throws {
        func vault(decoys: Int) throws -> String {
            var root = try object(aegis)
            var header = try XCTUnwrap(root["header"] as? TokenImport.Object)
            let slots = try XCTUnwrap(header["slots"] as? [TokenImport.Object])
            let real = try XCTUnwrap(slots.first { $0["type"] as? Int == 1 })
            let decoy = real.merging(["salt": String(repeating: "ab", count: 32)]) { $1 }
            header["slots"] = Array(repeating: decoy, count: decoys) + [real]
            root["header"] = header
            return try json(root)
        }
        XCTAssertEqual(try parse(vault(decoys: 3), password: password).tokens.count, 1)
        assertFailure(.wrongPassword, try parse(vault(decoys: ImportDecryption.maximumAegisPasswordSlots), password: password))
    }

    func testUnusableAegisSlotsNeitherUseTheBudgetNorCountAsAWrongPassword() throws {
        func vault(_ change: (inout TokenImport.Object) -> Void, keepReal: Bool) throws -> String {
            var root = try object(aegis)
            var header = try XCTUnwrap(root["header"] as? TokenImport.Object)
            let slots = try XCTUnwrap(header["slots"] as? [TokenImport.Object])
            let real = try XCTUnwrap(slots.first { $0["type"] as? Int == 1 })
            var broken = real
            change(&broken)
            header["slots"] = keepReal ? [broken, real] : [broken]
            root["header"] = header
            return try json(root)
        }
        let tooBig: (inout TokenImport.Object) -> Void = { $0["n"] = 1 << 17 }
        let shortTag: (inout TokenImport.Object) -> Void = { $0["key_params"] = ["nonce": "000000000000000000000000", "tag": "00"] }
        let emptyNonce: (inout TokenImport.Object) -> Void = { $0["key_params"] = ["nonce": "", "tag": String(repeating: "0", count: 32)] }
        let hugeSalt: (inout TokenImport.Object) -> Void = { $0["salt"] = String(repeating: "ab", count: 1_000_000) }
        for change in [tooBig, shortTag, emptyNonce, hugeSalt] {
            XCTAssertEqual(try parse(vault(change, keepReal: true), password: password).tokens.count, 1)
            assertFailure(.invalidFile, try parse(vault(change, keepReal: false), password: password))
        }
    }

    func testHexDecodingRejectsNonHexWithoutCrashing() {
        XCTAssertEqual(ImportDecryption.hex("00ffA0"), Data([0x00, 0xff, 0xa0]))
        XCTAssertEqual(ImportDecryption.hex(""), Data())
        for bad in ["é", "aé", "éa", "0g", "abc", "+1", " 0", "😀😀"] {
            XCTAssertNil(ImportDecryption.hex(bad), bad)
        }
        XCTAssertNil(ImportDecryption.hex("0000", maximumBytes: 1))
        XCTAssertNil(ImportDecryption.hex(42))
    }

    func testAegisWithNonHexFieldsIsUnreadableNotACrash() throws {
        for field in ["salt", "key"] {
            var root = try object(aegis)
            var header = try XCTUnwrap(root["header"] as? TokenImport.Object)
            header["slots"] = (header["slots"] as? [TokenImport.Object])?.map { slot in
                slot["type"] as? Int == 1 ? slot.merging([field: "é"]) { $1 } : slot
            }
            root["header"] = header
            assertFailure(.invalidFile, try parse(json(root), password: password))
        }
        var root = try object(aegis)
        var header = try XCTUnwrap(root["header"] as? TokenImport.Object)
        header["params"] = ["nonce": "é", "tag": "é"]
        root["header"] = header
        assertFailure(.invalidFile, try parse(json(root), password: password))
    }

    func testEncryptedTwoFASWithReferenceAsksForPasswordThenImports() throws {
        try assertPasswordFlow(twoFASWithReference)
    }

    func testDamagedTwoFASServicesWithTheRightPasswordIsUnreadableNotAWrongPassword() throws {
        var root = try object(twoFASWithReference)
        let services = try XCTUnwrap(root["servicesEncrypted"] as? String)
        // Flip the first ciphertext byte; the reference stays intact.
        var parts = services.split(separator: ":").map(String.init)
        var bytes = try XCTUnwrap(Data(base64Encoded: parts[0]))
        bytes[0] ^= 0xff
        parts[0] = bytes.base64EncodedString()
        root["servicesEncrypted"] = parts.joined(separator: ":")
        let damaged = try json(root)
        assertFailure(.invalidFile, try parse(damaged, password: password))
        assertFailure(.wrongPassword, try parse(damaged, password: "correct horse"))
    }

    func testTwoFASWithExtraTrailingPartIsRejected() throws {
        var root = try object(twoFASWithReference)
        root["servicesEncrypted"] = try XCTUnwrap(root["servicesEncrypted"] as? String) + ":garbage"
        assertFailure(.invalidFile, try parse(json(root), password: password))
    }

    func testTwoFASRejectsOversizedSalt() throws {
        let salt = Data(repeating: 1, count: ImportDecryption.maximumTwoFASSaltSize + 1).base64EncodedString()
        let payload = Data(repeating: 0, count: 32).base64EncodedString() + ":" + salt + ":" + Data(count: 12).base64EncodedString()
        assertFailure(.invalidFile, try parse(#"{"services":[],"servicesEncrypted":"\#(payload)"}"#, password: password))
    }

    func testTwoFASWithManySeparatorsIsRejectedCheaply() throws {
        let payload = "a:b:c" + String(repeating: ":", count: 1_000_000)
        assertFailure(.invalidFile, try parse(#"{"services":[],"servicesEncrypted":"\#(payload)"}"#, password: password))
    }

    func testDamagedTwoFASPayloadIsReportedAsUnreadable() throws {
        assertFailure(.invalidFile, try parse(#"{"services":[],"servicesEncrypted":"not:base64!:x"}"#, password: password))
    }

    private func assertPasswordFlow(_ export: String, file: StaticString = #filePath, line: UInt = #line) throws {
        assertFailure(.passwordRequired, try parse(export, password: nil), file: file, line: line)
        assertFailure(.wrongPassword, try parse(export, password: "correct horse"), file: file, line: line)
        assertFailure(.wrongPassword, try parse(export, password: ""), file: file, line: line)
        let parsed = try parse(export, password: password)
        let token = try XCTUnwrap(parsed.tokens.first, file: file, line: line)
        XCTAssertEqual(parsed.tokens.count, 1, file: file, line: line)
        XCTAssertTrue(parsed.issues.isEmpty, file: file, line: line)
        XCTAssertEqual(token.name, "alex", file: file, line: line)
        XCTAssertEqual(token.issuer, "Example", file: file, line: line)
        XCTAssertEqual(token.generator.secret, Data([0x48, 0x65, 0x6c, 0x6c, 0x6f, 0x21, 0xde, 0xad, 0xbe, 0xef]), file: file, line: line)
        XCTAssertEqual(token.generator.factor, .timer(period: 30), file: file, line: line)
    }

    private func parse(_ text: String, password: String?) throws -> TokenImport.Parsed {
        try ImportParserRegistry.all.parse(Data(text.utf8), password: password)
    }

    private func assertFailure(_ expected: TokenImport.Failure, _ expression: @autoclosure () throws -> TokenImport.Parsed,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try expression(), file: file, line: line) { error in
            XCTAssertEqual(error as? TokenImport.Failure, expected, file: file, line: line)
        }
    }

    private func object(_ text: String) throws -> TokenImport.Object {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? TokenImport.Object)
    }

    private func json(_ object: TokenImport.Object) throws -> String {
        try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: object), encoding: .utf8))
    }
}

private extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
