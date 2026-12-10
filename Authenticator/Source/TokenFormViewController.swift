//
//  TokenFormViewController.swift
//  Authenticator
//
//  Copyright (c) 2015-2023 Authenticator authors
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

final class TokenFormViewController<Form: TableViewModelRepresentable>: UITableViewController where Form.HeaderModel == TokenFormHeaderModel<Form.Action>, Form.RowModel == TokenFormRowModel<Form.Action> {
    private let dispatchAction: (Form.Action) -> Void
    private var viewModel: TableViewModel<Form> {
        didSet {
            guard oldValue.sections.count == viewModel.sections.count else {
                // Automatic updates aren't implemented for changing number of sections
                tableView.reloadData()
                return
            }

            let changes = viewModel.sections.indices.flatMap { sectionIndex -> [Change<IndexPath>] in
                let oldSection = oldValue.sections[sectionIndex]
                let newSection = viewModel.sections[sectionIndex]
                let changes = changesFrom(oldSection.rows, to: newSection.rows)
                return changes.map({ change in
                    change.map({ row in
                        IndexPath(row: row, section: sectionIndex)
                    })
                })
            }
            tableView.applyChanges(changes, updateRow: updateRow(at:))
        }
    }

    init(viewModel: TableViewModel<Form>, dispatchAction: @escaping (Form.Action) -> Void) {
        self.viewModel = viewModel
        self.dispatchAction = dispatchAction
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - View Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .canvas
        view.tintColor = .authenticatorAccent
        navigationItem.largeTitleDisplayMode = .never
        tableView.separatorStyle = .none
        tableView.keyboardDismissMode = .onDrag
        tableView.selfSizingInvalidation = .enabledIncludingConstraints

        // Set up top bar
        title = viewModel.title
        updateBarButtonItems()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        unfocus()
    }

    // MARK: Focus

    private func nextVisibleFocusCell(after currentIndexPath: IndexPath) -> FocusCell? {
        if let visibleIndexPaths = tableView.indexPathsForVisibleRows {
            for indexPath in visibleIndexPaths {
                if currentIndexPath.compare(indexPath) == .orderedAscending {
                    if let focusCell = tableView.cellForRow(at: indexPath) as? FocusCell {
                        return focusCell
                    }
                }
            }
        }
        return nil
    }

    @discardableResult
    private func unfocus() -> Bool {
        return view.endEditing(false)
    }

    // MARK: - Target Actions

    @objc
    func leftBarButtonAction() {
        if let action = viewModel.leftBarButton?.action {
            dispatchAction(action)
        }
    }

    @objc
    func rightBarButtonAction() {
        if let action = viewModel.rightBarButton?.action {
            dispatchAction(action)
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        return viewModel.numberOfSections
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return viewModel.numberOfRows(inSection: section)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let rowModel = viewModel.modelForRow(at: indexPath) else {
            return UITableViewCell()
        }
        return cell(for: rowModel, in: tableView)
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        cell.backgroundColor = .card
        cell.selectionStyle = cell.accessoryType == .disclosureIndicator ? .default : .none
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard case let .tags(available, draft, update)? = viewModel.modelForRow(at: indexPath) else {
            return
        }
        view.endEditing(true)
        let picker = TokenTagPicker(tags: available, draft: draft) { [weak self] draft in
            self?.dispatchAction(update(draft))
        }
        navigationController?.pushViewController(picker, animated: true)
    }

    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        guard let rowModel = viewModel.modelForRow(at: indexPath) else {
            return 0
        }
        return heightForRow(with: rowModel)
    }

    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        guard let headerModel = viewModel.modelForHeader(inSection: section) else {
            return CGFloat.ulpOfOne
        }
        return heightForHeader(with: headerModel)
    }

    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let headerModel = viewModel.modelForHeader(inSection: section) else {
            return nil
        }
        return viewForHeader(with: headerModel)
    }
}

// MARK: - View Model Helpers

extension TokenFormViewController {
    // MARK: Bar Button View Model

    private func barButtonItem(for viewModel: BarButtonViewModel<Form.Action>, target: AnyObject?, action: Selector) -> UIBarButtonItem {
        switch viewModel.style {
        case .cancel:
            let item = UIBarButtonItem.cancelButton(target: target, action: action)
            item.isEnabled = viewModel.enabled
            return item
        case .done:
            // Stays tappable when the form is incomplete; submitting then explains what's missing.
            return .confirmButton(viewModel.title ?? "Done", target: target, action: action, enabled: viewModel.enabled)
        }
    }

    private func apply(_ viewModel: BarButtonViewModel<Form.Action>, to item: UIBarButtonItem?) {
        switch viewModel.style {
        case .cancel:
            item?.isEnabled = viewModel.enabled
        case .done:
            item?.setSaveEnabled(viewModel.enabled)
        }
    }

