//
//  TokenListViewController.swift
//  Authenticator
//
//  Copyright (c) 2013-2026 Authenticator authors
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

/// The home screen: a large title naming the current view, a row of view chips (All, tags and
/// saved filters), and the tokens as cards. Adding a token lives in the bottom toolbar.
class TokenListViewController: UITableViewController {
    /// The width and text settings the header and footer were last measured for. Layout runs on every scroll frame,
    /// so they're only measured again when one of these changes (or their content does, in `updateHeader()`).
    private var measuredLayout: (width: CGFloat, textSize: UIContentSizeCategory, boldText: UILegibilityWeight)?
    let dispatchAction: (TokenList.Action) -> Void
    private let dispatchLibraryAction: (TokenLibraryAction) -> Void
    private var viewModel: TokenList.ViewModel
    private var ignoreTableViewUpdates = false
    private var library = TokenLibrary()
    private var digitGroupSize = 2
    private var appLock: AppLockSetting?
    private var selection: TokenSelection = .all
    /// False while the sidebar lists the views (regular width), so the chip row would repeat it.
    var showsViewChips = true {
        didSet {
            if isViewLoaded, showsViewChips != oldValue { updateHeader() }
        }
    }

    private let searchController = UISearchController(searchResultsController: nil)
    private let chipBar = ViewChipBar()
    private let emptyView = EmptyStateView()
    private var moreButton: UIBarButtonItem?
    private var doneButton: UIBarButtonItem?

    init(viewModel: TokenList.ViewModel, dispatchAction: @escaping (TokenList.Action) -> Void,
         dispatchLibraryAction: @escaping (TokenLibraryAction) -> Void) {
        self.viewModel = viewModel
        self.dispatchAction = dispatchAction
        self.dispatchLibraryAction = dispatchLibraryAction
        super.init(style: .plain)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: View Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.tintColor = .authenticatorAccent
        tableView.backgroundColor = .canvas
        tableView.separatorStyle = .none
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 150
        tableView.selfSizingInvalidation = .enabledIncludingConstraints
        tableView.keyboardDismissMode = .onDrag
        tableView.allowsSelectionDuringEditing = true
        tableView.contentInset.bottom = 12

        navigationItem.largeTitleDisplayMode = .always
        configureBarItems()
        configureSearch()
        configureChips()
        updateTitle()
        updateHeader()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(false, animated: animated)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // This runs on every scroll frame, so measuring only happens when the width or text settings change.
        let layout = (width: tableView.bounds.width, textSize: traitCollection.preferredContentSizeCategory,
                      boldText: traitCollection.legibilityWeight)
        if measuredLayout?.width != layout.width || measuredLayout?.textSize != layout.textSize
            || measuredLayout?.boldText != layout.boldText {
            measuredLayout = layout
            sizeTableViewAccessories()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setEditing(false, animated: false)
    }

    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        if editing { view.endEditing(true) }
        navigationItem.setRightBarButton(editing ? doneButton : moreButton, animated: animated)
    }

    // MARK: Configuration

