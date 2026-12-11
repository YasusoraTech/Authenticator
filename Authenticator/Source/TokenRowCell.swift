//
//  TokenRowCell.swift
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

/// A token shown as a card: a monogram and account name on top, the code in large monospaced
/// digits, optional tag pills, and a countdown bar that drains along the bottom edge.
final class TokenRowCell: UITableViewCell {
    private static let maximumCardWidth: CGFloat = 680

    var dispatchAction: ((TokenRowModel.Action) -> Void)?
    /// Builds the long-press menu for this card.
    var menuProvider: (() -> UIMenu?)?
    private var rowModel: TokenRowModel?

    let card = UIView()
    private let monogram = UILabel()
    private let serviceLabel = UILabel()
    private let accountLabel = UILabel()
    private let passwordLabel = UILabel()
    private let copiedLabel = UILabel()
    private let tagRow = UIStackView()
    private let primaryButton = UIButton(type: .custom)
    private let nextPasswordButton = UIButton(type: .system)
    private let countdown = CountdownBarView(frame: .zero)
    private let header = UIStackView()
    private let codeRow = UIStackView()
    private let body = UIStackView()

    override init(style: CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        configureCell()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureCell()
    }

    // MARK: Layout

    private func configureCell() {
        backgroundColor = .clear
        selectionStyle = .none
        clipsToBounds = false
        contentView.clipsToBounds = false

        card.backgroundColor = .card
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1 / UIScreen.main.scale
        card.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(card)

        configureHeader()
        configureNextButton()
        configureCodeRow()
        layOutCard()
        card.addInteraction(UIContextMenuInteraction(delegate: self))
        updateBorder()
        updateLayout()
    }

