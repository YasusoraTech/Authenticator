//
//  GoogleMigration.swift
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

/// A bounded protobuf reader for Google Authenticator transfer QR payloads.
/// Wire encoding: https://protobuf.dev/programming-guides/encoding/
enum GoogleMigration {
    static func parse(_ text: String) throws -> TokenImport.Parsed {
        guard let url = URLComponents(string: text), url.scheme?.lowercased() == "otpauth-migration", url.host?.lowercased() == "offline",
              let items = url.queryItems, items.filter({ $0.name == "data" }).count == 1,
              var encoded = items.first(where: { $0.name == "data" })?.value else { throw TokenImport.Failure.invalidFile }
        encoded = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        guard let data = Data(base64Encoded: encoded), data.count <= TokenImport.maximumFileSize else {
            throw TokenImport.Failure.invalidFile
        }
        let fields = try Message(data)
        // The version field (2) is ignored: every account is validated field by field below,
        // so a newer export either parses correctly or reports per-account issues.
        let size = try fields.number(3, default: 1)
        let batchIndex = try fields.number(4, default: 0)
        guard size > 0, size <= 100, batchIndex < size else { throw TokenImport.Failure.invalidFile }
        let batch = TokenImport.Batch(format: .googleMigration, id: try fields.number(5, default: 0), count: Int(size), index: Int(batchIndex))
        let accounts = fields.fields.filter { $0.id == 1 }
        guard !accounts.isEmpty else { throw TokenImport.Failure.noAccounts }
        guard accounts.count <= TokenImport.maximumAccounts else { throw TokenImport.Failure.tooLarge }
        var parsed = TokenImport.Parsed(batch: batch)
        for (index, account) in accounts.enumerated() {
            do {
                guard let bytes = account.bytes else { throw TokenImport.Failure.invalidAccount }
                parsed.tokens.append(try token(Message(bytes)))
            } catch {
                parsed.issues.append(.init(row: index + 1,
                                           reason: (error as? TokenImport.Failure)?.localizedDescription
                                               ?? TokenImport.Failure.invalidAccount.localizedDescription))
            }
        }
        return parsed
    }

    private static func token(_ message: Message) throws -> Token {
        let secret = try message.bytes(1)
        guard !secret.isEmpty else { throw TokenImport.Failure.invalidAccount }
        let algorithm: Generator.Algorithm
        switch try message.number(4, default: 0) {
        case 1:
            algorithm = .sha1
        case 2:
            algorithm = .sha256
        case 3:
            algorithm = .sha512
        default:
            throw TokenImport.Failure.unsupported
        }
        let digits: Int
        switch try message.number(5, default: 0) {
        case 1:
            digits = 6
        case 2:
            digits = 8
        default:
            throw TokenImport.Failure.unsupported
        }
        let factor: Generator.Factor
        switch try message.number(6, default: 0) {
        case 1:
            let counter = try message.number(7, default: 0)
            guard counter < UInt64.max else { throw TokenImport.Failure.invalidAccount }
            factor = .counter(counter)
        case 2:
            factor = .timer(period: 30)
        default:
            throw TokenImport.Failure.unsupported
        }
        let issuer = try message.string(3)
        var name = try message.string(2)
        if !issuer.isEmpty && name.hasPrefix(issuer + ":") {
            name = String(name.dropFirst(issuer.count + 1)).trimmingCharacters(in: .whitespaces)
        }
        return Token(name: name, issuer: issuer,
                     generator: try Generator(factor: factor, secret: secret, algorithm: algorithm, digits: digits))
    }

    private struct Field {
        let id: UInt64
        var number: UInt64?
        var bytes: Data?
    }

    private struct Message {
        let fields: [Field]

        init(_ data: Data) throws {
            let bytes = Array(data)
            var cursor = 0
            var decoded: [Field] = []
            func varint() throws -> UInt64 {
                var result: UInt64 = 0
                for shift in stride(from: 0, through: 63, by: 7) {
                    guard cursor < bytes.count else { throw TokenImport.Failure.invalidFile }
                    let byte = bytes[cursor]
                    cursor += 1
                    guard shift != 63 || byte <= 1 else { throw TokenImport.Failure.invalidFile }
                    result |= UInt64(byte & 0x7f) << shift
                    if byte & 0x80 == 0 {
                        return result
                    }
                }
                throw TokenImport.Failure.invalidFile
            }
            while cursor < bytes.count {
                let key = try varint()
                let id = key >> 3
                guard id > 0, id <= 0x1fffffff, decoded.count < 10_000 else { throw TokenImport.Failure.invalidFile }
                switch key & 7 {
                case 0:
                    decoded.append(Field(id: id, number: try varint()))
                case 1, 5:
                    let length = key & 7 == 1 ? 8 : 4
                    guard length <= bytes.count - cursor else { throw TokenImport.Failure.invalidFile }
                    cursor += length
                    decoded.append(Field(id: id))
                case 2:
                    let length = try varint()
                    guard length <= UInt64(bytes.count - cursor) else { throw TokenImport.Failure.invalidFile }
                    let end = cursor + Int(length)
                    decoded.append(Field(id: id, bytes: Data(bytes[cursor..<end])))
                    cursor = end
                default:
                    throw TokenImport.Failure.invalidFile
                }
            }
            fields = decoded
        }

        func number(_ id: UInt64, default defaultValue: UInt64) throws -> UInt64 {
            let matches = fields.filter { $0.id == id }
            guard !matches.isEmpty else {
                return defaultValue
            }
            guard matches.count == 1, let number = matches[0].number else { throw TokenImport.Failure.invalidFile }
            return number
        }

        func bytes(_ id: UInt64) throws -> Data {
            let matches = fields.filter { $0.id == id }
            guard matches.count == 1, let bytes = matches[0].bytes else { throw TokenImport.Failure.invalidFile }
            return bytes
        }

        func string(_ id: UInt64) throws -> String {
            guard fields.contains(where: { $0.id == id }) else {
                return ""
            }
            // Only names use this; invalid UTF-8 is shown with replacement characters.
            return String(decoding: try bytes(id), as: UTF8.self)
        }
    }
}