    private func configureBarItems() {
        let libraryButton = UIBarButtonItem(image: UIImage(systemName: "gearshape"), style: .plain,
                                            target: self, action: #selector(showLibrary))
        libraryButton.accessibilityLabel = "Settings"
        libraryButton.accessibilityHint = "Tags, saved filters, encrypted backups, and settings."
        navigationItem.leftBarButtonItem = libraryButton

        let more = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: nil)
        more.accessibilityLabel = "More"
        moreButton = more
        doneButton = .confirmButton("Done", target: self, action: #selector(finishEditing), enabled: true)
        navigationItem.rightBarButtonItem = more
        updateMoreMenu()

        var add = UIButton.Configuration.filled()
        add.title = "Add Account"
        add.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(weight: .bold))
        add.imagePadding = 8
        add.cornerStyle = .capsule
        add.baseBackgroundColor = .authenticatorAccent
        add.baseForegroundColor = .onAccent
        add.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 22)
        add.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.rounded(.headline, weight: .semibold)
            return attributes
        }
        let addButton = UIButton(configuration: add)
        addButton.accessibilityLabel = "Add token"
        addButton.addTarget(self, action: #selector(addToken), for: .touchUpInside)
        let addItem = UIBarButtonItem(customView: addButton)
        if #available(iOS 26.0, *) {
            addItem.hidesSharedBackground = true
        }
        toolbarItems = [.flexibleSpace(), addItem, .flexibleSpace()]
    }

    private func updateMoreMenu() {
        let edit = UIAction(title: "Edit List", image: UIImage(systemName: "arrow.up.arrow.down"),
                            attributes: viewModel.rowModels.isEmpty ? .disabled : []) { [weak self] _ in
            self?.setEditing(true, animated: true)
        }
        let tags = UIAction(title: "Show Tags on Cards", image: UIImage(systemName: "number"),
                            state: library.showsTags != false ? .on : .off) { [weak self] _ in
            self?.dispatchLibraryAction(.toggleTagVisibility)
        }
        let newTag = UIAction(title: "New Tag", image: UIImage(systemName: "tag")) { [weak self] _ in
            self?.dispatchLibraryAction(.editTag(nil))
        }
        let importAccounts = UIAction(title: "Import from Another App", image: UIImage(systemName: "square.and.arrow.down")) { [weak self] _ in
            self?.dispatchLibraryAction(.importAccounts)
        }
        let newFilter = UIAction(title: "New Saved Filter", image: UIImage(systemName: "line.3.horizontal.decrease"),
                                 attributes: library.tags.isEmpty ? .disabled : []) { [weak self] _ in
            self?.dispatchLibraryAction(.editFilter(nil))
        }
        moreButton?.menu = UIMenu(children: [
            UIMenu(options: .displayInline, children: [edit, tags]),
            UIMenu(options: .displayInline, children: [newTag, newFilter]),
            UIMenu(options: .displayInline, children: [importAccounts]),
        ])
    }

    private func configureSearch() {
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchResultsUpdater = self
        searchController.searchBar.placeholder = "Search accounts"
        searchController.searchBar.autocapitalizationType = .none
        searchController.searchBar.searchTextField.accessibilityLabel = "Search tokens"
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
    }

    private func configureChips() {
        chipBar.onSelect = { [weak self] selection in
            self?.dispatchLibraryAction(.select(selection))
        }
    }

    // MARK: Header and footer sizing

    private func sizeTableViewAccessories() {
        guard tableView.bounds.width > 0 else {
            return
        }
        if let header = tableView.tableHeaderView, resize(header) { tableView.tableHeaderView = header }
        if let footer = tableView.tableFooterView, resize(footer) { tableView.tableFooterView = footer }
    }

    private func resize(_ accessory: UIView) -> Bool {
        let width = tableView.bounds.width
        let size = accessory.systemLayoutSizeFitting(CGSize(width: width, height: 0),
                                                     withHorizontalFittingPriority: .required,
                                                     verticalFittingPriority: .fittingSizeLevel)
        let frame = CGRect(x: 0, y: 0, width: width, height: ceil(size.height))
        guard accessory.frame.size != frame.size else {
            return false
        }
        accessory.frame.size = frame.size
        return true
    }
}

// MARK: Actions
extension TokenListViewController {
    @objc
    private func addToken() {
        view.endEditing(true)
        dispatchAction(.beginAddToken)
    }

    @objc
    private func finishEditing() {
        setEditing(false, animated: true)
    }

    @objc
    private func showLibrary() {
        view.endEditing(true)
        setEditing(false, animated: false)
        let screen = LibraryViewController(library: library, selection: selection,
                                           digitGroupSize: digitGroupSize, appLock: appLock) { [weak self] action in
            self?.dispatchLibraryAction(action)
        }
        navigationController?.pushViewController(screen, animated: true)
    }

    // MARK: Library

    func updateLibrary(_ library: TokenLibrary, selection: TokenSelection, digitGroupSize: Int,
                       appLock: AppLockSetting?) {
        self.digitGroupSize = digitGroupSize
        self.appLock = appLock
        let changedSelection = self.selection != selection
        let changed = self.library != library
        self.library = library
        self.selection = selection
        for case let screen as LibraryViewController in navigationController?.viewControllers ?? [] {
            screen.update(library: library, selection: selection, digitGroupSize: digitGroupSize, appLock: appLock)
        }
        guard isViewLoaded else {
            return
        }
        if changedSelection || changed {
            updateTitle()
            updateMoreMenu()
            updateHeader()
        }
        if changedSelection {
            setEditing(false, animated: false)
            tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
        }
    }

    private func updateTitle() {
        let name = library.views.first { $0.selection == selection }?.title
        title = selection == .all ? "Accounts" : (name ?? "Accounts")
    }

