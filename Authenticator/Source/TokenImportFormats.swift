//
//  TokenImportFormats.swift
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

extension TokenImport {
    enum Source: String, CaseIterable {
        case google = "Google Authenticator"
        case twoFAS = "2FAS"
        case aegis = "Aegis"
        case bitwarden = "Bitwarden Authenticator"
        case bitwardenPasswordManager = "Bitwarden Password Manager"
        case ente = "Ente Auth"
        case lastPass = "LastPass Authenticator"
        case proton = "Proton Authenticator"
        case other = "Other Apps"

        var steps: [String] { definition.steps }
        var methods: [ImportMethod] { definition.methods }
        var exportNotice: String? { definition.exportNotice }

        /// A source's instructions, input methods and supported decoders live together.
        var definition: SourceDefinition {
            switch self {
            case .google:
                return SourceDefinition(steps: ["Open Google Authenticator", "Transfer accounts → Export accounts", "Select accounts to display the QR code"], methods: [.scan, .image], formats: [.googleMigration], exportNotice: nil)
            case .twoFAS:
                return SourceDefinition(steps: ["Open 2FAS Settings", "Open 2FAS Backup and export, with a password if you like", "Save the backup to Files"], methods: [.file], formats: [.twoFAS], exportNotice: "This file contains secret keys. Delete it when you’re finished.")
            case .aegis:
                return SourceDefinition(steps: ["Open Aegis Settings → Import & Export", "Export the vault as JSON, with a password if you like", "Save the export to Files"], methods: [.file], formats: [.aegis], exportNotice: "This file contains secret keys. Delete it when you’re finished.")
            case .bitwarden:
                return SourceDefinition(steps: ["Open Bitwarden Authenticator → Settings", "Export as JSON or CSV", "Save the export to Files"], methods: [.file], formats: [.bitwardenJSON, .bitwardenCSV], exportNotice: "This file contains secret keys. Delete it when you’re finished.")
            case .bitwardenPasswordManager:
                return SourceDefinition(steps: ["Open Bitwarden Password Manager", "Export your vault as unencrypted JSON", "Save the export to Files"], methods: [.file], formats: [.bitwardenJSON], exportNotice: "This file includes your passwords. Delete it when you’re finished.")
            case .ente:
                return SourceDefinition(steps: ["Open Ente Auth Settings → Export", "Choose Plain text", "Save the export to Files"], methods: [.file], formats: [.otpURI], exportNotice: "This file contains secret keys. Delete it when you’re finished.")
            case .lastPass:
                return SourceDefinition(steps: ["Open LastPass Authenticator Settings", "Transfer accounts → Export to a file", "Save the export to Files"], methods: [.file], formats: [.lastPass], exportNotice: "This file contains secret keys. Delete it when you’re finished.")
            case .proton:
                return SourceDefinition(steps: ["Open Proton Authenticator Settings → Export", "Choose Plain text without a password", "Save the export to Files"], methods: [.file], formats: [.proton], exportNotice: "This file contains secret keys. Delete it when you’re finished.")
            case .other:
                return SourceDefinition(steps: ["Open your current authenticator", "Look for Export, Transfer or a setup QR code"], methods: [.file, .scan, .image, .paste], formats: ImportFormat.allCases, exportNotice: nil)
            }
        }
    }

    struct SourceDefinition {
        let steps: [String]
        let methods: [ImportMethod]
        let formats: [ImportFormat]
        let exportNotice: String?
    }

    enum ImportMethod {
        case file, scan, image, paste

        var title: String {
            switch self {
            case .file:
                return "Import from Files"
            case .scan:
                return "Scan QR"
            case .image:
                return "Choose Photo of QR"
            case .paste:
                return "Paste Exported Links"
            }
        }

        var symbol: String {
            switch self {
            case .file:
                return "doc"
            case .scan:
                return "qrcode.viewfinder"
            case .image:
                return "photo"
            case .paste:
                return "text.alignleft"
            }
        }
    }

    enum Failure: LocalizedError {
        case invalidFile, encrypted, passwordRequired, wrongPassword, tooLarge, noAccounts, invalidAccount, unsupported, differentBatch, cancelled

        var errorDescription: String? {
            switch self {
            case .cancelled:
                return "Import cancelled."
            case .invalidFile:
                return "This file couldn’t be read. Choose a supported export or a setup QR code."
            case .encrypted:
                return "This export is encrypted. Export again from the original app without a password, import it here, then delete the unencrypted file after checking your codes."
            case .passwordRequired:
                return "This export is protected with a password. Enter it to continue."
            case .wrongPassword:
                return "That password didn’t work. Check it and try again."
            case .tooLarge:
                return "Choose a file smaller than 10 MB with no more than 1,000 accounts."
            case .noAccounts:
                return "No verification codes were found in this export."
            case .invalidAccount:
                return "The secret or code settings are invalid."
            case .unsupported:
                return "This account uses a code type or algorithm that isn’t supported."
            case .differentBatch:
                return "These QR codes belong to different transfers. Finish the current transfer, or go back and start again."
            }
        }
    }
}
