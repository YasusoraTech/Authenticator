//
//  SplitLayoutViewController.swift
//  Authenticator
//
//  Copyright (c) 2026 Authenticator authors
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

/// The window's root. In compact width (iPhone, iPhone Duo closed, narrow iPad Split View) it shows only the
/// accounts, with the row of view chips. In regular width (iPad, iPhone Duo open) the views (All Accounts,
/// tags and saved filters) stay visible in a sidebar on the left, and the chip row is hidden.
final class SplitLayoutViewController: UIViewController {
    private static let sidebarWidth: CGFloat = 320

    private let main: RootViewController
    private let sidebar: LibraryViewController
    private let sidebarNavigation: AuthenticatorNavigationController
    private let divider = UIView()
    private var showsSidebar: Bool?
    private var sidebarLayout: [NSLayoutConstraint] = []
    private var fullWidthLayout: [NSLayoutConstraint] = []

    init(main: RootViewController, sidebar: LibraryViewController) {
        self.main = main
        self.sidebar = sidebar
        sidebarNavigation = AuthenticatorNavigationController(rootViewController: sidebar)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .canvas
        sidebarNavigation.navigationBar.prefersLargeTitles = true
        divider.backgroundColor = .cardBorder

        for child in [sidebarNavigation, main] as [UIViewController] {
            addChild(child)
            child.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child.view)
            child.didMove(toParent: self)
        }
        divider.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(divider)

        let sidebarView = sidebarNavigation.view!
        let mainView = main.view!
        NSLayoutConstraint.activate([
            sidebarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sidebarView.topAnchor.constraint(equalTo: view.topAnchor),
            sidebarView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sidebarView.widthAnchor.constraint(equalToConstant: Self.sidebarWidth),
            divider.leadingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            divider.topAnchor.constraint(equalTo: view.topAnchor),
            divider.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            mainView.topAnchor.constraint(equalTo: view.topAnchor),
            mainView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            mainView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        sidebarLayout = [mainView.leadingAnchor.constraint(equalTo: divider.trailingAnchor)]
        fullWidthLayout = [mainView.leadingAnchor.constraint(equalTo: view.leadingAnchor)]
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let regular = traitCollection.horizontalSizeClass == .regular
        guard regular != showsSidebar else {
            return
        }
        showsSidebar = regular
        NSLayoutConstraint.deactivate(regular ? fullWidthLayout : sidebarLayout)
        NSLayoutConstraint.activate(regular ? sidebarLayout : fullWidthLayout)
        sidebarNavigation.view.isHidden = !regular
        divider.isHidden = !regular
        main.setShowsViewChips(!regular)
    }

    /// Refreshes the sidebar after the library, the current view or a setting changes.
    func updateSidebar(library: TokenLibrary, selection: TokenSelection, digitGroupSize: Int, appLock: AppLockSetting?) {
        sidebar.update(library: library, selection: selection, digitGroupSize: digitGroupSize, appLock: appLock)
    }

    override var childForStatusBarStyle: UIViewController? {
        main
    }
}
