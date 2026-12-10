//
//  TokenFilterEditor.swift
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

/// Builds a saved filter from groups of Include and Exclude tag rules. Rules inside a group must
/// all match; an account shows up if it matches any group.
final class TokenFilterEditor: UITableViewController {
    private let tags: [TokenTag]
    /// Always holds at least one group; the last group may be empty while it's being filled in.
    private var groups: [[SavedTokenFilter.Term]]
    private let nameField = UITextField()
    private let onSave: (String, [[SavedTokenFilter.Term]]) throws -> Void
    private let editingExisting: Bool
    private lazy var saveButton = UIBarButtonItem(title: "Save", style: .plain, target: self, action: #selector(save))
    /// Reused across reloads: moving the name field into a new cell would end editing and hide the keyboard.
    private lazy var nameCell = controlCell(nameField)

    init(tags: [TokenTag], filter: SavedTokenFilter?, onSave: @escaping (String, [[SavedTokenFilter.Term]]) throws -> Void) {
        self.tags = tags
        let existing = filter?.groups.filter { !$0.isEmpty } ?? []
        groups = existing.isEmpty ? [[]] : existing
        editingExisting = filter != nil
        self.onSave = onSave
        super.init(style: .insetGrouped)
        nameField.text = filter?.name
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = editingExisting ? "Edit Filter" : "New Filter"
        view.tintColor = .authenticatorAccent
        tableView.backgroundColor = .canvas
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = saveButton
        nameField.placeholder = "Filter name"
        nameField.accessibilityLabel = "Filter name"
        nameField.font = .rounded(.title3, weight: .medium)
        nameField.adjustsFontForContentSizeCategory = true
        nameField.clearButtonMode = .whileEditing
        nameField.autocapitalizationType = .words
        nameField.addTarget(self, action: #selector(updateSaveButton), for: .editingChanged)
        tableView.keyboardDismissMode = .onDrag
        updateSaveButton()
    }

    // MARK: Sections: name, one per group, then the "Add Or Group" button

    private var addGroupSection: Int { groups.count + 1 }

    private func group(forSection section: Int) -> Int? {
        (1...groups.count).contains(section) ? section - 1 : nil
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        tags.isEmpty ? 2 : groups.count + 2
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return "Name"
        case 1:
            return "Tags"
        default:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let index = group(forSection: section), index > 0 else {
            return nil
        }
        return orDivider(removingGroup: index)
    }

    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        if let index = group(forSection: section), index > 0 {
            return UITableView.automaticDimension
        }
        return section == addGroupSection ? 8 : UITableView.automaticDimension
    }

    override func tableView(_ tableView: UITableView, estimatedHeightForHeaderInSection section: Int) -> CGFloat {
        44
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 1 && tags.isEmpty ? "Create a tag first." : nil
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 {
            return 1
        }
        if tags.isEmpty {
            return 0
        }
        if let index = group(forSection: section) {
            return groups[index].count + 1
        }
        return 1
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            return nameCell
        }
        guard let index = group(forSection: indexPath.section) else {
            return addGroupCell()
        }
        if indexPath.row < groups[index].count {
            return ruleCell(group: index, row: indexPath.row)
        }
        return addButtonsCell(group: index)
    }
}

// MARK: Cells
extension TokenFilterEditor {
    private func orDivider(removingGroup index: Int) -> UIView {
        let label = UILabel()
        label.text = "or"
        label.font = .rounded(.subheadline, weight: .bold)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.accessibilityLabel = "Or"
        label.accessibilityTraits.insert(.header)

        func line() -> UIView {
            let view = UIView()
            view.backgroundColor = .cardBorder
            view.heightAnchor.constraint(equalToConstant: 1).isActive = true
            return view
        }
        let left = line()
        let right = line()

        var remove = UIButton.Configuration.plain()
        remove.image = UIImage(systemName: "xmark.circle.fill")
        remove.baseForegroundColor = .tertiaryLabel
        let removeButton = UIButton(configuration: remove, primaryAction: UIAction { [weak self] _ in
            self?.groups.remove(at: index)
            self?.reload()
        })
        removeButton.accessibilityLabel = "Remove group \(index + 1)"
        removeButton.setContentHuggingPriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [left, label, right, removeButton])
        row.alignment = .center
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        left.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true
        label.setContentHuggingPriority(.required, for: .horizontal)

