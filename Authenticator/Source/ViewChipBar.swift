//
//  ViewChipBar.swift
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

/// A horizontally scrolling row of capsule buttons: All, then each tag, then each saved filter.
final class ViewChipBar: UIView {
    var onSelect: ((TokenSelection) -> Void)?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private var rendered: (TokenLibrary, TokenSelection)?
    private weak var pendingScrollTarget: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)
        let content = scrollView.contentLayoutGuide
        // Below required: the table first installs this header at zero height, before it is measured and resized.
        let scrollBottom = scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
        scrollBottom.priority = .required - 1
        NSLayoutConstraint.activate([
            // The safe area keeps the chips clear of side strips, such as iPhone Duo's when closed.
            scrollView.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            scrollBottom,
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
        accessibilityContainerType = .semanticGroup
        accessibilityLabel = "Views"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(library: TokenLibrary, selection: TokenSelection) {
        if let rendered, rendered.0 == library, rendered.1 == selection {
            return
        }
        rendered = (library, selection)
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        var selectedChip: UIView?
        for view in library.views {
            let isSelected = view.selection == selection
            let chip = makeChip(title: view.title, icon: view.selection.chipIcon, selected: isSelected,
                                iconColor: tagColor(view.selection, in: library)) { [weak self] in
                self?.onSelect?(view.selection)
            }
            stack.addArrangedSubview(chip)
            if isSelected { selectedChip = chip }
        }

        if selectedChip === stack.arrangedSubviews.first {
            // "All" is selected, so show the row from its start.
            scrollView.contentOffset.x = 0
        } else {
            pendingScrollTarget = selectedChip
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let target = pendingScrollTarget, scrollView.bounds.width > 0 else {
            return
        }
        pendingScrollTarget = nil
        scrollView.layoutIfNeeded()
        let visible = target.frame.insetBy(dx: -16, dy: 0)
        if visible.minX < scrollView.contentOffset.x || visible.maxX > scrollView.contentOffset.x + scrollView.bounds.width {
            scrollView.scrollRectToVisible(visible, animated: false)
        }
    }

    private func tagColor(_ selection: TokenSelection, in library: TokenLibrary) -> UIColor? {
        guard case .tag(let id) = selection, let tag = library.tags.first(where: { $0.id == id }) else {
            return nil
        }
        return .tag(tag.colorKey)
    }

    private func makeChip(title: String, icon: String?, selected: Bool, iconColor: UIColor? = nil,
                          action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        if let icon {
            var image = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(scale: .small))
            if let iconColor, !selected { image = image?.withTintColor(iconColor, renderingMode: .alwaysOriginal) }
            config.image = image
        }
        config.imagePadding = 5
        config.cornerStyle = .capsule
        config.titleLineBreakMode = .byTruncatingTail
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        config.baseBackgroundColor = selected ? .authenticatorAccent : .chip
        config.baseForegroundColor = selected ? .onAccent : .label
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.rounded(.subheadline, weight: selected ? .bold : .semibold)
            return attributes
        }
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
        button.accessibilityLabel = title
        if selected { button.accessibilityTraits.insert(.selected) }
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        return button
    }
}

extension TokenSelection {
    var isTag: Bool {
        if case .tag = self {
            return true
        }
        return false
    }

    var chipIcon: String? {
        switch self {
        case .all:
            return nil
        case .tag:
            return "number"
        case .filter:
            return "line.3.horizontal.decrease"
        }
    }
}
