//
//  EmptyStateView.swift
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

/// The account list's footer when there's nothing to show: an icon, a title and an optional message.
final class EmptyStateView: UIView {
    private let icon = UIImageView()
    private let title = UILabel()
    private let message = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        icon.image = UIImage(systemName: "key.viewfinder",
                             withConfiguration: UIImage.SymbolConfiguration(pointSize: 44, weight: .light))
        icon.tintColor = .authenticatorAccent
        icon.contentMode = .center
        title.font = .rounded(.title2, weight: .bold)
        title.adjustsFontForContentSizeCategory = true
        title.accessibilityTraits.insert(.header)
        title.textAlignment = .center
        title.numberOfLines = 0
        message.font = .preferredFont(forTextStyle: .body)
        message.adjustsFontForContentSizeCategory = true
        message.textColor = .secondaryLabel
        message.textAlignment = .center
        message.numberOfLines = 0

        let content = UIStackView(arrangedSubviews: [icon, title, message])
        content.axis = .vertical
        content.spacing = 10
        content.setCustomSpacing(18, after: icon)
        content.alignment = .center
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: 56, leading: 36, bottom: 24, trailing: 36)
        insetsLayoutMarginsFromSafeArea = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        // Below required: the table first installs this footer at zero height, before it is measured and resized.
        let contentBottom = content.bottomAnchor.constraint(equalTo: layoutMarginsGuide.bottomAnchor)
        contentBottom.priority = .required - 1
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: layoutMarginsGuide.topAnchor),
            contentBottom,
            content.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(symbol: String, title text: String, message details: String?) {
        icon.image = UIImage(systemName: symbol)
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .light)
        title.text = text
        message.text = details
        message.isHidden = details == nil
    }
}