        let container = UIView()
        container.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: container.layoutMarginsGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: container.layoutMarginsGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            row.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
        ])
        return container
    }

    private func ruleCell(group index: Int, row: Int) -> UITableViewCell {
        let term = groups[index][row]
        let tag = tags.first { $0.id == term.tagID }
        let cell = UITableViewCell()
        cell.backgroundColor = .card
        cell.selectionStyle = .none
        var content = UIListContentConfiguration.cell()
        content.text = tag?.name ?? "Missing tag"
        content.textProperties.font = .rounded(.body, weight: .medium)
        content.image = UIImage(systemName: "number")
        content.imageProperties.tintColor = tag.map { .tag($0.colorKey) } ?? .secondaryLabel
        cell.contentConfiguration = content

        let toggle = UIAction(title: term.isNegated ? "Include Instead" : "Exclude Instead",
                              image: UIImage(systemName: term.isNegated ? "plus.circle" : "minus.circle")) { [weak self] _ in
            self?.groups[index][row] = SavedTokenFilter.Term(tagID: term.tagID, isNegated: !term.isNegated)
            self?.reload()
        }
        let remove = UIAction(title: "Remove", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            guard let self else {
                return
            }
            groups[index].remove(at: row)
            // An emptied extra group has nothing left to show, so it goes away.
            if groups[index].isEmpty && groups.count > 1 { groups.remove(at: index) }
            reload()
        }
        var badge = UIButton.Configuration.filled()
        badge.title = term.isNegated ? "Exclude" : "Include"
        badge.image = UIImage(systemName: "chevron.up.chevron.down", withConfiguration: UIImage.SymbolConfiguration(scale: .small))
        badge.imagePlacement = .trailing
        badge.imagePadding = 4
        badge.cornerStyle = .capsule
        badge.baseBackgroundColor = (term.isNegated ? UIColor.expiring : UIColor.authenticatorAccent).withAlphaComponent(0.14)
        badge.baseForegroundColor = term.isNegated ? .expiring : .authenticatorAccent
        badge.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 10)
        badge.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.rounded(.subheadline, weight: .semibold)
            return attributes
        }
        let button = UIButton(configuration: badge)
        button.accessibilityLabel = "\(term.isNegated ? "Exclude" : "Include") \(tag?.name ?? "missing tag")"
        button.menu = UIMenu(children: [toggle, remove])
        button.showsMenuAsPrimaryAction = true
        button.sizeToFit()
        cell.accessoryView = button
        return cell
    }

    private func addButtonsCell(group index: Int) -> UITableViewCell {
        let used = Set(groups[index].map(\.tagID))
        let available = tags.filter { !used.contains($0.id) }
        func choices(negated: Bool) -> [UIAction] {
            available.map { tag in
                UIAction(title: tag.name, image: UIImage(systemName: "number")?
                            .withTintColor(.tag(tag.colorKey), renderingMode: .alwaysOriginal)) { [weak self] _ in
                    self?.groups[index].append(SavedTokenFilter.Term(tagID: tag.id, isNegated: negated))
                    self?.reload()
                }
            }
        }
        let suffix = groups.count > 1 ? ", group \(index + 1)" : ""
        let include = pillButton(title: "Include Tag", icon: "plus.circle.fill", color: .authenticatorAccent,
                                 accessibility: "Include Tag" + suffix)
        include.menu = UIMenu(children: choices(negated: false))
        include.showsMenuAsPrimaryAction = true
        include.isEnabled = !available.isEmpty
        let exclude = pillButton(title: "Exclude Tag", icon: "minus.circle.fill", color: .expiring,
                                 accessibility: "Exclude Tag" + suffix)
        exclude.menu = UIMenu(children: choices(negated: true))
        exclude.showsMenuAsPrimaryAction = true
        exclude.isEnabled = !available.isEmpty
        let row = UIStackView(arrangedSubviews: [include, exclude])
        row.distribution = .fillEqually
        row.spacing = 10
        return controlCell(row, minimumHeight: 44)
    }

    private func addGroupCell() -> UITableViewCell {
        let button = pillButton(title: "Add “Or” Group", icon: "plus", color: .authenticatorAccent, accessibility: "Add Or Group")
        button.configuration?.baseBackgroundColor = .clear
        button.configuration?.background.strokeColor = .cardBorder
        button.configuration?.background.strokeWidth = 1
        button.addAction(UIAction { [weak self] _ in
            self?.groups.append([])
            self?.reload()
        }, for: .touchUpInside)
        button.isEnabled = groups.last?.isEmpty == false
        let cell = controlCell(button, minimumHeight: 44)
        cell.backgroundColor = .clear
        return cell
    }

    private func pillButton(title: String, icon: String, color: UIColor, accessibility: String) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.image = UIImage(systemName: icon)
        config.imagePadding = 6
        config.cornerStyle = .capsule
        config.baseBackgroundColor = .chip
        config.baseForegroundColor = color
        config.titleLineBreakMode = .byTruncatingTail
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.rounded(.subheadline, weight: .semibold)
            return attributes
        }
        let button = UIButton(configuration: config)
        button.accessibilityLabel = accessibility
        return button
    }

    private func controlCell(_ control: UIView, minimumHeight: CGFloat = 48) -> UITableViewCell {
        let cell = UITableViewCell()
        cell.backgroundColor = .card
        cell.selectionStyle = .none
        control.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(control)
        let guide = cell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            control.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            control.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            control.topAnchor.constraint(equalTo: guide.topAnchor),
            control.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
            control.heightAnchor.constraint(greaterThanOrEqualToConstant: minimumHeight),
        ])
        return cell
    }

    // MARK: State

    private func reload() {
        tableView.reloadData()
        updateSaveButton()
    }

    private var hasRules: Bool { groups.contains { !$0.isEmpty } }

    @objc
    private func updateSaveButton() {
        let name = nameField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        saveButton.setSaveEnabled(!name.isEmpty && hasRules)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addCancelButtonIfPresented(action: #selector(close))
    }

    @objc
    private func close() {
        closeEditor()
    }

    @objc
    private func save() {
        let name = nameField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty, hasRules else {
            if name.isEmpty { nameField.becomeFirstResponder() }
            Haptics.notify(.warning)
            return
        }
        do {
            try onSave(name, groups.filter { !$0.isEmpty })
            close()
        } catch {
            let alert = UIAlertController(title: "Couldn’t Save Filter", message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }
}