    private func updateHeader() {
        let count = viewModel.rowModels.count
        let hasViews = !library.tags.isEmpty || !library.filters.isEmpty
        chipBar.update(library: library, selection: selection)
        // With no tags or saved filters, the row would only hold "All", so leave it out.
        let showsChips = hasViews && showsViewChips
        if showsChips, tableView.tableHeaderView !== chipBar {
            tableView.tableHeaderView = chipBar
        } else if !showsChips, tableView.tableHeaderView != nil {
            tableView.tableHeaderView = nil
        }

        if count == 0 {
            if viewModel.isFiltering {
                emptyView.show(symbol: "magnifyingglass", title: "No matches", message: nil)
            } else if selection != .all {
                emptyView.show(symbol: "tray", title: "Nothing here yet", message: "Edit an account to tag it.")
            } else {
                emptyView.show(symbol: "key.viewfinder", title: "No accounts yet", message: nil)
            }
            if tableView.tableFooterView !== emptyView {
                tableView.tableFooterView = emptyView
            }
        } else if tableView.tableFooterView == nil || tableView.tableFooterView === emptyView {
            // This runs on every update, so only swap the footer when it changes: setting one relayouts the table.
            tableView.tableFooterView = UIView()
        }

        if isEditing && count == 0 {
            setEditing(false, animated: true)
        }
        sizeTableViewAccessories()
    }
}

// MARK: UITableViewDataSource
extension TokenListViewController {
    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        viewModel.rowModels[indexPath.row].canReorder
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return viewModel.rowModels.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withClass: TokenRowCell.self)
        updateCell(cell, forRowAtIndexPath: indexPath)
        return cell
    }

    private func updateCell(_ cell: TokenRowCell, forRowAtIndexPath indexPath: IndexPath) {
        let rowModel = viewModel.rowModels[indexPath.row]
        cell.update(with: rowModel)
        cell.dispatchAction = dispatchAction
        cell.menuProvider = { [weak self] in self?.menu(for: rowModel) }
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        // Only offer deletion in editing mode; swiping is reserved for the quick actions below.
        tableView.isEditing ? .delete : .none
    }

    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool {
        true
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        let rowModel = viewModel.rowModels[indexPath.row]
        switch editingStyle {
        case .delete:
            dispatchAction(rowModel.deleteAction)
        default:
            print("Unexpected edit style \(editingStyle.rawValue) for row at \(indexPath)")
        }
    }

    override func tableView(_ tableView: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
        let moved = viewModel.rowModels[source.row]
        ignoreTableViewUpdates = true
        dispatchAction(.moveToken(fromIndex: source.row, toIndex: destination.row))
        ignoreTableViewUpdates = false
        // The table has already moved the row on screen. If the move failed, the rows no longer match the accounts
        // (a card can appear twice), so redraw them from the unchanged list once the drag has finished.
        if viewModel.rowModels.indices.contains(destination.row),
           !viewModel.rowModels[destination.row].hasSameIdentity(as: moved) {
            DispatchQueue.main.async { tableView.reloadData() }
        }
    }
}

// MARK: UITableViewDelegate
extension TokenListViewController {
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let rowModel = viewModel.rowModels[indexPath.row]
        if isEditing {
            dispatchAction(rowModel.editAction)
        } else {
            dispatchAction(rowModel.selectAction)
        }
    }
}

// MARK: TokenListPresenter
extension TokenListViewController {
    func update(with viewModel: TokenList.ViewModel) {
        let oldRows = self.viewModel.rowModels
        let filtering = viewModel.isFiltering || self.viewModel.isFiltering
        let emptinessChanged = oldRows.isEmpty != viewModel.rowModels.isEmpty
        self.viewModel = viewModel

        // While searching, a different set of results is shown without animation. When the results are the same
        // accounts (e.g. only the codes changed), update the visible cells in place instead of reloading them all.
        let sameAccounts = oldRows.count == viewModel.rowModels.count
            && zip(oldRows, viewModel.rowModels).allSatisfy { $0.hasSameIdentity(as: $1) }
        if filtering && !sameAccounts {
            tableView.reloadData()
        } else if !ignoreTableViewUpdates {
            let changes = changesFrom(oldRows, to: viewModel.rowModels)
            let sectionIndex = 0
            let tableViewChanges = changes.map({ change in
                change.map({ row in
                    IndexPath(row: row, section: sectionIndex)
                })
            })
            tableView.applyChanges(tableViewChanges, updateRow: { indexPath in
                if let cell = tableView.cellForRow(at: indexPath) as? TokenRowCell {
                    updateCell(cell, forRowAtIndexPath: indexPath)
                }
            })
        }
        if emptinessChanged { updateMoreMenu() }
        guard isViewLoaded else {
            return
        }
        updateHeader()
    }
}
