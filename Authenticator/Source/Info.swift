//
//  Info.swift
//  Authenticator
//
//  Copyright (c) 2017 Authenticator authors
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

/// A short, read-only page of text shown from About. Content lives in code and is drawn natively,
/// so pages open instantly.
struct Info {
    enum Block: Equatable {
        /// A section heading. A heading with a link opens it in Safari.
        case heading(String, link: URL? = nil)
        /// Body text. Supports inline Markdown such as `**bold**` and `[links](https://…)`.
        case text(String)
        /// Smaller text for license notices. Supports the same inline Markdown.
        case notice(String)
        case bullets([String])
    }

    private let title: String
    private let blocks: [Block]

    /// "iPhone" or "iPad", for text that names the device. Set at launch from `UIDevice.current.model`.
    static var deviceName = "iPhone"

    static func backupInfo() -> Info {
        let device = deviceName
        return Info(title: "Backups", blocks: [
            .text("There are two ways to keep a copy of your accounts: a backup file from this app, or an encrypted backup of your \(device) on a Mac or PC. Use either to move to a new \(device) or to recover if you lose this one."),
            .heading("Backup file"),
            .text("A backup file holds your accounts, tags and saved filters, locked with a passphrase. Open **Settings**, tap **Save Backup**, choose a passphrase, then pick where to save the file."),
            .text("To restore it, open **Settings**, tap **Restore Backup**, pick the file and enter its passphrase. Nothing already in the app is deleted."),
            .heading("Encrypted \(device) backup"),
            .text("Back up your \(device) with Finder on a Mac, or the Apple Devices app on a PC, with **Encrypt local backup** turned on. Restoring that backup onto a new \(device) brings your accounts back."),
            .heading("Keep in mind"),
            .bullets([
                "Your accounts aren’t synced with iCloud Keychain, so they don’t appear on your other devices.",
                "iCloud backups and unencrypted Mac or PC backups only bring your accounts back on this same \(device).",
                "A forgotten passphrase can’t be recovered, and without it the backup can’t be opened.",
                "Anyone with the file and the passphrase can get your codes. Keep them apart.",
                "Also keep the recovery codes each website gives you when you turn on two-factor login.",
            ]),
        ])
    }

    static func licenseInfo() -> Info {
        Info(title: "Acknowledgements", blocks: [
            .heading("Authenticator", link: URL(string: "https://github.com/mattrubin/Authenticator")),
            .text("This app is based on Authenticator by Matt Rubin and the Authenticator authors, used under the MIT License."),
        ] + mitLicense(copyright: "Copyright (c) 2013-2023 Authenticator authors") + [
            .text("This app also uses the following third party libraries:"),
            .heading("Base32", link: URL(string: "https://github.com/ekscrypto/Base32")),
            .notice("Public Domain"),
            .heading("OneTimePassword", link: URL(string: "https://github.com/mattrubin/OneTimePassword")),
        ] + mitLicense(copyright: "Copyright (c) 2013-2018 Matt Rubin and the OneTimePassword authors") + [
            .heading("xcconfigs", link: URL(string: "https://github.com/jspahrsummers/xcconfigs")),
            .notice("This is free and unencumbered software released into the public domain."),
            .notice("Anyone is free to copy, modify, publish, use, compile, sell, or distribute this software, either in source code form or as a compiled binary, for any purpose, commercial or non-commercial, and by any means."),
            .notice("In jurisdictions that recognize copyright laws, the author or authors of this software dedicate any and all copyright interest in the software to the public domain. We make this dedication for the benefit of the public at large and to the detriment of our heirs and successors. We intend this dedication to be an overt act of relinquishment in perpetuity of all present and future rights to this software under copyright law."),
            .notice("THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."),
            .notice("For more information, please refer to [unlicense.org](https://unlicense.org)."),
        ])
    }

    /// The MIT License text, exactly as each project publishes it, under its own copyright line.
    private static func mitLicense(copyright: String) -> [Block] {
        [
            .notice(copyright),
            .notice("Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the \"Software\"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:"),
            .notice("The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software."),
            .notice("THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."),
        ]
    }

    // MARK: View

    struct ViewModel {
        let title: String
        let blocks: [Block]
    }

    var viewModel: ViewModel {
        return ViewModel(title: title, blocks: blocks)
    }

    // MARK: Update

    enum Effect {
        case done
        case openURL(URL)
    }
}
