//
//  ImportReviewViewController.swift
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

import OneTimePassword
import UIKit

final class ImportTextViewController: UIViewController {
    private let textView = UITextView()
    private let onReview: (String) -> Void

    init(onReview: @escaping (String) -> Void) {
        self.onReview = onReview
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Paste Setup Links"
        view.backgroundColor = .canvas
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Review", style: .done, target: self, action: #selector(review))
        textView.backgroundColor = .card
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.spellCheckingType = .no
        textView.accessibilityLabel = "Setup links, one per line"
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: guide.topAnchor, constant: 16),
            textView.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            textView.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            textView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -16),
        ])
        textView.becomeFirstResponder()
    }

    @objc
    private func review() {
        textView.resignFirstResponder()
        onReview(textView.text)
    }
}

final class ImportPreviewViewController: UITableViewController {
    private let preview: ImportPreview
    private let issues: [TokenImport.Issue]
    private var selected: Set<Int>
    private let onImport: ([Token]) -> Void
    private var accountsSection: Int { issues.isEmpty ? 0 : 1 }

    init(parsed: TokenImport.Parsed, existing: [Token], onImport: @escaping ([Token]) -> Void) {
        preview = ImportPreview(tokens: parsed.tokens, existing: existing)
        issues = parsed.issues
        selected = Set(preview.tokens.indices).subtracting(preview.existing)
        self.onImport = onImport
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Review Accounts"
        view.backgroundColor = .canvas
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Import", style: .done, target: self, action: #selector(save))
        updateButton()
    }

    private func updateButton() {
        navigationItem.rightBarButtonItem?.title = "Import (\(selected.count))"
        navigationItem.rightBarButtonItem?.isEnabled = !selected.isEmpty
    }

    override func numberOfSections(in tableView: UITableView) -> Int { issues.isEmpty ? 1 : 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == accountsSection ? preview.tokens.count : issues.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == accountsSection ? "\(preview.tokens.count) Accounts Found" : "\(issues.count) Entr\(issues.count == 1 ? "y" : "ies") Need\(issues.count == 1 ? "s" : "") Attention"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section != accountsSection {
            return "These entries won’t be imported. Keep the original app and add these accounts separately."
        }
        var text = "Tap to choose accounts. Existing accounts keep their names, tags and counters."
        if !preview.existing.isEmpty { text += " \(preview.existing.count) already here." }
        if preview.duplicateCount > 0 { text += " \(preview.duplicateCount) repeated entries combined." }
        return text
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = .card
        var content = cell.defaultContentConfiguration()
        if indexPath.section == accountsSection {
            let token = preview.tokens[indexPath.row]
            content.text = token.issuer.isEmpty ? (token.name.isEmpty ? "Unnamed Account" : token.name) : token.issuer
            let name = token.issuer.isEmpty ? "" : token.name
            let exists = preview.existing.contains(indexPath.row)
            content.secondaryText = [name, exists ? "Already here" : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            cell.accessoryType = selected.contains(indexPath.row) ? .checkmark : .none
            cell.selectionStyle = exists ? .none : .default
            if selected.contains(indexPath.row) { cell.accessibilityTraits.insert(.selected) }
        } else {
            content.text = "Entry \(issues[indexPath.row].row)"
            content.secondaryText = issues[indexPath.row].reason
            content.image = UIImage(systemName: "exclamationmark.triangle")
            content.imageProperties.tintColor = .secondaryLabel
            cell.selectionStyle = .none
        }
        content.textProperties.numberOfLines = 0
        content.secondaryTextProperties.numberOfLines = 0
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == accountsSection, !preview.existing.contains(indexPath.row) else {
            return
        }
        if selected.contains(indexPath.row) { selected.remove(indexPath.row) } else { selected.insert(indexPath.row) }
        tableView.reloadRows(at: [indexPath], with: .none)
        updateButton()
    }

    @objc
    private func save() {
        let tokens = preview.tokens.enumerated().filter { selected.contains($0.offset) }.map(\.element)
        guard !tokens.isEmpty else {
            return
        }
        onImport(tokens)
    }
}
