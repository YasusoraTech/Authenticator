//
//  TokenLibraryControls.swift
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

enum TokenLibraryAction {
    case select(TokenSelection)
    case editTag(UUID?)
    case removeTag(UUID)
    case chooseDefault
    case toggleTagVisibility
    case editFilter(UUID?)
    case removeFilter(UUID)
    case exportBackup
    case restoreBackup
    case importAccounts
    case setDigitGroupSize(Int)
    case setAppLock(Bool)
}

final class TokenLibraryControls {
    private let store: TokenStore
    private let settings: Settings
    private let appLock: AppLock
    private let presenter: () -> UIViewController?
    private let didChange: () -> Void
    private lazy var backups = BackupControls(store: store, presenter: presenter, didChange: didChange)
    private(set) var selection: TokenSelection

    init(store: TokenStore, settings: Settings, appLock: AppLock, presenter: @escaping () -> UIViewController?,
         didChange: @escaping () -> Void) {
        self.store = store
        self.settings = settings
        self.appLock = appLock
        selection = store.library.startingView
        self.presenter = presenter
        self.didChange = didChange
    }

    func handle(_ action: TokenLibraryAction) {
        switch action {
        case .select(let value):
            selection = value
            didChange()
        case .editTag(let id):
            editTag(id)
        case .removeTag(let id):
            removeTag(id)
        case .chooseDefault:
            chooseDefault()
        case .toggleTagVisibility:
            changeLibrary { $0.showsTags = $0.showsTags == false }
        case .editFilter(let id):
            editFilter(id)
        case .removeFilter(let id):
            removeFilter(id)
        case .exportBackup:
            backups.beginExport()
        case .restoreBackup:
            backups.beginRestore()
        case .importAccounts:
            show(ImportViewController(store: store, didChange: didChange))
        case .setDigitGroupSize(let size):
            settings.digitGroupSize = size
            didChange()
        case .setAppLock(let enabled):
            appLock.setEnabled(enabled) { [weak self] errorMessage in
                // Refresh even when nothing changed, so the switch goes back to the saved setting.
                self?.didChange()
                if let errorMessage {
                    Feedback.showError(errorMessage)
                }
            }
        }
    }

    private func changeLibrary(_ change: (inout TokenLibrary) throws -> Void) {
        do {
            var library = store.library
            try change(&library)
            if let defaultSelection = library.defaultSelection, !library.hasView(defaultSelection) {
                library.defaultSelection = nil
            }
            try store.saveLibrary(library)
            if !library.hasView(selection) { selection = library.startingView }
            didChange()
        } catch {
            Feedback.showError(error.localizedDescription)
        }
    }

    private func editTag(_ id: UUID?) {
        let current = store.library.tags.first { $0.id == id }
        let editor = TagEditorViewController(tag: current, suggestedName: nil) { [weak self] name, color in
            guard let self else {
                return
            }
            var updated = self.store.library
            try updated.saveTag(name: name, id: id, color: color)
            try self.store.saveLibrary(updated)
            self.didChange()
        }
        show(editor)
    }

    private func chooseDefault() {
        let picker = DefaultTokenViewPicker(library: store.library) { [weak self] selected in
            self?.changeLibrary { $0.defaultSelection = selected }
        }
        show(picker)
    }

    private func editFilter(_ id: UUID?) {
        let library = store.library
        let current = library.filters.first { $0.id == id }
        let editor = TokenFilterEditor(tags: library.tags, filter: current) { [weak self] name, groups in
            guard let self else {
                return
            }
            var updated = self.store.library
            try updated.saveFilter(name: name, groups: groups, id: id)
            try self.store.saveLibrary(updated)
            self.didChange()
        }
        show(editor)
    }

    /// Opens an editor inside the Library when it's on screen, or as a modal from anywhere else.
    private func show(_ editor: UIViewController) {
        guard let host = presenter() else {
            return
        }
        if let navigation = host as? UINavigationController, navigation.topViewController is LibraryViewController {
            navigation.pushViewController(editor, animated: true)
        } else {
            host.present(AuthenticatorNavigationController(rootViewController: editor), animated: true)
        }
    }

    private func removeTag(_ id: UUID) {
        let includesFilters = store.library.filters.contains { filter in filter.allTerms.contains { $0.tagID == id } }
        let detail = includesFilters ? "Saved filters that use this tag will also be deleted." : nil
        confirmRemoval(title: "Delete Tag?", message: detail) { [weak self] in
            self?.changeLibrary { $0.removeTag(id) }
        }
    }

    private func removeFilter(_ id: UUID) {
        confirmRemoval(title: "Delete Saved Filter?", message: nil) { [weak self] in
            self?.changeLibrary { $0.filters.removeAll { $0.id == id } }
        }
    }

    private func confirmRemoval(title: String, message: String?, confirm: @escaping () -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in confirm() })
        presenter()?.present(alert, animated: true)
    }
}

extension UIViewController {
    /// Whether this screen was pushed onto an existing stack rather than presented as a modal's root.
    var isPushed: Bool {
        navigationController.map { $0.viewControllers.first !== self } ?? false
    }

    /// Pushed editors leave with the Back button; presented ones need a Cancel button.
    func addCancelButtonIfPresented(action: Selector) {
        guard !isPushed, navigationItem.leftBarButtonItem == nil else {
            return
        }
        navigationItem.leftBarButtonItem = .cancelButton(target: self, action: action)
    }

    func closeEditor() {
        view.endEditing(true)
        if isPushed {
            navigationController?.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}

extension UIBarButtonItem {
    /// The text Cancel button used at the top left of every create, edit and pick screen.
    static func cancelButton(target: Any?, action: Selector) -> UIBarButtonItem {
        let item = UIBarButtonItem(title: "Cancel", style: .plain, target: target, action: action)
        item.tintColor = .label
        return item
    }

    /// The text confirm button (Save, Add, Done) at the top right, filled with the accent color when ready.
    static func confirmButton(_ title: String, target: Any?, action: Selector, enabled: Bool) -> UIBarButtonItem {
        let item = UIBarButtonItem(title: title, style: .plain, target: target, action: action)
        item.setSaveEnabled(enabled)
        return item
    }

    /// Shows a save button as a filled accent button when the form is ready, and as readable gray
    /// text when it isn't. The system's disabled look fades the title until it is hard to read, so
    /// the button stays tappable; its action points the person at whatever is still missing.
    func setSaveEnabled(_ enabled: Bool) {
        isEnabled = true
        if #available(iOS 26.0, *) {
            style = enabled ? .prominent : .plain
        } else {
            style = enabled ? .done : .plain
        }
        tintColor = enabled ? .authenticatorAccent : .secondaryLabel
        if enabled { accessibilityTraits.remove(.notEnabled) } else { accessibilityTraits.insert(.notEnabled) }
    }
}

extension TokenSelection {
    var icon: String {
        switch self {
        case .all:
            return "square.grid.2x2"
        case .tag:
            return "tag"
        case .filter:
            return "line.3.horizontal.decrease.circle"
        }
    }
}
