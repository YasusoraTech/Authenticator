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

    private func read(_ input: ImportInput, using coordinator: ImportCoordinator) throws -> ImportCoordinator.Outcome {
        let done = expectation(description: "read input")
        var outcome: Result<ImportCoordinator.Outcome, Error>?
        coordinator.read(input) { result in
            XCTAssertTrue(Thread.isMainThread)
            outcome = result
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        return try XCTUnwrap(outcome).get()
    }
}
