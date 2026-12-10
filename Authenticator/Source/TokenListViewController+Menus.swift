//
//  TokenListViewController+Menus.swift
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

// MARK: Context menu
extension TokenListViewController {
    func menu(for rowModel: TokenRowModel) -> UIMenu {
        let copy = UIAction(title: "Copy Code", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
            self?.dispatchAction(rowModel.selectAction)
        }
        let edit = UIAction(title: "Edit Account & Tags", image: UIImage(systemName: "pencil")) { [weak self] _ in
            self?.dispatchAction(rowModel.editAction)
        }
        // The app controller asks for confirmation before deleting.
        let delete = UIAction(title: "Delete…", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            self?.dispatchAction(rowModel.deleteAction)
        }
        return UIMenu(children: [copy, edit, UIMenu(options: .displayInline, children: [delete])])
    }
}

extension TokenListViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        guard let filter = searchController.searchBar.text, !filter.isEmpty else {
            return dispatchAction(.clearFilter)
        }
        dispatchAction(.filter(filter))
    }
}
