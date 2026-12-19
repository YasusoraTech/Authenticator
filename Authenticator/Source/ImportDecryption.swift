//
//  ImportDecryption.swift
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

import CommonCrypto
import CryptoKit
import Foundation

/// Opens password-protected 2FAS and Aegis exports in memory. Nothing decrypted here is
/// written to disk, and the password is not kept after the call returns.
enum ImportDecryption {
    /// Aegis uses 32 MiB by default. Anything far beyond that could exhaust memory.
    static let maximumScryptMemory = 64 * 1_024 * 1_024
    /// Aegis vaults normally have one password slot. A crafted vault with many slots
    /// could otherwise force one expensive derivation per slot.
    static let maximumAegisPasswordSlots = 8
    /// Total scrypt work (N × r × p) across all slots: four Aegis-default derivations.
    static let maximumAegisScryptWork = 4 * 32_768 * 8
    private static let tagSize = 16
    /// 2FAS uses 256-byte salts. PBKDF2 hashes the salt only once for a 32-byte key, so
    /// this limit just keeps a crafted value small.
    static let maximumTwoFASSaltSize = 1_024
    /// Aegis uses 32-byte salts. scrypt hashes the salt once per output block, so a huge
    /// salt from a crafted file would be expensive.
    static let maximumAegisSaltSize = 64

    // MARK: 2FAS

    /// `servicesEncrypted` is "ciphertext+tag:salt:nonce", each part Base64. The key is
    /// PBKDF2-HMAC-SHA256 with 10,000 rounds; the cipher is AES-256-GCM. `reference` has
    /// the same layout and lets a damaged file be told apart from a wrong password.
    static func twoFASServices(_ encrypted: String, reference: String? = nil, password: String) throws -> [TokenImport.Object] {
        let services = try twoFASPayload(encrypted)
        let passwordBytes = Data(password.utf8)
        let key = try pbkdf2SHA256(passwordBytes, salt: services.salt, rounds: 10_000, length: 32)
        let plaintext: Data
        do {
            plaintext = try open(key: key, nonce: services.nonce, ciphertext: services.ciphertext, tag: services.tag)
        } catch {
            throw twoFASPasswordWorks(reference, key: key, salt: services.salt, password: passwordBytes)
                ? TokenImport.Failure.invalidFile : TokenImport.Failure.wrongPassword
        }
        guard let objects = (try? JSONSerialization.jsonObject(with: plaintext)) as? [TokenImport.Object] else {
            throw TokenImport.Failure.invalidFile
        }
        return objects
    }

    private struct TwoFASPayload {
        let ciphertext: Data, tag: Data, salt: Data, nonce: Data
    }

    private static func twoFASPayload(_ value: String) throws -> TwoFASPayload {
        // Split at most three times so a malformed value with many colons stays cheap.
        let parts = value.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
        guard parts.count == 3, let combined = Data(base64Encoded: String(parts[0])),
              let salt = Data(base64Encoded: String(parts[1])), let nonce = Data(base64Encoded: String(parts[2])),
              combined.count >= tagSize, (1...maximumTwoFASSaltSize).contains(salt.count), nonce.count == 12 else {
            throw TokenImport.Failure.invalidFile
        }
        return TwoFASPayload(ciphertext: combined.dropLast(tagSize), tag: combined.suffix(tagSize), salt: salt, nonce: nonce)
    }

    /// Whether the password opens 2FAS's `reference`. Without a usable reference the
    /// failure is treated as a wrong password, so the user can try again.
    private static func twoFASPasswordWorks(_ reference: String?, key: Data, salt: Data, password: Data) -> Bool {
        guard let reference, let payload = try? twoFASPayload(reference) else { return false }
        let referenceKey = payload.salt == salt ? key : (try? pbkdf2SHA256(password, salt: payload.salt, rounds: 10_000, length: 32))
        guard let referenceKey else { return false }
        return (try? open(key: referenceKey, nonce: payload.nonce, ciphertext: payload.ciphertext, tag: payload.tag)) != nil
    }

