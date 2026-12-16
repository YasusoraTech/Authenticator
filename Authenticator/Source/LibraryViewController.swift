//
//  LibraryViewController.swift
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

import SafariServices
import UIKit

/// The Settings screen, pushed from the gear on Accounts: switch views, manage tags and saved filters,
/// make or restore an encrypted backup, and change preferences. Editors and info pages open inside the
/// same navigation stack.
///
/// In regular width (iPad, and iPhone Duo open) the views (All Accounts, tags and saved filters) live in an
/// always-visible sidebar instead, made by the same class in `.sidebar` mode, and Settings leaves them out.
final class LibraryViewController: UITableViewController {
    enum Mode {
        case settings
        case sidebar
    }

    private enum Destination {
        case library(TokenLibraryAction)
        case info(Info)
        case digitGrouping
        case appLock
    }

    private struct Management {
        let title: String
        let image: String
        let action: TokenLibraryAction
        var destructive = false
    }

    private struct Row {
        let title: String
        let image: String
        let destination: Destination
        var detail: String?
        var value: String?
        var selected = false
        var tint: UIColor = .authenticatorAccent
        var management: [Management] = []
    }

    private struct Section {
        let title: String?
        var footer: String?
        let rows: [Row]
    }

    private let mode: Mode
    private var sections: [Section] = []
    /// Whether `sections` includes the views, and whether it includes the settings.
    private var builtParts: (views: Bool, settings: Bool)?
    private var library: TokenLibrary
    private var selection: TokenSelection
    private var digitGroupSize: Int
    private var appLock: AppLockSetting?
    private let onSelect: (TokenLibraryAction) -> Void

    init(mode: Mode = .settings, library: TokenLibrary, selection: TokenSelection, digitGroupSize: Int,
         appLock: AppLockSetting?, onSelect: @escaping (TokenLibraryAction) -> Void) {
        self.mode = mode
        self.onSelect = onSelect
        self.library = library
        self.selection = selection
        self.digitGroupSize = digitGroupSize
        self.appLock = appLock
        super.init(style: .insetGrouped)
        rebuildSections()
    }

    /// The parts this screen shows now. Settings leaves out the views while the sidebar shows them, which is
    /// whenever the width is regular.
    private var parts: (views: Bool, settings: Bool) {
        switch mode {
        case .sidebar:
            return (views: true, settings: false)
        case .settings:
            return (views: traitCollection.horizontalSizeClass != .regular, settings: true)
        }
    }

    private func rebuildSections() {
        let parts = parts
        builtParts = parts
        sections = Self.sections(library: library, selection: selection, appLock: appLock, parts: parts)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // Folding or unfolding, or resizing in Split View, can show or hide the sidebar.
        if let builtParts, builtParts != parts {
            rebuildSections()
            tableView.reloadData()
        }
    }

    /// Refreshes the rows after the library, the current view or a setting changes.
    func update(library: TokenLibrary, selection: TokenSelection, digitGroupSize: Int, appLock: AppLockSetting?) {
        // The app refreshes often (every time a code changes), so only rebuild when something shown here changed.
        // Reloading needlessly would also close open swipe actions and menus, and reset the digit grouping control.
        guard library != self.library || selection != self.selection || digitGroupSize != self.digitGroupSize
            || appLock != self.appLock else {
            // Nothing to reload, but a switch the person flipped may still need to go back to the saved setting,
            // e.g. when turning the lock on was cancelled or failed.
            syncAppLockSwitch()
            return
        }
        self.library = library
        self.selection = selection
        self.digitGroupSize = digitGroupSize
        self.appLock = appLock
        rebuildSections()
        if isViewLoaded { tableView.reloadData() }
    }

