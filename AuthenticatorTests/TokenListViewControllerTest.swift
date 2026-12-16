//
//  TokenListViewControllerTest.swift
//  Authenticator
//
//  Copyright (c) 2016-2023 Authenticator authors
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

import XCTest
import OneTimePassword
@testable import Authenticator

class TokenListViewControllerTest: XCTestCase {
    private let defaultDigitGroupSize = 2

    let tokenList = TokenList()
    let displayTime = DisplayTime(date: Date())

    lazy var testWindow: UIWindow = {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.makeKeyAndVisible()
        return window
    }()

    func emptyListViewModel() -> TokenList.ViewModel {
        return tokenList.viewModel(with: [], at: displayTime, digitGroupSize: defaultDigitGroupSize, canReorder: true, library: nil).viewModel
    }

    // Test that inserting a new token will produce the expected changes to the table view.
    func testTokenListInsertsNewToken() {
        // Set up a view controller with a mock table view.
        let initialViewModel = emptyListViewModel()
        let controller = TokenListViewController(viewModel: initialViewModel, dispatchAction: { _ in }, dispatchLibraryAction: { _ in })
        let tableView = MockTableView()
        controller.tableView = tableView

        // Update the view controller.
        let persistentTokens = mockPersistentTokens([
            ("Service", "email@example.com"),
        ])
        let (updatedViewModel, _) = tokenList.viewModel(with: persistentTokens,
                                                        at: displayTime,
                                                        digitGroupSize: defaultDigitGroupSize, canReorder: true, library: nil)
        controller.update(with: updatedViewModel)

        // Check the table view.
        let expectedChanges: [MockTableView.ChangeType] = [
            .beginUpdates,
            .insert(indexPath: IndexPath(row: 0, section: 0)),
            .endUpdates,
            .scroll(indexPath: IndexPath(row: 0, section: 0)),
        ]
        XCTAssertEqual(tableView.changes, expectedChanges)
    }

    // Test that updating an existing token will produce the expected changes to the table view.
    func testUpdatesExistingToken() {
        // Set up a view controller with a mock table view.
        let initialPersistentToken = mockPersistentToken(name: "account@example.com", issuer: "Issuer")
        let (initialTokenListViewModel, _) = tokenList.viewModel(with: [initialPersistentToken],
                                                                 at: displayTime,
                                                                 digitGroupSize: defaultDigitGroupSize, canReorder: true, library: nil)
        let controller = TokenListViewController(viewModel: initialTokenListViewModel, dispatchAction: { _ in }, dispatchLibraryAction: { _ in })
        let tableView = MockTableView()
        controller.tableView = tableView

        // Add the view controller to a test window so it will create cells as if it were visible.
        testWindow.rootViewController = controller

        // Update the view controller.
        let updatedPersistentToken = initialPersistentToken.updated(with: mockToken(name: "name", issuer: "issuer"))
        let (updatedTokenListViewModel, _) = tokenList.viewModel(with: [updatedPersistentToken],
                                                                 at: displayTime,
                                                                 digitGroupSize: defaultDigitGroupSize, canReorder: true, library: nil)
        controller.update(with: updatedTokenListViewModel)

        // Check the changes to the table view.
        // Updates to existing rows should be applied directly to the cells, without changing the table view.
        let expectedChanges: [MockTableView.ChangeType] = []
        XCTAssertEqual(tableView.changes, expectedChanges)

        // Check that the table view contains the expected cells.
        XCTAssertEqual(tableView.numberOfSections, 1)
        XCTAssertEqual(tableView.numberOfRows(inSection: 0), 1)
        let indexPath = IndexPath(row: 0, section: 0)
        XCTAssert(cellAt: indexPath, in: tableView, containsText: updatedPersistentToken.token.issuer)
        XCTAssert(cellAt: indexPath, in: tableView, containsText: updatedPersistentToken.token.name)
    }

    // Test that, while searching, a code change updates the visible results in place instead of reloading the table.
    func testSearchResultsUpdateInPlaceWhenOnlyCodesChange() {
        var searchList = TokenList()
        _ = searchList.update(with: .filter("Service"))
        let persistentTokens = mockPersistentTokens([
            ("Service", "first@example.com"),
            ("Service", "second@example.com"),
        ])
        let initialViewModel = searchList.viewModel(with: persistentTokens, at: displayTime,
                                                    digitGroupSize: defaultDigitGroupSize, canReorder: true, library: nil).viewModel
        let controller = TokenListViewController(viewModel: initialViewModel, dispatchAction: { _ in }, dispatchLibraryAction: { _ in })
        let tableView = MockTableView()
        controller.tableView = tableView
        testWindow.rootViewController = controller

        let reloadsBefore = tableView.reloadDataCount
        let nextPeriod = DisplayTime(date: displayTime.date.addingTimeInterval(30))
        controller.update(with: searchList.viewModel(with: persistentTokens, at: nextPeriod,
                                                     digitGroupSize: defaultDigitGroupSize, canReorder: true, library: nil).viewModel)
        XCTAssertEqual(tableView.reloadDataCount, reloadsBefore)
        XCTAssertEqual(tableView.changes, [])

        // Different results are shown with a single reload.
        _ = searchList.update(with: .filter("first"))
        controller.update(with: searchList.viewModel(with: persistentTokens, at: nextPeriod,
                                                     digitGroupSize: defaultDigitGroupSize, canReorder: true, library: nil).viewModel)
        XCTAssertEqual(tableView.reloadDataCount, reloadsBefore + 1)
        XCTAssertEqual(tableView.numberOfRows(inSection: 0), 1)
    }

