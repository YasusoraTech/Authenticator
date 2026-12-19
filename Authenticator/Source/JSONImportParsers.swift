//
//  JSONImportParsers.swift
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

struct TwoFASImportParser: TokenImportParser {
    let format = ImportFormat.twoFAS

    func matches(_ document: ImportDocument) -> Bool {
        document.object?["services"] != nil || document.object?["servicesEncrypted"] != nil
    }

    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed {
        guard let root = document.object else { throw TokenImport.Failure.invalidFile }
        let services: [TokenImport.Object]
        if let encrypted = root["servicesEncrypted"] as? String {
            guard let password = document.password else { throw TokenImport.Failure.passwordRequired }
            services = try ImportDecryption.twoFASServices(encrypted, reference: root["reference"] as? String, password: password)
        } else {
            guard let plain = root["services"] as? [TokenImport.Object] else { throw TokenImport.Failure.invalidFile }
            services = plain
        }
        return try TokenImport.readRows(services) { entry in
            guard let otp = entry["otp"] as? TokenImport.Object else { throw TokenImport.Failure.invalidAccount }
            let type = try TokenImport.setting(otp, "tokenType", default: "TOTP")
            return try ImportTokenParameters(name: TokenImport.string(otp, "account") ?? TokenImport.string(otp, "label") ?? "",
                                             issuer: TokenImport.string(otp, "issuer") ?? TokenImport.string(entry, "name") ?? "",
                                             secret: TokenImport.requiredString(entry, "secret"), type: type,
                                             algorithm: TokenImport.setting(otp, "algorithm", default: "SHA1"), digits: TokenImport.integer(otp, "digits", default: 6),
                                             period: type.lowercased() == "totp" ? TokenImport.integer(otp, "period", default: 30) : 30,
                                             counter: type.lowercased() == "hotp" ? TokenImport.counter(otp, "counter") : 0).token()
        }
    }
}

struct AegisImportParser: TokenImportParser {
    let format = ImportFormat.aegis

    func matches(_ document: ImportDocument) -> Bool { document.object?["db"] != nil }

    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed {
        guard let root = document.object else { throw TokenImport.Failure.invalidFile }
        let database: TokenImport.Object
        if root["db"] is String {
            guard ImportDecryption.aegisHasPasswordSlot(root) else { throw TokenImport.Failure.encrypted }
            guard let password = document.password else { throw TokenImport.Failure.passwordRequired }
            database = try ImportDecryption.aegisDatabase(root, password: password)
        } else {
            guard let plain = root["db"] as? TokenImport.Object else { throw TokenImport.Failure.invalidFile }
            database = plain
        }
        guard let entries = database["entries"] as? [TokenImport.Object] else { throw TokenImport.Failure.invalidFile }
        return try TokenImport.readRows(entries) { entry in
            guard let info = entry["info"] as? TokenImport.Object else { throw TokenImport.Failure.invalidAccount }
            let type = try TokenImport.requiredString(entry, "type")
            return try ImportTokenParameters(name: TokenImport.string(entry, "name") ?? "", issuer: TokenImport.string(entry, "issuer") ?? "",
                                             secret: TokenImport.requiredString(info, "secret"), type: type,
                                             algorithm: TokenImport.setting(info, "algo", default: "SHA1"), digits: TokenImport.integer(info, "digits", default: 6),
                                             period: type.lowercased() == "totp" ? TokenImport.integer(info, "period", default: 30) : 30,
                                             counter: type.lowercased() == "hotp" ? TokenImport.counter(info, "counter") : 0).token()
        }
    }
}

struct BitwardenJSONImportParser: TokenImportParser {
    let format = ImportFormat.bitwardenJSON

    func matches(_ document: ImportDocument) -> Bool {
        document.object?["items"] != nil || document.object?["encrypted"] as? Bool == true
    }

    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed {
        guard let root = document.object else { throw TokenImport.Failure.invalidFile }
        if root["encrypted"] as? Bool == true { throw TokenImport.Failure.encrypted }
        guard let items = root["items"] as? [TokenImport.Object] else { throw TokenImport.Failure.invalidFile }
        return try TokenImport.readRows(items) { entry in
            guard let login = entry["login"] as? TokenImport.Object,
                  let rawSecret = login["totp"], !(rawSecret is NSNull), TokenImport.string(login, "totp")?.isEmpty != true else { return nil }
            let secret = try TokenImport.requiredString(login, "totp")
            let name = TokenImport.string(login, "username") ?? ""
            let issuer = TokenImport.string(entry, "name") ?? ""
            if secret.lowercased().hasPrefix("otpauth:") {
                return try TokenImport.token(uri: secret, fallbackName: name, fallbackIssuer: issuer)
            }
            return try ImportTokenParameters(name: name, issuer: issuer, secret: secret, type: "TOTP", algorithm: "SHA1", digits: 6, period: 30, counter: 0).token()
        }
    }
}

struct LastPassImportParser: TokenImportParser {
    let format = ImportFormat.lastPass

    func matches(_ document: ImportDocument) -> Bool { document.object?["accounts"] != nil }

    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed {
        guard let accounts = document.object?["accounts"] as? [TokenImport.Object] else { throw TokenImport.Failure.invalidFile }
        return try TokenImport.readRows(accounts) { entry in
            try ImportTokenParameters(name: TokenImport.string(entry, "userName") ?? "", issuer: TokenImport.string(entry, "issuer") ?? "",
                                      secret: TokenImport.requiredString(entry, "secret"), type: "TOTP", algorithm: TokenImport.setting(entry, "algorithm", default: "SHA1"),
                                      digits: TokenImport.integer(entry, "digits", default: 6), period: TokenImport.integer(entry, "timeStep", default: 30), counter: 0).token()
        }
    }
}

struct ProtonImportParser: TokenImportParser {
    let format = ImportFormat.proton

    func matches(_ document: ImportDocument) -> Bool {
        document.array != nil || document.object?["entries"] != nil ||
            (document.object?["salt"] != nil && document.object?["content"] != nil)
    }

    func parse(_ document: ImportDocument) throws -> TokenImport.Parsed {
        if document.object?["salt"] != nil && document.object?["content"] is String { throw TokenImport.Failure.encrypted }
        guard let entries = document.array ?? document.object?["entries"] as? [TokenImport.Object] else { throw TokenImport.Failure.invalidFile }
        return try TokenImport.readRows(entries) { entry in
            let content = entry["content"] as? TokenImport.Object ?? entry
            return try TokenImport.token(uri: TokenImport.requiredString(content, "uri"),
                                         fallbackName: TokenImport.string(content, "name") ?? "", fallbackIssuer: "")
        }
    }
}