    // MARK: Aegis

    /// Whether an encrypted Aegis vault can be opened with a password. Vaults protected
    /// only by biometrics can't be opened outside Aegis.
    static func aegisHasPasswordSlot(_ root: TokenImport.Object) -> Bool {
        !aegisPasswordSlots(root).isEmpty
    }

    /// Each password slot holds the master key, encrypted with AES-256-GCM under a key
    /// derived by scrypt. The master key decrypts `db` (Base64) with AES-256-GCM, using
    /// the nonce and tag in `header.params`. Nonces, tags, keys and salts are hex.
    static func aegisDatabase(_ root: TokenImport.Object, password: String) throws -> TokenImport.Object {
        guard let header = root["header"] as? TokenImport.Object, let params = header["params"] as? TokenImport.Object,
              let nonce = hex(params["nonce"]), let tag = hex(params["tag"]), nonce.count == 12, tag.count == tagSize,
              let db = root["db"] as? String, let ciphertext = Data(base64Encoded: db) else { throw TokenImport.Failure.invalidFile }
        let passwordBytes = Data(password.utf8)
        var triedSlot = false
        var work = 0
        for slot in aegisPasswordSlots(root).prefix(maximumAegisPasswordSlots) {
            // Skip slots that could never open: wrong sizes or unsupported scrypt settings.
            // These don't count as tried, so a vault with only such slots is "unreadable",
            // not "wrong password", and they don't use up the work budget.
            guard let salt = hex(slot["salt"], maximumBytes: maximumAegisSaltSize), !salt.isEmpty, let wrappedKey = hex(slot["key"]), wrappedKey.count == 32,
                  let keyParams = slot["key_params"] as? TokenImport.Object,
                  let keyNonce = hex(keyParams["nonce"]), let keyTag = hex(keyParams["tag"]),
                  keyNonce.count == 12, keyTag.count == tagSize,
                  let n = slot["n"] as? Int, let r = slot["r"] as? Int, let p = slot["p"] as? Int,
                  scryptParametersAreSupported(n: n, r: r, p: p),
                  work + n * r * p <= maximumAegisScryptWork else { continue }
            work += n * r * p
            let derived = try scrypt(passwordBytes, salt: salt, n: n, r: r, p: p, length: 32)
            triedSlot = true
            guard let masterKey = try? open(key: derived, nonce: keyNonce, ciphertext: wrappedKey, tag: keyTag) else { continue }
            // The password was right, so a failure from here on means the file is damaged.
            guard let plaintext = try? open(key: masterKey, nonce: nonce, ciphertext: ciphertext, tag: tag),
                  let database = (try? JSONSerialization.jsonObject(with: plaintext)) as? TokenImport.Object else {
                throw TokenImport.Failure.invalidFile
            }
            return database
        }
        throw triedSlot ? TokenImport.Failure.wrongPassword : TokenImport.Failure.invalidFile
    }

    private static func aegisPasswordSlots(_ root: TokenImport.Object) -> [TokenImport.Object] {
        let header = root["header"] as? TokenImport.Object
        let slots = header?["slots"] as? [TokenImport.Object] ?? []
        return slots.filter { ($0["type"] as? Int) == 1 }
    }

