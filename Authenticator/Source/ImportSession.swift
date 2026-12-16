//
//  ImportSession.swift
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

/// Collects a complete transfer without touching the UI or storage.
struct ImportSession {
    private var parts: [Int: TokenImport.Parsed] = [:]
    private var batch: TokenImport.Batch?

    var isPending: Bool { !parts.isEmpty }

    var progress: String {
        "\(parts.count) of \(batch?.count ?? 1) QR codes read. Scan or choose the next QR code from this transfer."
    }

    /// Reading several QR codes from one image is a single operation. A bad
    /// code must not leave the collector holding an earlier code from that image.
    mutating func receive(_ input: [TokenImport.Parsed]) throws -> TokenImport.Parsed? {
        guard !input.isEmpty else { throw TokenImport.Failure.noAccounts }
        var updated = self
        var completed: TokenImport.Parsed?
        if input.allSatisfy({ $0.batch == nil }) {
            let combined = Self.combine(input)
            guard combined.tokens.count + combined.issues.count <= TokenImport.maximumAccounts else {
                throw TokenImport.Failure.tooLarge
            }
            completed = try updated.receive(combined)
        } else {
            guard input.allSatisfy({ $0.batch != nil }) else { throw TokenImport.Failure.differentBatch }
            for part in input { completed = try updated.receive(part) }
        }
        self = updated
        return completed
    }

    mutating func receive(_ parsed: TokenImport.Parsed) throws -> TokenImport.Parsed? {
        let accountCount = parsed.tokens.count + parsed.issues.count
        guard accountCount > 0 else { throw TokenImport.Failure.noAccounts }
        guard accountCount <= TokenImport.maximumAccounts else { throw TokenImport.Failure.tooLarge }
        guard let incoming = parsed.batch else {
            guard parts.isEmpty else { throw TokenImport.Failure.differentBatch }
            return parsed
        }
        guard incoming.count >= 1, incoming.count <= TokenImport.maximumAccounts,
              incoming.index >= 0, incoming.index < incoming.count else { throw TokenImport.Failure.invalidFile }
        if let batch {
            guard incoming.format == batch.format && incoming.id == batch.id && incoming.count == batch.count else { throw TokenImport.Failure.differentBatch }
        }
        var updated = parts
        if let previous = updated[incoming.index] {
            guard previous.tokens == parsed.tokens, previous.issues == parsed.issues else { throw TokenImport.Failure.differentBatch }
        }
        updated[incoming.index] = parsed
        guard updated.values.reduce(0, { $0 + $1.tokens.count + $1.issues.count }) <= TokenImport.maximumAccounts else {
            throw TokenImport.Failure.tooLarge
        }
        parts = updated
        batch = incoming
        guard parts.count == incoming.count else {
            return nil
        }
        let ordered = (0..<incoming.count).compactMap { parts[$0] }
        return Self.combine(ordered)
    }

    private static func combine(_ parts: [TokenImport.Parsed]) -> TokenImport.Parsed {
        var combined = TokenImport.Parsed()
        var offset = 0
        for part in parts {
            combined.tokens += part.tokens
            combined.issues += part.issues.map { .init(row: $0.row + offset, reason: $0.reason) }
            offset += part.tokens.count + part.issues.count
        }
        return combined
    }
}
