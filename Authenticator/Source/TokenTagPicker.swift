//
//  TokenTagPicker.swift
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

import UIKit

final class TokenTagPicker: UITableViewController {
    private let tags: [TokenTag]
    private var draft: TokenTagDraft
    private let save: (TokenTagDraft) -> Void

    init(tags: [TokenTag], draft: TokenTagDraft, save: @escaping (TokenTagDraft) -> Void) {
        self.tags = tags
        self.draft = draft
        self.save = save
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Tags"
        navigationItem.leftBarButtonItem = .cancelButton(target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItem = .confirmButton("Done", target: self, action: #selector(done), enabled: true)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Tag")
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        tags.count + draft.newNames.count + 1
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Tag", for: indexPath)
        let row = indexPath.row
        var content = cell.defaultContentConfiguration()
        let checked: Bool
        if row < tags.count {
            let tag = tags[row]
            content.text = tag.name
            content.image = UIImage(systemName: "number")
            content.imageProperties.tintColor = .tag(tag.colorKey)
            checked = draft.selected.contains(tag.id)
        } else if row < tags.count + draft.newNames.count {
            let name = draft.newNames[row - tags.count]
            content.text = name
            content.secondaryText = "New"
            content.image = UIImage(systemName: "number")
            content.imageProperties.tintColor = .tag(draft.newColors[name.lowercased()] ?? TagPalette.automaticKey(for: name))
            checked = true
        } else {
            content.text = "New Tag…"
            content.image = UIImage(systemName: "plus")
            content.textProperties.color = .authenticatorAccent
            checked = false
        }
        cell.contentConfiguration = content
        cell.accessoryType = checked ? .checkmark : .none
        if checked { cell.accessibilityTraits.insert(.selected) } else { cell.accessibilityTraits.remove(.selected) }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let row = indexPath.row
        if row < tags.count {
            let id = tags[row].id
            if !draft.selected.insert(id).inserted { draft.selected.remove(id) }
        } else if row < tags.count + draft.newNames.count {
            let name = draft.newNames.remove(at: row - tags.count)
            draft.newColors[name.lowercased()] = nil
        } else {
            createTag()
            return
        }
        tableView.reloadData()
    }

    private func createTag() {
        let editor = TagEditorViewController(tag: nil, suggestedName: nil) { [weak self] name, color in
            guard let self else {
                return
            }
            if let existing = self.tags.first(where: { TokenLibrary.sameName($0.name, name) }) {
                self.draft.selected.insert(existing.id)
            } else {
                if !self.draft.newNames.contains(where: { TokenLibrary.sameName($0, name) }) {
                    self.draft.newNames.append(name)
                }
                self.draft.newColors[name.lowercased()] = color
            }
            self.tableView.reloadData()
        }
        navigationController?.pushViewController(editor, animated: true)
    }

    @objc
    private func cancel() {
        navigationController?.popViewController(animated: true)
    }

    @objc
    private func done() {
        cancel()
        save(draft)
    }
}

final class DefaultTokenViewPicker: UITableViewController {
    private let library: TokenLibrary
    private let onSelect: (TokenSelection) -> Void

    init(library: TokenLibrary, onSelect: @escaping (TokenSelection) -> Void) {
        self.library = library
        self.onSelect = onSelect
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Default View"
        view.tintColor = .authenticatorAccent
        tableView.backgroundColor = .canvas
        navigationItem.largeTitleDisplayMode = .never
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "DefaultView")
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { library.views.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "DefaultView", for: indexPath)
        let view = library.views[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = view.title
        content.image = UIImage(systemName: view.selection.icon)
        content.imageProperties.tintColor = .authenticatorAccent
        cell.contentConfiguration = content
        let isDefault = library.startingView == view.selection
        cell.accessoryType = isDefault ? .checkmark : .none
        if isDefault { cell.accessibilityTraits.insert(.selected) } else { cell.accessibilityTraits.remove(.selected) }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        onSelect(library.views[indexPath.row].selection)
        closeEditor()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addCancelButtonIfPresented(action: #selector(close))
    }

    @objc
    private func close() {
        closeEditor()
    }
}