    private func configureHeader() {
        monogram.font = .rounded(.headline, weight: .bold)
        monogram.adjustsFontForContentSizeCategory = true
        monogram.textAlignment = .center
        monogram.textColor = .white
        monogram.layer.cornerRadius = 12
        monogram.layer.cornerCurve = .continuous
        monogram.layer.masksToBounds = true
        monogram.isAccessibilityElement = false
        monogram.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            monogram.widthAnchor.constraint(equalToConstant: 38),
            monogram.heightAnchor.constraint(equalToConstant: 38),
        ])

        serviceLabel.font = .rounded(.headline, weight: .semibold)
        serviceLabel.adjustsFontForContentSizeCategory = true
        serviceLabel.textColor = .label
        serviceLabel.numberOfLines = 1
        serviceLabel.lineBreakMode = .byTruncatingMiddle
        accountLabel.font = .preferredFont(forTextStyle: .subheadline)
        accountLabel.adjustsFontForContentSizeCategory = true
        accountLabel.textColor = .secondaryLabel
        accountLabel.lineBreakMode = .byTruncatingMiddle
        serviceLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        accountLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let names = UIStackView(arrangedSubviews: [serviceLabel, accountLabel])
        names.axis = .vertical
        names.spacing = 1

        header.addArrangedSubview(monogram)
        header.addArrangedSubview(names)
        header.alignment = .center
        header.spacing = 12
        header.accessibilityElementsHidden = true
    }

    private func configureNextButton() {
        var next = UIButton.Configuration.filled()
        next.image = UIImage(systemName: "arrow.clockwise",
                             withConfiguration: UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .medium))
        next.title = "Next code"
        next.imagePadding = 6
        next.cornerStyle = .capsule
        next.baseBackgroundColor = .chip
        next.baseForegroundColor = .authenticatorAccent
        next.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 14)
        next.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.rounded(.subheadline, weight: .semibold)
            return attributes
        }
        nextPasswordButton.configuration = next
        nextPasswordButton.accessibilityLabel = "Next code"
        nextPasswordButton.accessibilityHint = "Advances this token’s counter."
        nextPasswordButton.addTarget(self, action: #selector(generateNextPassword), for: .touchUpInside)
        nextPasswordButton.setContentHuggingPriority(.required, for: .horizontal)
        nextPasswordButton.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    private func configureCodeRow() {
        let codeFont = UIFont.monospacedSystemFont(ofSize: 36, weight: .semibold)
        passwordLabel.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: codeFont, maximumPointSize: 64)
        passwordLabel.adjustsFontForContentSizeCategory = true
        passwordLabel.adjustsFontSizeToFitWidth = true
        passwordLabel.minimumScaleFactor = 0.5
        passwordLabel.textColor = .code
        passwordLabel.accessibilityElementsHidden = true

        copiedLabel.text = "Copied"
        copiedLabel.font = .rounded(.title3, weight: .semibold)
        copiedLabel.adjustsFontForContentSizeCategory = true
        copiedLabel.textColor = .authenticatorAccent
        copiedLabel.alpha = 0
        copiedLabel.isAccessibilityElement = false
        copiedLabel.translatesAutoresizingMaskIntoConstraints = false

        tagRow.axis = .horizontal
        tagRow.spacing = 6
        tagRow.alignment = .leading
        tagRow.accessibilityElementsHidden = true
        tagRow.accessibilityIdentifier = "token-tags"

        passwordLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        [passwordLabel, nextPasswordButton].forEach(codeRow.addArrangedSubview)
        codeRow.alignment = .center
        codeRow.spacing = 12
    }

    private func layOutCard() {
        countdown.heightAnchor.constraint(equalToConstant: 4).isActive = true

        [header, codeRow, tagRow, countdown].forEach(body.addArrangedSubview)
        body.axis = .vertical
        body.spacing = 10
        body.setCustomSpacing(14, after: tagRow)
        body.alignment = .fill
        body.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(body)
        card.addSubview(copiedLabel)

        primaryButton.addTarget(self, action: #selector(activateToken), for: .touchUpInside)
        primaryButton.addTarget(self, action: #selector(pressDown), for: [.touchDown, .touchDragEnter])
        primaryButton.addTarget(self, action: #selector(pressUp), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        primaryButton.translatesAutoresizingMaskIntoConstraints = false
        // The whole card is one button; the counter button sits visually inside it and is
        // given touches first in hitTest(_:with:).
        card.addSubview(primaryButton)

        let margins = contentView.safeAreaLayoutGuide
        let fullWidth = card.widthAnchor.constraint(equalTo: margins.widthAnchor, constant: -32)
        fullWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            // On wide screens the cards form a centered column instead of stretching edge to edge.
            card.leadingAnchor.constraint(greaterThanOrEqualTo: margins.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(lessThanOrEqualTo: margins.trailingAnchor, constant: -16),
            card.centerXAnchor.constraint(equalTo: margins.centerXAnchor),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: Self.maximumCardWidth),
            fullWidth,
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),

            body.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            body.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            body.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            body.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),

            copiedLabel.leadingAnchor.constraint(equalTo: passwordLabel.leadingAnchor),
            copiedLabel.centerYAnchor.constraint(equalTo: passwordLabel.centerYAnchor),

            primaryButton.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            primaryButton.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            primaryButton.topAnchor.constraint(equalTo: card.topAnchor),
            primaryButton.bottomAnchor.constraint(equalTo: card.bottomAnchor),

            nextPasswordButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
        ])
    }

    private func updateLayout() {
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        header.axis = stacked ? .vertical : .horizontal
        header.alignment = stacked ? .leading : .center
    }

    private func updateBorder() {
        card.layer.borderColor = UIColor.cardBorder.resolvedColor(with: traitCollection).cgColor
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            updateLayout()
        }
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            updateBorder()
        }
    }
}

// MARK: Update
extension TokenRowCell {
    func update(with rowModel: TokenRowModel) {
        let previous = self.rowModel
        self.rowModel = rowModel
        let service = rowModel.issuer.isEmpty ? rowModel.name : rowModel.issuer
        serviceLabel.text = service.isEmpty ? "Unnamed token" : service
        accountLabel.text = rowModel.issuer.isEmpty ? nil : rowModel.name
        accountLabel.isHidden = accountLabel.text?.isEmpty != false
        passwordLabel.text = rowModel.password

        let initial = service.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "#"
        monogram.text = initial
        monogram.backgroundColor = .monogram(for: service)

        if previous?.tagNames != rowModel.tagNames || previous?.tagColors != rowModel.tagColors {
            updateTags(rowModel.tagNames, colors: rowModel.tagColors)
        }
        if let timing = rowModel.timing, timing != previous?.timing || previous?.identifier != rowModel.identifier {
            countdown.update(with: timing)
        }
        if previous?.identifier != rowModel.identifier || previous?.password != rowModel.password {
            copiedLabel.layer.removeAllAnimations()
            copiedLabel.alpha = 0
            passwordLabel.alpha = isEditing ? 0.35 : 1
        }
        updateEditingAppearance()
    }

