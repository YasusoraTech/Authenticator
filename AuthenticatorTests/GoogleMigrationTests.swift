//
//  GoogleMigrationTests.swift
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

import OneTimePassword
import XCTest
@testable import Authenticator

final class GoogleMigrationTests: XCTestCase {
    private let secret = "JBSWY3DPEHPK3PXP"
    private let uri = "otpauth://totp/Example:alex%40example.test?secret=JBSWY3DPEHPK3PXP&issuer=Example"

    private func parse(_ text: String) throws -> TokenImport.Parsed {
        try TokenImport.parse(Data(text.utf8))
    }

    func testImportedCodesMatchRFC4226AndRFC6238Vectors() throws {
        let rfcSecret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        let hotp = try TokenImport.token(uri: "otpauth://hotp/Test?secret=\(rfcSecret)&counter=0")
        XCTAssertEqual(try hotp.generator.password(at: Date(timeIntervalSince1970: 59)), "755224")
        let totp = try TokenImport.token(uri: "otpauth://totp/Test?secret=\(rfcSecret)&digits=8")
        XCTAssertEqual(try totp.generator.password(at: Date(timeIntervalSince1970: 59)), "94287082")
    }

    func testGoogleTransferPreservesSecretAlgorithmDigitsAndCounter() throws {
        let result = try TokenImport.parse(Data(migrationURI(account: googleAccount(type: 1, counter: 1 << 40, algorithm: 2, digits: 2)).utf8))
        let token = try XCTUnwrap(result.tokens.first)
        XCTAssertEqual(token.generator.secret, Data([1, 2, 3, 4, 5]))
        XCTAssertEqual(token.name, "alex")
        XCTAssertEqual(token.issuer, "Example")
        XCTAssertEqual(token.generator.algorithm, .sha256)
        XCTAssertEqual(token.generator.digits, 8)
        XCTAssertEqual(token.generator.factor, .counter(1 << 40))
    }

    func testGoogleBatchesCollectInOrderWithoutDuplicatingRescans() throws {
        let first = try GoogleMigration.parse(migrationURI(index: 0, count: 2))
        let second = try GoogleMigration.parse(migrationURI(index: 1, count: 2, account: googleAccount(name: "second")))
        var collection = ImportSession()
        XCTAssertNil(try collection.receive(second))
        XCTAssertNil(try collection.receive(second))
        XCTAssertTrue(collection.progress.hasPrefix("1 of 2"))
        let completed = try XCTUnwrap(collection.receive(first))
        XCTAssertEqual(completed.tokens.map(\.name), ["alex", "second"])
    }

    func testGoogleBatchesRejectOtherTransfersAndOversizedMetadata() throws {
        var collection = ImportSession()
        XCTAssertNil(try collection.receive(GoogleMigration.parse(migrationURI(index: 0, count: 2))))
        XCTAssertThrowsError(try collection.receive(GoogleMigration.parse(migrationURI(index: 1, count: 2, id: 99))))
        XCTAssertThrowsError(try collection.receive(parse(uri)))
        XCTAssertThrowsError(try GoogleMigration.parse(migrationURI(index: 2, count: 2)))
        XCTAssertThrowsError(try GoogleMigration.parse(migrationURI(count: 101)))
    }

    func testGoogleInvalidUTF8NameStillImports() throws {
        let account = field(1, bytes: Data([1, 2, 3, 4, 5])) + field(2, bytes: Data([0x61, 0xff, 0x62]))
            + field(4, number: 1) + field(5, number: 1) + field(6, number: 2)
        let token = try XCTUnwrap(GoogleMigration.parse(migrationURI(account: account)).tokens.first)
        XCTAssertEqual(token.name, "a\u{FFFD}b")
    }

    func testGoogleVersionFieldDoesNotGateImport() throws {
        for version: UInt64 in [0, 1, 2, 3, 99] {
            XCTAssertEqual(try GoogleMigration.parse(migrationURI(version: version)).tokens.count, 1, "version \(version)")
        }
    }

    func testGoogleVersion2ExportWithoutIssuerOrBatchID() throws {
        // Shape of a current Google Authenticator export: version 2, no issuer, no batch_id.
        let account = field(1, bytes: Data([1, 2, 3, 4, 5])) + field(2, bytes: Data("test".utf8))
            + field(4, number: 1) + field(5, number: 1) + field(6, number: 2)
        let result = try TokenImport.parse(Data(encodedURI(field(1, bytes: account) + field(2, number: 2)
            + field(3, number: 1) + field(4, number: 0)).utf8))
        let token = try XCTUnwrap(result.tokens.first)
        XCTAssertTrue(result.issues.isEmpty)
        XCTAssertEqual(token.name, "test")
        XCTAssertEqual(token.issuer, "")
        XCTAssertEqual(token.generator.factor, .timer(period: 30))
    }