    private static func sections(library: TokenLibrary, selection: TokenSelection, appLock: AppLockSetting?,
                                 parts: (views: Bool, settings: Bool)) -> [Section] {
        let tags = library.tags.map { tag in
            Row(title: tag.name, image: "number", destination: .library(.select(.tag(tag.id))),
                selected: selection == .tag(tag.id), tint: .tag(tag.colorKey), management: [
                    Management(title: "Edit Tag", image: "pencil", action: .editTag(tag.id)),
                    Management(title: "Delete Tag", image: "trash", action: .removeTag(tag.id), destructive: true),
                ])
        }
        let filters = library.filters.map { filter in
            Row(title: filter.name, image: "line.3.horizontal.decrease",
                destination: .library(.select(.filter(filter.id))), detail: library.ruleDescription(for: filter),
                selected: selection == .filter(filter.id), management: [
                    Management(title: "Edit Filter", image: "slider.horizontal.3", action: .editFilter(filter.id)),
                    Management(title: "Delete Filter", image: "trash", action: .removeFilter(filter.id), destructive: true),
                ])
        }
        let defaultView = library.views.first { $0.selection == library.startingView }?.title
        var result: [Section] = []
        if parts.views {
            result += viewSections(library: library, selection: selection, tags: tags, filters: filters)
        }
        guard parts.settings else {
            return result
        }
        result += [
            Section(title: "Import", rows: [
                Row(title: "Import from Another App", image: "square.and.arrow.down", destination: .library(.importAccounts)),
            ]),
            Section(title: "Backup",
                    footer: "One file with your accounts, tags and filters, locked with a passphrase.",
                    rows: [
                        Row(title: "Save Backup…", image: "lock.doc", destination: .library(.exportBackup)),
                        Row(title: "Restore Backup…", image: "arrow.down.doc", destination: .library(.restoreBackup)),
                        Row(title: "How Backups Work", image: "questionmark.circle", destination: .info(Info.backupInfo())),
                    ]),
        ]
        if let appLock {
            result.append(Section(title: "Security", footer: appLock.footer, rows: [
                Row(title: appLock.title, image: "lock", destination: .appLock),
            ]))
        }
        result += [
            Section(title: "General", rows: [
                Row(title: "Default View", image: "house", destination: .library(.chooseDefault), value: defaultView),
                Row(title: "Digit Grouping", image: "textformat.123", destination: .digitGrouping),
            ]),
            Section(title: "About", rows: [
                Row(title: "Acknowledgements", image: "heart.text.square", destination: .info(Info.licenseInfo()))
            ]),
        ]
        return result
    }

    private static func viewSections(library: TokenLibrary, selection: TokenSelection, tags: [Row],
                                     filters: [Row]) -> [Section] {
        [
            Section(title: nil, rows: [
                Row(title: "All Accounts", image: "square.grid.2x2", destination: .library(.select(.all)),
                    selected: selection == .all),
            ]),
            Section(title: "Tags", rows: tags + [
                Row(title: "New Tag", image: "plus", destination: .library(.editTag(nil))),
            ]),
            Section(title: "Saved Filters",
                    footer: library.tags.isEmpty ? "Create a tag first." : nil,
                    rows: filters + (library.tags.isEmpty ? [] : [
                        Row(title: "New Filter", image: "plus", destination: .library(.editFilter(nil)))
                    ])),
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.tintColor = .authenticatorAccent
        tableView.backgroundColor = .canvas
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "LibraryRow")
        switch mode {
        case .settings:
            title = "Settings"
            tableView.accessibilityIdentifier = "settings"
            navigationItem.largeTitleDisplayMode = .never
        case .sidebar:
            title = "Views"
            tableView.accessibilityIdentifier = "sidebar"
            navigationItem.largeTitleDisplayMode = .always
        }
    }

    private func select(_ destination: Destination) {
        switch destination {
        case .library(let action):
            onSelect(action)
            // Picking a view in Settings goes back to the accounts it shows; everything else opens on top of
            // Settings. The sidebar stays next to the accounts, so there is nothing to go back from.
            if case .select = action, mode == .settings {
                navigationController?.popToRootViewController(animated: true)
            }
        case .info(let info):
            showInfo(info)
        case .digitGrouping, .appLock:
            break
        }
    }

    private func showInfo(_ info: Info) {
        weak var weakPage: InfoViewController?
        let page = InfoViewController(viewModel: info.viewModel) { effect in
            switch effect {
            case .openURL(let url):
                weakPage?.present(SFSafariViewController(url: url), animated: true)
            case .done:
                weakPage?.navigationController?.popViewController(animated: true)
            }
        }
        weakPage = page
        navigationController?.pushViewController(page, animated: true)
    }

    private func digitGroupingControl() -> UISegmentedControl {
        let options = [
            (size: 2, title: "38 62 47", label: "Groups of two digits"),
            (size: 3, title: "386 247", label: "Groups of three digits"),
        ]
        let control = UISegmentedControl(items: options.map(\.title))
        control.selectedSegmentIndex = options.firstIndex { $0.size == digitGroupSize } ?? 0
        control.accessibilityLabel = "Digit Grouping"
        control.addAction(UIAction { [weak self, weak control] _ in
            guard let index = control?.selectedSegmentIndex, options.indices.contains(index) else {
                return
            }
            self?.digitGroupSize = options[index].size
            self?.onSelect(.setDigitGroupSize(options[index].size))
        }, for: .valueChanged)
        control.sizeToFit()
        return control
    }

