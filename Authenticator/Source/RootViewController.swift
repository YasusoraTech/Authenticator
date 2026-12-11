//
//  RootViewController.swift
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

class AuthenticatorNavigationController: UINavigationController {
    // Every pushed screen shows the same arrow-only Back button, whatever the previous screen is called.
    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        topViewController?.navigationItem.backButtonDisplayMode = .minimal
        super.pushViewController(viewController, animated: animated)
    }

    override func setViewControllers(_ viewControllers: [UIViewController], animated: Bool) {
        viewControllers.forEach { $0.navigationItem.backButtonDisplayMode = .minimal }
        super.setViewControllers(viewControllers, animated: animated)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationBar.tintColor = .authenticatorAccent
        view.backgroundColor = .canvas

        let title: [NSAttributedString.Key: Any] = [.font: UIFont.rounded(.headline, weight: .semibold)]
        let largeTitle: [NSAttributedString.Key: Any] = [.font: UIFont.rounded(.largeTitle, weight: .bold)]

        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithDefaultBackground()
        scrolled.titleTextAttributes = title
        scrolled.largeTitleTextAttributes = largeTitle
        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        edge.titleTextAttributes = title
        edge.largeTitleTextAttributes = largeTitle
        navigationBar.standardAppearance = scrolled
        navigationBar.compactAppearance = scrolled
        navigationBar.scrollEdgeAppearance = edge
        navigationBar.compactScrollEdgeAppearance = edge

        let toolbarAppearance = UIToolbarAppearance()
        toolbarAppearance.configureWithTransparentBackground()
        toolbar.standardAppearance = toolbarAppearance
        toolbar.scrollEdgeAppearance = toolbarAppearance
        toolbar.compactAppearance = toolbarAppearance
    }
}

class RootViewController: AuthenticatorNavigationController {
    private var currentViewModel: Root.ViewModel

    private var tokenListViewController: TokenListViewController
    private var modalNavController: UINavigationController?

    private let dispatchAction: (Root.Action) -> Void

    init(viewModel: Root.ViewModel, dispatchAction: @escaping (Root.Action) -> Void,
         dispatchLibraryAction: @escaping (TokenLibraryAction) -> Void) {
        self.currentViewModel = viewModel
        self.dispatchAction = dispatchAction
        tokenListViewController = TokenListViewController(
            viewModel: viewModel.tokenList,
            dispatchAction: compose(Root.Action.tokenListAction, dispatchAction),
            dispatchLibraryAction: dispatchLibraryAction
        )

        super.init(nibName: nil, bundle: nil)
        self.viewControllers = [tokenListViewController]
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationBar.prefersLargeTitles = true
    }

    private func presentViewControllers(_ viewControllersToPresent: [UIViewController]) {
        // If there is currently no modal, create one.
        guard let navController = modalNavController else {
            let navController = AuthenticatorNavigationController()
            // On iPad and iPhone Duo open, a centred sheet instead of filling the whole screen. It can't be
            // swiped away, because closing goes through the form's own Cancel and Done buttons.
            let regular = traitCollection.horizontalSizeClass == .regular
            navController.modalPresentationStyle = regular ? .formSheet : .fullScreen
            navController.isModalInPresentation = regular
            navController.delegate = self
            navController.setViewControllers(viewControllersToPresent, animated: false)
            present(navController, animated: true)
            modalNavController = navController
            return
        }
        // If the current modal already contains the correct view controller, do nothing.
        guard navController.viewControllers != viewControllersToPresent else {
            return
        }
        // Present the desired view controller.
        navController.setViewControllers(viewControllersToPresent, animated: true)
    }

    private func dismissViewController() {
        guard let modal = modalNavController else {
            return
        }
        modalNavController = nil
        modal.dismiss(animated: true)
    }
}

protocol ModelBased {
    associatedtype ViewModel
    associatedtype Action

    init(viewModel: ViewModel, dispatchAction: @escaping (Action) -> Void)
    func update(with viewModel: ViewModel)
}

typealias ModelBasedViewController = UIViewController & ModelBased

extension TokenScannerViewController: ModelBased {}
extension TokenFormViewController: ModelBased {}
extension InfoListViewController: ModelBased {}
extension InfoViewController: ModelBased {}
extension DisplayOptionsViewController: ModelBased {}

private func reify<ViewController: ModelBasedViewController>(_ existingViewController: UIViewController?, viewModel: ViewController.ViewModel, dispatchAction: @escaping (ViewController.Action) -> Void) -> ViewController {
    if let viewController = existingViewController as? ViewController {
        viewController.update(with: viewModel)
        return viewController
    } else {
        let viewController = ViewController(
            viewModel: viewModel,
            dispatchAction: dispatchAction
        )
        return viewController
    }
}

