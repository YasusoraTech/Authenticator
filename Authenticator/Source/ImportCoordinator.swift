//
//  ImportCoordinator.swift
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

/// Owns import processing and persistence. All mutable state is used on the main queue;
/// format parsing and image decoding run on a worker queue.
@MainActor
final class ImportCoordinator {
    enum Outcome {
        case waiting(String)
        case review(ImportReview)
    }

    /// The export needs a password. `input` holds the bytes already read, so the retry
    /// decrypts the same export rather than reopening the file.
    struct PasswordRequest: Error {
        let input: ImportInput
        let failure: TokenImport.Failure
    }

    let source: TokenImport.Source?
    private let store: TokenStore
    private let registry: ImportParserRegistry
    private var session = ImportSession()
    private var readID: UUID?

    var isReading: Bool { readID != nil }
    var progress: String? { session.isPending ? session.progress : nil }

    init(store: TokenStore, source: TokenImport.Source?) {
        self.store = store
        self.source = source
        registry = ImportParserRegistry(preferring: source?.definition.formats ?? [])
    }

    func selecting(_ source: TokenImport.Source) -> ImportCoordinator {
        ImportCoordinator(store: store, source: source)
    }

    func read(_ input: ImportInput, completion: @escaping (Result<Outcome, Error>) -> Void) {
        read(input, acceptingIf: { true }, completion: completion)
    }

    func read(_ input: ImportInput, password: String? = nil, acceptingIf isCurrent: @escaping () -> Bool,
              completion: @escaping (Result<Outcome, Error>) -> Void) {
        let id = UUID()
        readID = id
        let selectedParsers = registry
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { () throws -> [TokenImport.Parsed] in
                let captured = try ImportInputReader.captured(input)
                do {
                    return try ImportInputReader.read(captured, registry: selectedParsers, password: password)
                } catch let failure as TokenImport.Failure where failure == .passwordRequired || failure == .wrongPassword {
                    throw PasswordRequest(input: captured, failure: failure)
                }
            }
            DispatchQueue.main.async {
                guard let self, self.readID == id else {
                    completion(.failure(TokenImport.Failure.cancelled))
                    return
                }
                self.readID = nil
                guard isCurrent() else {
                    completion(.failure(TokenImport.Failure.cancelled))
                    return
                }
                completion(result.flatMap { parts in Result { try self.receive(parts) } })
            }
        }
    }

    func cancelReading() {
        readID = nil
    }

    func save(_ tokens: [Token], unreadable: Int) throws -> ImportSummary {
        let backup = TokenBackup(tags: [], filters: [], entries: tokens.map { .init(token: $0, tagIDs: []) })
        let summary = try store.restore(backup)
        return ImportSummary(added: summary.accounts, unreadable: unreadable)
    }

    private func receive(_ parts: [TokenImport.Parsed]) throws -> Outcome {
        guard let parsed = try session.receive(parts) else {
            return .waiting(session.progress)
        }
        guard parsed.tokens.count + parsed.issues.count <= TokenImport.maximumAccounts else { throw TokenImport.Failure.tooLarge }
        session = ImportSession()
        return .review(ImportReview(parsed: parsed, existing: store.persistentTokens.map(\.token)))
    }
}