    /// Sets the visible lock switch to the saved setting without reloading the table.
    private func syncAppLockSwitch() {
        guard isViewLoaded else {
            return
        }
        let isEnabled = appLock?.isEnabled ?? false
        for cell in tableView.visibleCells {
            guard let control = cell.accessoryView as? UISwitch, control.accessibilityIdentifier == "appLockSwitch",
                  control.isOn != isEnabled else { continue }
            control.setOn(isEnabled, animated: true)
        }
    }

    private func appLockSwitch() -> UISwitch {
        let control = UISwitch()
        control.isOn = appLock?.isEnabled ?? false
        control.accessibilityIdentifier = "appLockSwitch"
        control.accessibilityLabel = appLock?.title
        control.addAction(UIAction { [weak self, weak control] _ in
            guard let control else {
                return
            }
            self?.onSelect(.setAppLock(control.isOn))
        }, for: .valueChanged)
        return control
    }
}

// MARK: Table
extension LibraryViewController {
    override func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].rows.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].title
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        sections[section].footer
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "LibraryRow", for: indexPath)
        let row = sections[indexPath.section].rows[indexPath.row]
        var content = row.value == nil ? UIListContentConfiguration.subtitleCell() : UIListContentConfiguration.valueCell()
        content.text = row.title
        content.secondaryText = row.detail ?? row.value
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = UIImage(systemName: row.image)
        content.imageProperties.tintColor = row.tint
        content.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 28)
        if row.selected {
            content.textProperties.font = .preferredFont(forTextStyle: .headline)
        }
        if case .library(.editTag(nil)) = row.destination { content.textProperties.color = .authenticatorAccent }
        if case .library(.editFilter(nil)) = row.destination { content.textProperties.color = .authenticatorAccent }
        cell.contentConfiguration = content
        cell.backgroundColor = mode == .sidebar && row.selected ? .selectedView : .card
        cell.accessoryView = makeAccessory(for: row)
        cell.accessoryType = row.value != nil ? .disclosureIndicator : .none
        cell.accessibilityTraits = row.selected ? [.selected, .button] : .button
        cell.selectionStyle = .default
        switch row.destination {
        case .info:
            cell.accessoryType = .disclosureIndicator
        case .digitGrouping:
            cell.accessoryView = digitGroupingControl()
            cell.selectionStyle = .none
            cell.accessibilityTraits = []
        case .appLock:
            cell.accessoryView = appLockSwitch()
            cell.selectionStyle = .none
            cell.accessibilityTraits = []
        case .library:
            break
        }
        return cell
    }

    private func makeAccessory(for row: Row) -> UIView? {
        var views: [UIView] = []
        if row.selected {
            let checkmark = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
            checkmark.tintColor = .authenticatorAccent
            checkmark.accessibilityLabel = "Showing"
            views.append(checkmark)
        }
        if !row.management.isEmpty {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: "ellipsis"), for: .normal)
            button.tintColor = .secondaryLabel
            button.accessibilityLabel = "Options for \(row.title)"
            button.menu = UIMenu(children: row.management.map { item in
                UIAction(title: item.title, image: UIImage(systemName: item.image),
                         attributes: item.destructive ? .destructive : []) { [weak self] _ in
                    self?.select(.library(item.action))
                }
            })
            button.showsMenuAsPrimaryAction = true
            button.widthAnchor.constraint(equalToConstant: 40).isActive = true
            button.heightAnchor.constraint(equalToConstant: 40).isActive = true
            views.append(button)
        }
        guard !views.isEmpty else {
            return nil
        }
        let accessory = UIStackView(arrangedSubviews: views)
        accessory.alignment = .center
        accessory.spacing = 2
        accessory.frame.size = accessory.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        return accessory
    }

    override func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
        switch sections[indexPath.section].rows[indexPath.row].destination {
        case .digitGrouping, .appLock:
            return false
        case .library, .info:
            return true
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        select(sections[indexPath.section].rows[indexPath.row].destination)
    }

    override func tableView(_ tableView: UITableView,
                            trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let row = sections[indexPath.section].rows[indexPath.row]
        guard !row.management.isEmpty else {
            return nil
        }
        let actions = row.management.reversed().map { item in
            let action = UIContextualAction(style: item.destructive ? .destructive : .normal,
                                            title: item.destructive ? "Delete" : item.title) { [weak self] _, _, done in
                done(true)
                self?.select(.library(item.action))
            }
            action.image = UIImage(systemName: item.image)
            if !item.destructive { action.backgroundColor = .authenticatorAccent }
            return action
        }
        return UISwipeActionsConfiguration(actions: actions)
    }
}