    func updateBarButtonItems() {
        let left = viewModel.leftBarButton
        let right = viewModel.rightBarButton
        if let left {
            if navigationItem.leftBarButtonItem == nil {
                navigationItem.leftBarButtonItem = barButtonItem(for: left, target: self, action: #selector(leftBarButtonAction))
            }
            apply(left, to: navigationItem.leftBarButtonItem)
        } else {
            navigationItem.leftBarButtonItem = nil
        }
        if let right {
            if navigationItem.rightBarButtonItem == nil {
                navigationItem.rightBarButtonItem = barButtonItem(for: right, target: self, action: #selector(rightBarButtonAction))
            }
            apply(right, to: navigationItem.rightBarButtonItem)
        } else {
            navigationItem.rightBarButtonItem = nil
        }
    }

    // MARK: Row Model

    func cell(for rowModel: Form.RowModel, in tableView: UITableView) -> UITableViewCell {
        switch rowModel {
        case let .textFieldRow(_, rowViewModel):
            let cell = tableView.dequeueReusableCell(withClass: TextFieldRowCell<Form.Action>.self)
            cell.update(with: rowViewModel)
            cell.dispatchAction = dispatchAction
            cell.delegate = self
            return cell

        case let .segmentedControlRow(_, rowViewModel):
            let cell = tableView.dequeueReusableCell(withClass: SegmentedControlRowCell<Form.Action>.self)
            cell.update(with: rowViewModel)
            cell.dispatchAction = dispatchAction
            return cell

        case let .tags(available, draft, _):
            let cell = UITableViewCell()
            cell.accessoryType = .disclosureIndicator
            updateTagCell(cell, names: draft.names(in: available))
            return cell
        }
    }

    func updateRow(at indexPath: IndexPath) {
        guard let cell = tableView.cellForRow(at: indexPath) else {
            // If the given row is not visible, the table view will have no cell for it, and it
            // doesn't need to be updated.
            return
        }
        guard let rowModel = viewModel.modelForRow(at: indexPath) else {
            // If there is no row model for the given index path, just tell the table view to
            // reload it and hope for the best.
            tableView.reloadRows(at: [indexPath], with: .automatic)
            return
        }

        switch rowModel {
        case let .textFieldRow(_, rowViewModel):
            if let cell = cell as? TextFieldRowCell<Form.Action> {
                cell.update(with: rowViewModel)
            } else {
                tableView.reloadRows(at: [indexPath], with: .automatic)
            }
        case let .segmentedControlRow(_, rowViewModel):
            if let cell = cell as? SegmentedControlRowCell<Form.Action> {
                cell.update(with: rowViewModel)
            } else {
                tableView.reloadRows(at: [indexPath], with: .automatic)
            }
        case let .tags(available, draft, _):
            updateTagCell(cell, names: draft.names(in: available))
        }
    }

    private func updateTagCell(_ cell: UITableViewCell, names: [String]) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = "Tags"
        content.secondaryText = names.isEmpty ? "Add tags" : names.map { "#" + $0 }.joined(separator: "   ")
        content.secondaryTextProperties.numberOfLines = 0
        content.textProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.textProperties.color = .secondaryLabel
        content.secondaryTextProperties.font = .rounded(.body, weight: .medium)
        content.secondaryTextProperties.color = names.isEmpty ? .authenticatorAccent : .label
        content.image = UIImage(systemName: "number")
        content.imageProperties.tintColor = .authenticatorAccent
        cell.contentConfiguration = content
    }

    func heightForRow(with rowModel: Form.RowModel) -> CGFloat {
        switch rowModel {
        case let .textFieldRow(_, rowViewModel):
            return TextFieldRowCell<Form.Action>.heightForRow(with: rowViewModel)
        case let .segmentedControlRow(_, rowViewModel):
            return SegmentedControlRowCell<Form.Action>.heightForRow(with: rowViewModel)
        case .tags:
            return UITableView.automaticDimension
        }
    }

    // MARK: Header Model

    func viewForHeader(with headerModel: Form.HeaderModel) -> UIView {
        switch headerModel {
        case let .buttonHeader(_, headerViewModel):
            return ButtonHeaderView(viewModel: headerViewModel, dispatchAction: dispatchAction)
        }
    }

    func heightForHeader(with headerModel: Form.HeaderModel) -> CGFloat {
        switch headerModel {
        case let .buttonHeader(_, headerViewModel):
            return ButtonHeaderView.heightForHeader(with: headerViewModel)
        }
    }
}

extension TokenFormViewController {
    func update(with viewModel: TableViewModel<Form>) {
        self.viewModel = viewModel
        updateBarButtonItems()
    }
}

extension TokenFormViewController: TextFieldRowCellDelegate {
    func textFieldCellDidReturn<Action>(_ textFieldCell: TextFieldRowCell<Action>) {
        // Unfocus the field that returned
        textFieldCell.unfocus()

        if textFieldCell.textField.returnKeyType == .next {
            // Try to focus the next text field cell
            if let currentIndexPath = tableView.indexPath(for: textFieldCell) {
                if let nextFocusCell = nextVisibleFocusCell(after: currentIndexPath) {
                    nextFocusCell.focus()
                }
            }
        } else if textFieldCell.textField.returnKeyType == .done {
            // Try to submit the form
            dispatchAction(viewModel.doneKeyAction)
        }
    }
}