    private func updateTags(_ names: [String], colors: [String]) {
        tagRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let shown = Array(zip(names, colors).prefix(3))
        for (name, color) in shown { tagRow.addArrangedSubview(pill(name, color: .tag(color))) }
        if names.count > shown.count { tagRow.addArrangedSubview(pill("+\(names.count - shown.count)", color: nil)) }
        tagRow.addArrangedSubview(UIView())
        tagRow.isHidden = names.isEmpty
        body.setCustomSpacing(names.isEmpty ? 14 : 4, after: codeRow)
    }

    private func pill(_ text: String, color: UIColor?) -> UIView {
        var config = UIButton.Configuration.filled()
        config.title = text
        if color != nil {
            config.image = UIImage(systemName: "number", withConfiguration: UIImage.SymbolConfiguration(scale: .small))
        }
        config.imagePadding = 3
        config.cornerStyle = .capsule
        config.baseBackgroundColor = color?.withAlphaComponent(0.14) ?? .chip
        config.baseForegroundColor = color ?? .secondaryLabel
        config.contentInsets = NSDirectionalEdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 9)
        config.titleLineBreakMode = .byTruncatingTail
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.rounded(.caption1, weight: .medium)
            return attributes
        }
        let view = UIButton(configuration: config)
        view.isUserInteractionEnabled = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        updateEditingAppearance()
    }

    private func updateEditingAppearance() {
        showsReorderControl = isEditing && rowModel?.canReorder == true
        let showsNext = !isEditing && rowModel?.showsButton == true
        nextPasswordButton.isHidden = !showsNext
        nextPasswordButton.isAccessibilityElement = showsNext
        countdown.isHidden = rowModel?.timing == nil
        countdown.alpha = isEditing ? 0.3 : 1
        passwordLabel.alpha = isEditing ? 0.35 : 1
        let names = rowModel?.tagNames ?? []
        let tags = names.isEmpty ? nil : "Tags: " + names.joined(separator: ", ")
        primaryButton.accessibilityLabel = [serviceLabel.text, accountLabel.text, tags]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
        primaryButton.accessibilityValue = isEditing ? nil : rowModel?.password
            .filter { !$0.isWhitespace }
            .map(String.init)
            .joined(separator: " ")
        primaryButton.accessibilityHint = isEditing ? "Edit token." : "Copies this code."
        accessibilityElements = showsNext ? [primaryButton, nextPasswordButton] : [primaryButton]
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !nextPasswordButton.isHidden, nextPasswordButton.window != nil,
           nextPasswordButton.point(inside: convert(point, to: nextPasswordButton), with: event) {
            return nextPasswordButton
        }
        return super.hitTest(point, with: event)
    }

    // MARK: Actions

    @objc
    private func pressDown() {
        // A tap copies the code and plays a haptic; warm up the engine now so it lands with the tap.
        if !isEditing { Haptics.prepare() }
        UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.card.transform = CGAffineTransform(scaleX: 0.975, y: 0.975)
        }
    }

    @objc
    func pressUp() {
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.card.transform = .identity
        }
    }

    @objc
    private func activateToken() {
        guard let rowModel else {
            return
        }
        if isEditing {
            dispatchAction?(rowModel.editAction)
            return
        }
        showCopied()
        dispatchAction?(rowModel.selectAction)
    }

    private func showCopied() {
        guard !UIAccessibility.isVoiceOverRunning else {
            return
        }
        passwordLabel.layer.removeAllAnimations()
        copiedLabel.layer.removeAllAnimations()
        UIView.animate(withDuration: 0.15) {
            self.passwordLabel.alpha = 0
            self.copiedLabel.alpha = 1
        } completion: { _ in
            UIView.animate(withDuration: 0.25, delay: 0.9, options: [.beginFromCurrentState]) {
                self.passwordLabel.alpha = self.isEditing ? 0.35 : 1
                self.copiedLabel.alpha = 0
            }
        }
    }

    @objc
    private func generateNextPassword() {
        if let action = rowModel?.buttonAction {
            dispatchAction?(action)
        }
    }
}