    /// Decodes hex byte by byte; anything other than 0-9, a-f or A-F is rejected.
    static func hex(_ value: Any?, maximumBytes: Int = .max) -> Data? {
        guard let text = value as? String else { return nil }
        let digits = Array(text.utf8)
        guard digits.count % 2 == 0, digits.count / 2 <= maximumBytes else { return nil }
        func nibble(_ digit: UInt8) -> UInt8? {
            switch digit {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): return digit - UInt8(ascii: "0")
            case UInt8(ascii: "a")...UInt8(ascii: "f"): return digit - UInt8(ascii: "a") + 10
            case UInt8(ascii: "A")...UInt8(ascii: "F"): return digit - UInt8(ascii: "A") + 10
            default: return nil
            }
        }
        var data = Data(capacity: digits.count / 2)
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let high = nibble(digits[index]), let low = nibble(digits[index + 1]) else { return nil }
            data.append(high << 4 | low)
        }
        return data
    }

    // MARK: Primitives

    static func open(key: Data, nonce: Data, ciphertext: Data, tag: Data) throws -> Data {
        let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce), ciphertext: ciphertext, tag: tag)
        return try AES.GCM.open(box, using: SymmetricKey(data: key))
    }

    static func pbkdf2SHA256(_ password: Data, salt: Data, rounds: UInt32, length: Int) throws -> Data {
        // CommonCrypto needs valid pointers even for empty inputs.
        let passwordBytes = [UInt8](password) + [0]
        let saltBytes = [UInt8](salt) + [0]
        var key = [UInt8](repeating: 0, count: length)
        let status = passwordBytes.withUnsafeBufferPointer { passwordBuffer in
            saltBytes.withUnsafeBufferPointer { saltBuffer in
                key.withUnsafeMutableBufferPointer { keyBuffer in
                    passwordBuffer.baseAddress!.withMemoryRebound(to: CChar.self, capacity: passwordBuffer.count) { passwordPointer in
                        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), passwordPointer, password.count,
                                             saltBuffer.baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                             rounds, keyBuffer.baseAddress, length)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw TokenImport.Failure.invalidFile }
        return Data(key)
    }

    /// scrypt, RFC 7914. Parameters come from the file, so they are bounded first.
    static func scryptParametersAreSupported(n: Int, r: Int, p: Int) -> Bool {
        n > 1 && n & (n - 1) == 0 && (1...32).contains(r) && (1...16).contains(p)
            && n <= maximumScryptMemory / (128 * r) && n * r * p <= 1 << 22
    }

    static func scrypt(_ password: Data, salt: Data, n: Int, r: Int, p: Int, length: Int) throws -> Data {
        guard scryptParametersAreSupported(n: n, r: r, p: p), (1...1_024).contains(length) else { throw TokenImport.Failure.invalidFile }
        let blockWords = 32 * r
        let initial = try pbkdf2SHA256(password, salt: salt, rounds: 1, length: p * 128 * r)
        var words = [UInt32](repeating: 0, count: p * blockWords)
        initial.withUnsafeBytes { bytes in
            for index in words.indices { words[index] = bytes.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self).littleEndian }
        }
        let table = UnsafeMutablePointer<UInt32>.allocate(capacity: n * blockWords)
        let x = UnsafeMutablePointer<UInt32>.allocate(capacity: blockWords)
        let y = UnsafeMutablePointer<UInt32>.allocate(capacity: blockWords)
        defer {
            table.update(repeating: 0, count: n * blockWords)
            x.update(repeating: 0, count: blockWords)
            table.deallocate()
            x.deallocate()
            y.deallocate()
        }
        words.withUnsafeMutableBufferPointer { buffer in
            for block in 0..<p {
                romix(buffer.baseAddress! + block * blockWords, n: n, r: r, table: table, x: x, y: y)
            }
        }
        var mixed = Data(count: words.count * 4)
        mixed.withUnsafeMutableBytes { bytes in
            for (index, word) in words.enumerated() { bytes.storeBytes(of: word.littleEndian, toByteOffset: index * 4, as: UInt32.self) }
        }
        return try pbkdf2SHA256(password, salt: mixed, rounds: 1, length: length)
    }

    private static func romix(_ block: UnsafeMutablePointer<UInt32>, n: Int, r: Int,
                              table: UnsafeMutablePointer<UInt32>, x: UnsafeMutablePointer<UInt32>, y: UnsafeMutablePointer<UInt32>) {
        let blockWords = 32 * r
        x.update(from: block, count: blockWords)
        for i in 0..<n {
            (table + i * blockWords).update(from: x, count: blockWords)
            blockMix(x, r: r, output: y)
        }
        for _ in 0..<n {
            let j = Int(x[(2 * r - 1) * 16]) & (n - 1)
            let row = table + j * blockWords
            for k in 0..<blockWords { x[k] ^= row[k] }
            blockMix(x, r: r, output: y)
        }
        block.update(from: x, count: blockWords)
    }

    /// Mixes `block` in place, using `output` as scratch space.
    private static func blockMix(_ block: UnsafeMutablePointer<UInt32>, r: Int, output: UnsafeMutablePointer<UInt32>) {
        var state = [UInt32](repeating: 0, count: 16)
        for k in 0..<16 { state[k] = block[(2 * r - 1) * 16 + k] }
        for i in 0..<(2 * r) {
            for k in 0..<16 { state[k] ^= block[i * 16 + k] }
            salsa20_8(&state)
            // Even blocks go to the first half of the output, odd blocks to the second.
            let destination = output + ((i / 2) + (i % 2) * r) * 16
            for k in 0..<16 { destination[k] = state[k] }
        }
        block.update(from: output, count: 32 * r)
    }

    private static func salsa20_8(_ b: inout [UInt32]) {
        var x0 = b[0], x1 = b[1], x2 = b[2], x3 = b[3], x4 = b[4], x5 = b[5], x6 = b[6], x7 = b[7]
        var x8 = b[8], x9 = b[9], x10 = b[10], x11 = b[11], x12 = b[12], x13 = b[13], x14 = b[14], x15 = b[15]
        func rotate(_ value: UInt32, _ count: UInt32) -> UInt32 { (value << count) | (value >> (32 - count)) }
        for _ in 0..<4 {
            x4 ^= rotate(x0 &+ x12, 7); x8 ^= rotate(x4 &+ x0, 9); x12 ^= rotate(x8 &+ x4, 13); x0 ^= rotate(x12 &+ x8, 18)
            x9 ^= rotate(x5 &+ x1, 7); x13 ^= rotate(x9 &+ x5, 9); x1 ^= rotate(x13 &+ x9, 13); x5 ^= rotate(x1 &+ x13, 18)
            x14 ^= rotate(x10 &+ x6, 7); x2 ^= rotate(x14 &+ x10, 9); x6 ^= rotate(x2 &+ x14, 13); x10 ^= rotate(x6 &+ x2, 18)
            x3 ^= rotate(x15 &+ x11, 7); x7 ^= rotate(x3 &+ x15, 9); x11 ^= rotate(x7 &+ x3, 13); x15 ^= rotate(x11 &+ x7, 18)
            x1 ^= rotate(x0 &+ x3, 7); x2 ^= rotate(x1 &+ x0, 9); x3 ^= rotate(x2 &+ x1, 13); x0 ^= rotate(x3 &+ x2, 18)
            x6 ^= rotate(x5 &+ x4, 7); x7 ^= rotate(x6 &+ x5, 9); x4 ^= rotate(x7 &+ x6, 13); x5 ^= rotate(x4 &+ x7, 18)
            x11 ^= rotate(x10 &+ x9, 7); x8 ^= rotate(x11 &+ x10, 9); x9 ^= rotate(x8 &+ x11, 13); x10 ^= rotate(x9 &+ x8, 18)
            x12 ^= rotate(x15 &+ x14, 7); x13 ^= rotate(x12 &+ x15, 9); x14 ^= rotate(x13 &+ x12, 13); x15 ^= rotate(x14 &+ x13, 18)
        }
        b[0] &+= x0; b[1] &+= x1; b[2] &+= x2; b[3] &+= x3; b[4] &+= x4; b[5] &+= x5; b[6] &+= x6; b[7] &+= x7
        b[8] &+= x8; b[9] &+= x9; b[10] &+= x10; b[11] &+= x11; b[12] &+= x12; b[13] &+= x13; b[14] &+= x14; b[15] &+= x15
    }
}
