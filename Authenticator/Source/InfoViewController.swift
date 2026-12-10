//
//  InfoViewController.swift
//  Authenticator
//
//  Copyright (c) 2017-2018 Authenticator authors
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

/// Shows an `Info` page as native text in a scrolling text view.
final class InfoViewController: UIViewController, UITextViewDelegate {
    private var viewModel: Info.ViewModel
    private let dispatchAction: (Info.Effect) -> Void
    private let textView = UITextView()

    // MARK: Initialization

    init(viewModel: Info.ViewModel, dispatchAction: @escaping (Info.Effect) -> Void) {
        self.viewModel = viewModel
        self.dispatchAction = dispatchAction
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(with viewModel: Info.ViewModel) {
        let changed = viewModel.title != self.viewModel.title || viewModel.blocks != self.viewModel.blocks
        self.viewModel = viewModel
        if changed, isViewLoaded { applyViewModel() }
    }

    // MARK: View Lifecycle

    override func loadView() {
        textView.isEditable = false
        textView.isSelectable = true
        textView.dataDetectorTypes = []
        textView.backgroundColor = .canvas
        textView.alwaysBounceVertical = true
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 32, right: 16)
        textView.linkTextAttributes = [.foregroundColor: UIColor.authenticatorAccent]
        textView.delegate = self
        textView.accessibilityIdentifier = "info-text"
        view = textView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        applyViewModel()
        NotificationCenter.default.addObserver(self, selector: #selector(textSizeChanged),
                                               name: UIContentSizeCategory.didChangeNotification, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Pushed inside Settings, the Back button is enough. As a modal, the page needs a Close button.
        let root = navigationController?.viewControllers.first
        let pushedInSettings = root is TokenListViewController || root is LibraryViewController
        if !pushedInSettings, navigationItem.rightBarButtonItem == nil {
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self,
                                                                action: #selector(done))
        }
    }

    private func applyViewModel() {
        title = viewModel.title
        textView.attributedText = Self.render(viewModel.blocks)
    }

    @objc
    private func textSizeChanged() {
        applyViewModel()
    }

    // MARK: Target Actions

    @objc
    func done() {
        dispatchAction(.done)
    }

    // MARK: Links open in Safari

    @available(iOS 17.0, *)
    func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
        guard case .link(let url) = textItem.content else {
            return defaultAction
        }
        return UIAction { [weak self] _ in self?.dispatchAction(.openURL(url)) }
    }

    func textView(_ textView: UITextView, shouldInteractWith url: URL, in characterRange: NSRange,
                  interaction: UITextItemInteraction) -> Bool {
        dispatchAction(.openURL(url))
        return false
    }

    // MARK: Rendering

    static func render(_ blocks: [Info.Block]) -> NSAttributedString {
        let output = NSMutableAttributedString()
        let body = UIFont.preferredFont(forTextStyle: .body)
        let notice = UIFont.preferredFont(forTextStyle: .footnote)

        func style(spacingBefore: CGFloat, spacingAfter: CGFloat, indent: CGFloat = 0) -> NSParagraphStyle {
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacingBefore = spacingBefore
            paragraph.paragraphSpacing = spacingAfter
            paragraph.lineHeightMultiple = 1.12
            if indent > 0 {
                paragraph.headIndent = indent
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            }
            return paragraph
        }

        func append(_ text: String, font: UIFont, color: UIColor, paragraph: NSParagraphStyle,
                    extra: [NSAttributedString.Key: Any] = [:]) {
            if output.length > 0 { output.append(NSAttributedString(string: "\n")) }
            let start = output.length
            output.append(inline(text, font: font, color: color))
            var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraph]
            attributes.merge(extra) { $1 }
            output.addAttributes(attributes, range: NSRange(location: start, length: output.length - start))
        }

        for (index, block) in blocks.enumerated() {
            let first = index == 0
            switch block {
            case let .heading(text, link):
                var extra: [NSAttributedString.Key: Any] = [.accessibilityTextHeadingLevel: 2]
                if let link { extra[.link] = link }
                append(text, font: .rounded(.title3, weight: .semibold), color: .label,
                       paragraph: style(spacingBefore: first ? 0 : 18, spacingAfter: 6), extra: extra)
            case .text(let text):
                append(text, font: body, color: .label, paragraph: style(spacingBefore: 0, spacingAfter: 12))
            case .notice(let text):
                append(text, font: notice, color: .secondaryLabel, paragraph: style(spacingBefore: 0, spacingAfter: 10))
            case .bullets(let items):
                for item in items {
                    append("•\t" + item, font: body, color: .label,
                           paragraph: style(spacingBefore: 0, spacingAfter: 8, indent: 20))
                }
            }
        }
        return output
    }

    /// Renders inline Markdown (bold and links) in the given font and color.
    private static func inline(_ text: String, font: UIFont, color: UIColor) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        }
        let result = NSMutableAttributedString()
        for run in parsed.runs {
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true,
               let bold = font.fontDescriptor.withSymbolicTraits(.traitBold) {
                attributes[.font] = UIFont(descriptor: bold, size: 0)
            }
            if let link = run.link { attributes[.link] = link }
            result.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
        }
        return result
    }
}
