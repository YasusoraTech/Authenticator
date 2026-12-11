//
//  Demo.swift
//  Authenticator
//
//  Copyright (c) 2016-2023 Authenticator authors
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
import Foundation
import UIKit

extension CommandLine {
    static var isDemo: Bool {
#if DEBUG
        return arguments.contains("--demo")
            || UserDefaults.standard.bool(forKey: "FASTLANE_SNAPSHOT")
#else
        return false
#endif
    }

    /// Shows the app in dark mode for the App Store screenshot test. Debug builds only.
    static var isScreenshotDark: Bool {
#if DEBUG
        return isDemo && arguments.contains("-screenshotDark")
#else
        return false
#endif
    }
}

final class DemoTokenStore: TokenStore {
    private(set) var library = TokenLibrary()
#if DEBUG
    private(set) var persistentTokens = (demoTokens + extraDemoTokens).map(PersistentToken.init(demoToken:))

    /// Launch with `--demo --demo-many` to get a list long enough to scroll. Not used for screenshots.
    private static var extraDemoTokens: [Token] {
        guard CommandLine.arguments.contains("--demo-many") else { return [] }
        let issuers = ["Amazon", "Apple", "Atlassian", "AWS", "Bitwarden", "Cloudflare", "Coinbase", "Discord",
                       "DigitalOcean", "Figma", "GitLab", "Heroku", "Linear", "Microsoft", "Notion", "PayPal",
                       "Reddit", "Slack", "Stripe", "Twitch"]
        return issuers.enumerated().map { index, issuer in
            Token(name: "john.appleseed", issuer: issuer, factor: .timer(period: 30), secret: Data("\(issuer)\(index)".utf8))
        }
    }
#else
    let persistentTokens: [PersistentToken] = []
#endif

    private static let demoTokens = [
        Token(
            name: "john.appleseed@gmail.com",
            issuer: "Google",
            factor: .timer(period: 10)
        ),
        Token(
            name: "johnappleseed",
            issuer: "GitHub",
            factor: .timer(period: 20)
        ),
        Token(
            issuer: "Dropbox",
            factor: .timer(period: 30)
        ),
        Token(
            name: "john@appleseed.com",
            factor: .counter(0)
        ),
        Token(
            name: "johnny.apple",
            issuer: "Facebook",
            factor: .timer(period: 40)
        ),
    ]

    init() {
#if DEBUG
        let personal = TokenTag(id: UUID(), name: "Personal", color: "indigo")
        let studio = TokenTag(id: UUID(), name: "Studio", color: "orange")
        let old = TokenTag(id: UUID(), name: "Old", color: "slate")
        library.tags = [personal, studio, old]
        for (token, tags) in zip(persistentTokens, [
            [personal.id], [personal.id, studio.id], [studio.id], [old.id], [personal.id]
        ]) {
            library.setTags(Set(tags), for: token.identifier)
        }
        try? library.saveFilter(name: "Current", expression: "!Old", id: nil)
        try? library.saveFilter(name: "Shared accounts", expression: "Personal & Studio", id: nil)
#endif
    }

    private struct Error: LocalizedError {
        var errorDescription: String? { "The demo doesn’t save changes." }
    }

    func addToken(_ token: Token, tags: TokenTagDraft) throws {
#if DEBUG
        let persistentToken = PersistentToken(demoToken: token)
        var updated = library
        let tagIDs = try updated.resolveTags(tags)
        updated.setTags(tagIDs, for: persistentToken.identifier)
        persistentTokens.append(persistentToken)
        library = updated
#else
        throw Error()
#endif
    }

    func saveToken(_ token: Token, toPersistentToken persistentToken: PersistentToken, tags: TokenTagDraft?) throws {
#if DEBUG
        guard let index = persistentTokens.firstIndex(where: { $0.identifier == persistentToken.identifier }) else { throw Error() }
        var updated = library
        if let tags {
            let tagIDs = try updated.resolveTags(tags)
            updated.setTags(tagIDs, for: persistentToken.identifier)
        }
        persistentTokens[index] = PersistentToken(token: token, identifier: persistentToken.identifier)
        library = updated
#else
        throw Error()
#endif
    }

    func updatePersistentToken(_ persistentToken: PersistentToken) throws {
#if DEBUG
        guard let index = persistentTokens.firstIndex(where: { $0.identifier == persistentToken.identifier }) else {
            throw Error()
        }
        let current = persistentTokens[index]
        persistentTokens[index] = PersistentToken(token: current.token.updatedToken(), identifier: current.identifier)
#else
        throw Error()
#endif
    }

    func moveTokenFromIndex(_ origin: Int, toIndex destination: Int) throws {
#if DEBUG
        let persistentToken = persistentTokens.remove(at: origin)
        persistentTokens.insert(persistentToken, at: destination)
#else
        throw Error()
#endif
    }

    func deletePersistentToken(_ persistentToken: PersistentToken) throws {
        throw Error()
    }

    func saveLibrary(_ library: TokenLibrary) {
        self.library = library
    }

    func restore(_ backup: TokenBackup) throws -> RestoreSummary {
        throw Error()
    }
}

private extension Token {
    init(name: String = "", issuer: String = "", factor: Generator.Factor, secret: Data = Data()) {
        // swiftlint:disable:next force_try
        let generator = try! Generator(factor: factor, secret: secret, algorithm: .sha1, digits: 6)
        self.init(name: name, issuer: issuer, generator: generator)
    }
}

#if DEBUG
@testable import OneTimePassword

private extension PersistentToken {
    init(demoToken: Token) {
        // swiftlint:disable:next force_unwrapping
        let identifier = UUID().uuidString.data(using: String.Encoding.utf8)!

        self.init(token: demoToken, identifier: identifier)
    }
}

#endif

extension TokenEntryForm {
    static let demoForm: TokenEntryForm = {
        // Construct a pre-filled demo form.
        var form = TokenEntryForm(scannedToken: nil)
        _ = form.update(with: .issuer("Google"))
        _ = form.update(with: .name("john.appleseed@gmail.com"))
        _ = form.update(with: .secret("JBSWY3DPEHPK3PXP"))
        if UIScreen.main.bounds.height > 550 {
            // Expand the advanced options for iPhone 5 and later, but not for the earlier 3.5-inch screens.
            _ = form.update(with: .showAdvancedOptions)
        }
        return form
    }()
}

extension DisplayTime {
    /// A constant demo display time, selected along with the time-based token periods to fix the progress ring at an
    /// aesthetically-pleasing angle.
    static let demoTime = DisplayTime(date: Date(timeIntervalSince1970: 123_456_783.75))
}

extension UIImage {
    static func demoScannerImage() -> UIImage? {
        guard let imagePath = UserDefaults.standard.string(forKey: "demo-scanner-image") else {
            return nil
        }
        return UIImage(contentsOfFile: imagePath)
    }
}