    func testFailedMultiQRReadDoesNotChangePendingTransfer() throws {
        let first = try GoogleMigration.parse(migrationURI(index: 0, count: 2))
        let second = try GoogleMigration.parse(migrationURI(index: 1, count: 2))
        let foreign = try GoogleMigration.parse(migrationURI(index: 0, count: 2, id: 99))
        let standalone = try GoogleMigration.parse(migrationURI())
        var collection = ImportSession()
        XCTAssertThrowsError(try collection.receive([standalone, foreign]))
        XCTAssertFalse(collection.isPending)
        XCTAssertNotNil(try collection.receive([parse(uri)]))

        XCTAssertNil(try collection.receive([first]))
        let previousProgress = collection.progress
        XCTAssertThrowsError(try collection.receive([second, foreign]))
        XCTAssertEqual(collection.progress, previousProgress)
        XCTAssertEqual(try collection.receive([second])?.tokens.count, 2)
    }

    func testGoogleBatchIssuesHaveDistinctEntryNumbersAcrossParts() throws {
        let unsupported = googleAccount(algorithm: 4)
        let first = try GoogleMigration.parse(migrationURI(index: 0, count: 2, account: unsupported))
        let second = try GoogleMigration.parse(migrationURI(index: 1, count: 2, account: unsupported))
        var collection = ImportSession()
        let completed = try XCTUnwrap(collection.receive([second, first]))
        XCTAssertEqual(completed.issues.map(\.row), [1, 2])
    }

    func testGoogleRescanRejectsConflictingIssuePositions() throws {
        let token = try TokenImport.token(uri: uri)
        let batch = TokenImport.Batch(format: .googleMigration, id: 42, count: 2, index: 0)
        let first = TokenImport.Parsed(tokens: [token], issues: [.init(row: 1, reason: "Invalid")], batch: batch)
        let conflicting = TokenImport.Parsed(tokens: [token], issues: [.init(row: 2, reason: "Invalid")], batch: batch)
        var collection = ImportSession()
        XCTAssertNil(try collection.receive(first))
        XCTAssertThrowsError(try collection.receive(conflicting))
    }

    func testGenericSessionRejectsInvalidBatchMetadataWithoutChangingState() throws {
        let token = try TokenImport.token(uri: uri)
        var session = ImportSession()
        for (count, index) in [(0, 0), (1, -1), (1, 1), (TokenImport.maximumAccounts + 1, 0)] {
            let batch = TokenImport.Batch(format: .googleMigration, id: 42, count: count, index: index)
            XCTAssertThrowsError(try session.receive(.init(tokens: [token], batch: batch)))
            XCTAssertFalse(session.isPending)
        }
    }

    func testGoogleMalformedWireDataNeverTrapsOrAcceptsTruncatedSecrets() throws {
        let invalid: [[UInt8]] = [
            [0x00], [0x0a, 0xff], [0x0a, 0x05, 0x01], [0x80],
            Array(repeating: 0xff, count: 11), [0x0b],
        ]
        for bytes in invalid {
            XCTAssertThrowsError(try GoogleMigration.parse(encodedURI(Data(bytes))))
        }
        let unsupported = try GoogleMigration.parse(migrationURI(account: googleAccount(algorithm: 4)))
        XCTAssertTrue(unsupported.tokens.isEmpty)
        XCTAssertEqual(unsupported.issues.count, 1)
        // Unknown fixed-width fields must be skipped for forward compatibility.
        let data = Data([0x51] + Array(repeating: UInt8(0), count: 8))
            + field(1, bytes: googleAccount()) + field(2, number: 1)
        XCTAssertEqual(try GoogleMigration.parse(encodedURI(data)).tokens.count, 1)
    }

    // Synthetic wire fixtures, generated here rather than copied from another implementation.
    private func migrationURI(index: UInt64 = 0, count: UInt64 = 1, id: UInt64 = 42,
                              version: UInt64 = 1, account: Data? = nil) throws -> String {
        try encodedURI(field(1, bytes: account ?? googleAccount()) + field(2, number: version)
                   + field(3, number: count) + field(4, number: index) + field(5, number: id))
    }

    private func googleAccount(type: UInt64 = 2, counter: UInt64 = 0, algorithm: UInt64 = 1,
                               digits: UInt64 = 1, name: String = "Example:alex") -> Data {
        field(1, bytes: Data([1, 2, 3, 4, 5])) + field(2, bytes: Data(name.utf8))
            + field(3, bytes: Data("Example".utf8)) + field(4, number: algorithm)
            + field(5, number: digits) + field(6, number: type) + field(7, number: counter)
    }

    private func encodedURI(_ data: Data) throws -> String {
        var url = URLComponents()
        url.scheme = "otpauth-migration"
        url.host = "offline"
        url.queryItems = [URLQueryItem(name: "data", value: data.base64EncodedString())]
        return try XCTUnwrap(url.string)
    }

    private func field(_ id: UInt64, number: UInt64) -> Data { varint(id << 3) + varint(number) }
    private func field(_ id: UInt64, bytes: Data) -> Data { varint(id << 3 | 2) + varint(UInt64(bytes.count)) + bytes }

    private func varint(_ number: UInt64) -> Data {
        var value = number
        var data = Data()
        repeat {
            var byte = UInt8(value & 127)
            value >>= 7
            if value != 0 { byte |= 128 }
            data.append(byte)
        } while value != 0
        return data
    }
}
