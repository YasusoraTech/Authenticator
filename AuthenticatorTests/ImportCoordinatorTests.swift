//
//  ImportCoordinatorTests.swift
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

@MainActor
final class ImportCoordinatorTests: XCTestCase {
    private let uri = "otpauth://totp/Fixture?secret=JBSWY3DPEHPK3PXP"

    func testReadPreparesReviewWithoutWritingAndSaveKeepsOnlySelection() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try KeychainTokenStore(keychain: .sharedInstance, userDefaults: defaults)
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        let secret = UUID().uuidString.utf8.filter { $0 != 45 }.map { String(alphabet[Int($0 % 32)]) }.joined()
        let first = "otpauth://totp/Fixture?secret=\(secret)"
        defer {
            for record in store.persistentTokens where record.token.generator.secret == OTPSecret.decode(secret) {
                try? Keychain.sharedInstance.delete(record)
            }
        }
        let coordinator = ImportCoordinator(store: store, source: .ente)
        let count = store.persistentTokens.count
        guard case .review(let review) = try read(.text(first + "\n" + first + "&period=60"), using: coordinator) else {
            return XCTFail("Expected review")
        }
        XCTAssertEqual(review.parsed.tokens.count, 2)
        XCTAssertEqual(store.persistentTokens.count, count)
        let summary = try coordinator.save([review.parsed.tokens[1]], unreadable: review.parsed.issues.count)
        XCTAssertEqual(summary.added, 1)
        XCTAssertEqual(store.persistentTokens.count, count + 1)
        XCTAssertEqual(store.persistentTokens.last?.token.generator.factor, .timer(period: 60))
    }

    func testCancelledOrOutdatedInputCannotReachReviewOrSession() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try KeychainTokenStore(keychain: .sharedInstance, userDefaults: defaults)
        let coordinator = ImportCoordinator(store: store, source: .ente)
        let done = expectation(description: "cancelled input")
        var current = true
        coordinator.read(.text(uri), acceptingIf: { current }, completion: { result in
            XCTAssertTrue(Thread.isMainThread)
            guard case .failure(TokenImport.Failure.cancelled) = result else {
                return XCTFail("Outdated input reached review")
            }
            done.fulfill()
        })
        current = false
        wait(for: [done], timeout: 10)
        XCTAssertNil(coordinator.progress)
        XCTAssertFalse(coordinator.isReading)
    }

    func testAReplacementReadWinsOverAnOlderWorkerResult() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try KeychainTokenStore(keychain: .sharedInstance, userDefaults: defaults)
        let coordinator = ImportCoordinator(store: store, source: .ente)
        let older = expectation(description: "older cancelled")
        let latest = expectation(description: "latest reviewed")
        coordinator.read(.text(uri)) { result in
            guard case .failure(TokenImport.Failure.cancelled) = result else {
                return XCTFail("Old result was accepted")
            }
            older.fulfill()
        }
        coordinator.read(.text(uri.replacingOccurrences(of: "Fixture", with: "Latest"))) { result in
            guard case .success(.review(let review)) = result else {
                return XCTFail("Latest result was lost")
            }
            XCTAssertEqual(review.parsed.tokens.first?.name, "Latest")
            latest.fulfill()
        }
        wait(for: [older, latest], timeout: 10)
        XCTAssertFalse(coordinator.isReading)
    }

    func testCancellationStillAllowsAnotherRead() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try KeychainTokenStore(keychain: .sharedInstance, userDefaults: defaults)
        let coordinator = ImportCoordinator(store: store, source: .ente)
        let done = expectation(description: "cancelled")
        coordinator.read(.text(uri)) { result in
            guard case .failure(TokenImport.Failure.cancelled) = result else {
                return XCTFail("Expected cancellation")
            }
            done.fulfill()
        }
        coordinator.cancelReading()
        wait(for: [done], timeout: 10)
        guard case .review = try read(.text(uri), using: coordinator) else {
            return XCTFail("Retry failed")
        }
    }

    func testPasswordRetryUsesTheBytesFromTheFirstReadEvenIfTheFileIsGone() throws {
        // Synthetic 2FAS export (see ImportDecryptionTests). Password: "correct horse ✓".
        let export = Data(#"{"services":[],"schemaVersion":4,"servicesEncrypted":"ylHRzo0pcu29dgMM/DdK+GXdI8s8uo/jOSti752G/6LX4upwV8neWY8eU+H3I3uBU49cuKUX3FiNCh8VWfEKydIzTU6K3xWAGQAkLzLiwUQJwgGCRVHzLyg1EZXXBgfR8+Wy1UpA61Uu+5YnuvCli3TumUQoMZvcVD/0xjSLOEngmBQRvvQ0E1DGIVgfz+KX0p1t0NYBLD7M8H2bSQZjmogDKa6AisLHYOuLAVFZgnSp1yT8NvgYwPM=:5m2jtljmYO4il0a9moHmZosV5CRSh2oiNdmLw+nHGnU=:2vjY61QjBLCxsdG2"}"#.utf8)
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try KeychainTokenStore(keychain: .sharedInstance, userDefaults: defaults)
        let coordinator = ImportCoordinator(store: store, source: .twoFAS)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".2fas")
        try export.write(to: file)
        let request = try passwordRequest(.file(file), using: coordinator)
        XCTAssertEqual(request.failure, .passwordRequired)
        guard case .data(let captured) = request.input else { return XCTFail("Expected the captured bytes") }
        XCTAssertEqual(captured, export)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(try passwordRequest(request.input, password: "wrong", using: coordinator).failure, .wrongPassword)
        guard case .review(let review) = try read(request.input, password: "correct horse ✓", using: coordinator) else {
            return XCTFail("Expected review")
        }
        XCTAssertEqual(review.parsed.tokens.count, 1)
    }

    private func passwordRequest(_ input: ImportInput, password: String? = nil,
                                 using coordinator: ImportCoordinator) throws -> ImportCoordinator.PasswordRequest {
        do {
            _ = try read(input, password: password, using: coordinator)
        } catch let request as ImportCoordinator.PasswordRequest {
            return request
        }
        throw TokenImport.Failure.invalidFile
    }

    private func read(_ input: ImportInput, password: String? = nil, using coordinator: ImportCoordinator) throws -> ImportCoordinator.Outcome {
        let done = expectation(description: "read input")
        var outcome: Result<ImportCoordinator.Outcome, Error>?
        coordinator.read(input, password: password, acceptingIf: { true }) { result in
            XCTAssertTrue(Thread.isMainThread)
            outcome = result
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        return try XCTUnwrap(outcome).get()
    }
}