extension RootViewController {
    /// Shows or hides the row of view chips; hidden while the sidebar lists the views.
    func setShowsViewChips(_ shows: Bool) {
        tokenListViewController.showsViewChips = shows
    }

    func updateLibrary(_ library: TokenLibrary, selection: TokenSelection, digitGroupSize: Int, appLock: AppLockSetting?) {
        tokenListViewController.updateLibrary(library, selection: selection, digitGroupSize: digitGroupSize, appLock: appLock)
    }

    func update(with viewModel: Root.ViewModel) {
        tokenListViewController.update(with: viewModel.tokenList)

        switch viewModel.modal {
        case .none:
            dismissViewController()

        case .scanner(let scannerViewModel):
            presentViewModel(scannerViewModel,
                             using: TokenScannerViewController.self,
                             actionTransform: Root.Action.tokenScannerAction)

        case .entryForm(let formViewModel):
            presentViewModel(formViewModel,
                             using: TokenFormViewController.self,
                             actionTransform: Root.Action.tokenEntryFormAction)

        case .editForm(let formViewModel):
            presentViewModel(formViewModel,
                             using: TokenFormViewController.self,
                             actionTransform: Root.Action.tokenEditFormAction)

        case let .menu(menuViewModel):
            switch menuViewModel.child {
            case .info(let infoViewModel):
                presentViewModels(menuViewModel.infoList,
                                  using: InfoListViewController.self,
                                  actionTransform: compose(Menu.Action.infoListEffect, Root.Action.menuAction),
                                  and: infoViewModel,
                                  using: InfoViewController.self,
                                  actionTransform: compose(Menu.Action.infoEffect, Root.Action.menuAction))

            case .displayOptions(let displayOptionsViewModel):
                presentViewModels(menuViewModel.infoList,
                                  using: InfoListViewController.self,
                                  actionTransform: compose(Menu.Action.infoListEffect, Root.Action.menuAction),
                                  and: displayOptionsViewModel,
                                  using: DisplayOptionsViewController.self,
                                  actionTransform: compose(Menu.Action.displayOptionsEffect, Root.Action.menuAction))

            case .none:
                presentViewModel(menuViewModel.infoList,
                                 using: InfoListViewController.self,
                                 actionTransform: compose(Menu.Action.infoListEffect, Root.Action.menuAction))
            }
        }
        currentViewModel = viewModel
    }

    private func presentViewModel<ViewController: ModelBasedViewController>(_ viewModel: ViewController.ViewModel, using _: ViewController.Type, actionTransform: @escaping ((ViewController.Action) -> Root.Action)) {
        let tagPickerIsOpen = modalNavController?.topViewController is TokenTagPicker
        let existing = tagPickerIsOpen ? modalNavController?.viewControllers.first : modalNavController?.topViewController
        let viewController: ViewController = reify(
            existing,
            viewModel: viewModel,
            dispatchAction: compose(actionTransform, dispatchAction)
        )
        if !tagPickerIsOpen || existing !== viewController {
            presentViewControllers([viewController])
        }
    }

    // swiftlint:disable:next function_parameter_count
    private func presentViewModels<A: ModelBasedViewController, B: ModelBasedViewController>(
        _ viewModelA: A.ViewModel, using _: A.Type, actionTransform actionTransformA: @escaping ((A.Action) -> Root.Action),
        and viewModelB: B.ViewModel, using _: B.Type, actionTransform actionTransformB: @escaping ((B.Action) -> Root.Action)) {
        let viewControllerA: A = reify(
            modalNavController?.viewControllers.first,
            viewModel: viewModelA,
            dispatchAction: compose(actionTransformA, dispatchAction)
        )
        let viewControllerB: B = reify(
            modalNavController?.topViewController,
            viewModel: viewModelB,
            dispatchAction: compose(actionTransformB, dispatchAction)
        )
        presentViewControllers([viewControllerA, viewControllerB])
    }
}

private func compose<A, B, C>(_ transform: @escaping (A) -> B, _ handler: @escaping (B) -> C) -> (A) -> C {
    return { handler(transform($0)) }
}

extension RootViewController: UINavigationControllerDelegate {
    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        if case .menu(let menu) = currentViewModel.modal,
            viewController is InfoListViewController {
            switch menu.child {
            case .info:
                // If the current modal state is the menu with an Info child, and the just-shown view controller is
                // an InfoList, then the user has popped the Info view controller.
                dispatchAction(.menuAction(.dismissInfo))
            case .displayOptions:
                // If the current modal state is the menu with a DisplayOptions child, and the just-shown view
                // controller is an InfoList, then the user has popped the DisplayOptions view controller.
                dispatchAction(.menuAction(.dismissDisplayOptions))
            default:
                break
            }
        }
    }
}
