//
//  TokenEntryFormSecretTests.swift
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
@testable import Authenticator

class TokenEntryFormSecretTests: XCTestCase {
    func testDecodesFormattedSecrets() {
        let expected = Data("Hello!".utf8)
        XCTAssertEqual(TokenEntryForm.decodeSecret("JBSWY3DPEE"), expected)
        XCTAssertEqual(TokenEntryForm.decodeSecret("jbswy3dpee"), expected)
        XCTAssertEqual(TokenEntryForm.decodeSecret("jbsw y3dp ee"), expected)
        XCTAssertEqual(TokenEntryForm.decodeSecret("JBSW-Y3DP-EE"), expected)
        XCTAssertEqual(TokenEntryForm.decodeSecret(" JBSWY3DPEE====== \n"), expected)
    }

    func testRejectsCharactersOutsideTheBase32Alphabet() {
        // The Base32 decoder would silently skip these characters and return the wrong secret.
        XCTAssertNil(TokenEntryForm.decodeSecret("JBSWY3DPEE0"))
        XCTAssertNil(TokenEntryForm.decodeSecret("JBSWY3DPEE1"))
        XCTAssertNil(TokenEntryForm.decodeSecret("JBSWY3DP.EE"))
        XCTAssertNil(TokenEntryForm.decodeSecret("JBSW=Y3DPEE"))
        XCTAssertNil(TokenEntryForm.decodeSecret("JBSWY3DPEEı"))
        XCTAssertNil(TokenEntryForm.decodeSecret(""))
        XCTAssertNil(TokenEntryForm.decodeSecret(" - "))
        XCTAssertNil(TokenEntryForm.decodeSecret("===="))
    }

    func testSubmitRejectsInvalidSecret() {
        var form = TokenEntryForm(scannedToken: nil)
        _ = form.update(with: .issuer("Issuer"))
        _ = form.update(with: .secret("JBSWY3DPEE0"))
        guard case .showErrorMessage(let message)? = form.update(with: .submit) else {
            return XCTFail("Expected an error for an invalid secret")
        }
        XCTAssertEqual(message, "The secret key is invalid.")

        _ = form.update(with: .secret("jbsw y3dp ee"))
        guard case .saveNewToken(let token, _)? = form.update(with: .submit) else {
            return XCTFail("Expected a new token for a valid secret")
        }
        XCTAssertEqual(token.generator.secret, Data("Hello!".utf8))
    }
}
