//
//  OTPSecret.swift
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

import Base32
import Foundation

enum OTPSecret {
    private static let base32Alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")

    /// Decodes a secret key typed or pasted by the user.
    ///
    /// Websites often show keys in lowercase or in groups separated by spaces or hyphens, so those are accepted.
    /// Any other character outside the Base32 alphabet is rejected: the Base32 decoder silently skips such
    /// characters, so a typo like "0" for "O" would otherwise produce a token that generates wrong codes.
    static func decode(_ text: String) -> Data? {
        let ungrouped = text.filter { !$0.isWhitespace && $0 != "-" }
        // Check for ASCII before uppercasing, so a character like "ı" can't turn into a valid "I".
        guard ungrouped.allSatisfy(\.isASCII) else {
            return nil
        }
        var normalized = ungrouped.uppercased()
        while normalized.hasSuffix("=") {
            normalized.removeLast()
        }
        guard !normalized.isEmpty, normalized.allSatisfy(base32Alphabet.contains),
              let data = MF_Base32Codec.data(fromBase32String: normalized), !data.isEmpty else {
            return nil
        }
        return data
    }
}