    // Test that the view controller will display the expected number of rows and sections for a given view model.
    func testNumberOfRowsAndSection() {
        let persistentTokens = mockPersistentTokens([
            ("Service", "example@google.com"),
            ("Service", "username"),
        ])
        let (viewModel, _) = tokenList.viewModel(with: persistentTokens,
                                                 at: displayTime,
                                                 digitGroupSize: defaultDigitGroupSize, canReorder: true, library: nil)
        let controller = TokenListViewController(viewModel: viewModel, dispatchAction: { _ in }, dispatchLibraryAction: { _ in })
        addToTestViewHierarchy(controller)

        // Check that the table view contains the expected cells.
        XCTAssertEqual(controller.tableView.numberOfSections, 1)
        XCTAssertEqual(controller.tableView.numberOfRows(inSection: 0), viewModel.rowModels.count)
        let visibleCells = controller.tableView.visibleCells
        XCTAssertEqual(visibleCells.count, 2)
        for (rowModel, cell) in zip(viewModel.rowModels, visibleCells) {
            XCTAssert(cell, containsText: rowModel.issuer)
            XCTAssert(cell, containsText: rowModel.name)
        }
    }

    // MARK: Header and footer measured once rather than on every scroll frame

    private func listController(rows: Int) -> TokenListViewController {
        let tokens = mockPersistentTokens((0..<rows).map { ("Service \($0)", "user\($0)@example.com") })
        let viewModel = tokenList.viewModel(with: tokens, at: displayTime, digitGroupSize: defaultDigitGroupSize,
                                            canReorder: true, library: nil).viewModel
        let controller = TokenListViewController(viewModel: viewModel, dispatchAction: { _ in }, dispatchLibraryAction: { _ in })
        testWindow.rootViewController = controller
        controller.view.layoutIfNeeded()
        return controller
    }

    private func layOut(_ controller: TokenListViewController) {
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
    }

    private func assertFitted(_ accessory: UIView?, in table: UITableView,
                              file: StaticString = #filePath, line: UInt = #line) {
        guard let accessory else { return XCTFail("Missing header or footer", file: file, line: line) }
        let fitting = accessory.systemLayoutSizeFitting(CGSize(width: table.bounds.width, height: 0),
                                                        withHorizontalFittingPriority: .required,
                                                        verticalFittingPriority: .fittingSizeLevel)
        XCTAssertEqual(accessory.frame.height, ceil(fitting.height), accuracy: 0.5, file: file, line: line)
    }

    // Test that changing the text size, or turning on Bold Text, while the app is open re-measures the empty state.
    func testTextSettingChangesRemeasureLayout() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("Requires iOS 17 or later")
        }

        let controller = listController(rows: 0)
        let table: UITableView = controller.tableView
        let footerHeight = table.tableFooterView?.frame.height ?? 0
        assertFitted(table.tableFooterView, in: table)

        controller.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        layOut(controller)
        XCTAssertGreaterThan(table.tableFooterView?.frame.height ?? 0, footerHeight)
        assertFitted(table.tableFooterView, in: table)

        controller.traitOverrides.legibilityWeight = .bold
        layOut(controller)
        assertFitted(table.tableFooterView, in: table)

        controller.traitOverrides.preferredContentSizeCategory = .extraSmall
        layOut(controller)
        XCTAssertLessThan(table.tableFooterView?.frame.height ?? 0, footerHeight)
        assertFitted(table.tableFooterView, in: table)
    }

    // Test that a move the store refuses redraws the rows, so the table doesn't show a card twice, and that a
    // move that succeeds doesn't.
    func testFailedMoveRedrawsRows() {
        let tokens = mockPersistentTokens([("A", "a"), ("B", "b"), ("C", "c")])
        func viewModel(_ tokens: [PersistentToken]) -> TokenList.ViewModel {
            tokenList.viewModel(with: tokens, at: displayTime, digitGroupSize: defaultDigitGroupSize,
                                canReorder: true, library: nil).viewModel
        }
        var storeAcceptsMoves = false
        var controller: TokenListViewController!
        controller = TokenListViewController(viewModel: viewModel(tokens), dispatchAction: { action in
            guard storeAcceptsMoves, case let .moveToken(from, to) = action else { return }
            var moved = tokens
            moved.insert(moved.remove(at: from), at: to)
            controller.update(with: viewModel(moved))
        }, dispatchLibraryAction: { _ in })
        let table = MockTableView()
        controller.tableView = table
        testWindow.rootViewController = controller

        func reloadsAfterMoving() -> Int {
            let before = table.reloadDataCount
            controller.tableView(table, moveRowAt: IndexPath(row: 0, section: 0), to: IndexPath(row: 2, section: 0))
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            return table.reloadDataCount - before
        }
        XCTAssertEqual(reloadsAfterMoving(), 1)
        storeAcceptsMoves = true
        XCTAssertEqual(reloadsAfterMoving(), 0)
    }
}

func XCTAssert(_ cell: UITableViewCell, containsText expectedText: String,
               file: StaticString = #file, line: UInt = #line) {
    func labels(in view: UIView) -> [String] {
        if let text = (view as? UILabel)?.text {
            return [text]
        }
        return view.subviews.flatMap(labels(in:))
    }

    let textInCellLabels = labels(in: cell.contentView)
    XCTAssert(textInCellLabels.contains(expectedText), "Expected \(textInCellLabels) to contain \"\(expectedText)\"",
              file: file, line: line)
}

func XCTAssert(cellAt indexPath: IndexPath, in tableView: UITableView, containsText expectedText: String,
               file: StaticString = #file, line: UInt = #line) {
    guard let cell = tableView.cellForRow(at: indexPath) else {
        XCTFail("Expected cell at index path \(indexPath)", file: file, line: line)
        return
    }
    XCTAssert(cell, containsText: expectedText, file: file, line: line)
}
