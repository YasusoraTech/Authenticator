//
//  TokenRowModel.swift
//  Authenticator
//
//  Copyright (c) 2015-2019 Authenticator authors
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

struct TokenRowModel: Equatable, Identifiable {
    typealias Action = TokenList.Action

    let name, issuer, password: String
    let timing: ProgressRingViewModel?
    let tagNames: [String]
    /// `TagPalette` keys, one per entry in `tagNames`.
    let tagColors: [String]
    let showsButton: Bool
    let canReorder: Bool
    let buttonAction: Action
    let selectAction: Action
    let editAction: Action
    let deleteAction: Action

    let identifier: Data

    init(persistentToken: PersistentToken, displayTime: DisplayTime, digitGroupSize: Int, canReorder reorderable: Bool,
         tagNames: [String], tagColors: [String]) {
        let rawPassword = (try? persistentToken.token.generator.password(at: displayTime.date)) ?? ""

        self.tagNames = tagNames
        self.tagColors = tagColors.count == tagNames.count ? tagColors : tagNames.map(TagPalette.automaticKey(for:))
        name = persistentToken.token.name
        issuer = persistentToken.token.issuer
        password = TokenRowModel.chunkPassword(rawPassword, chunkSize: digitGroupSize)
        timing = persistentToken.timing(at: displayTime)
        if case .counter = persistentToken.token.generator.factor {
            showsButton = true
        } else {
            showsButton = false
        }
        buttonAction = .updatePersistentToken(persistentToken)
        selectAction = .copyPassword(rawPassword)
        editAction = .editPersistentToken(persistentToken)
        deleteAction = .deletePersistentToken(persistentToken)
        identifier = persistentToken.identifier
        canReorder = reorderable
    }

    func hasSameIdentity(as other: TokenRowModel) -> Bool {
        return (self.identifier == other.identifier)
    }

    // Group the password into chunks of `chunkSize` digits, separated by spaces.
    private static func chunkPassword(_ password: String, chunkSize: Int) -> String {
        // A non-positive stride would trap, so leave the password ungrouped rather than crash.
        guard chunkSize > 0 else {
            return password
        }
        var mutablePassword = password
        for i in stride(from: chunkSize, to: mutablePassword.count, by: chunkSize).reversed() {
            mutablePassword.insert(" ", at: mutablePassword.index(mutablePassword.startIndex, offsetBy: i))
        }
        return mutablePassword
    }
}
