//
//  TagEditorViewController.swift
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

/// A full-screen editor for a tag's name and color, with a live preview of the tag.
final class TagEditorViewController: UIViewController, UITextFieldDelegate {
    private let isNew: Bool
    private var selectedColor: String
    private let onSave: (String, String) throws -> Void

    private let preview = UIButton(configuration: .filled())
    private let nameField = UITextField()
    private let errorLabel = UILabel()
    private var swatches: [UIButton] = []
    private let scrollView = UIScrollView()

    init(tag: TokenTag?, suggestedName: String?, onSave: @escaping (_ name: String, _ color: String) throws -> Void) {
        isNew = tag == nil
        selectedColor = tag?.colorKey ?? TagPalette.automaticKey(for: suggestedName ?? UUID().uuidString)
        self.onSave = onSave
        super.init(nibName: nil, bundle: nil)
        nameField.text = tag?.name ?? suggestedName
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = isNew ? "New Tag" : "Edit Tag"
        view.backgroundColor = .canvas
        view.tintColor = .authenticatorAccent
        navigationItem.largeTitleDisplayMode = .never
        let save = UIBarButtonItem(title: isNew ? "Add" : "Save", style: .plain, target: self, action: #selector(save))
        save.accessibilityLabel = isNew ? "Add Tag" : "Save Tag"
        navigationItem.rightBarButtonItem = save

        let content = UIStackView(arrangedSubviews: [makePreview(), makeNameCard(), makeColorCard()])
        content.axis = .vertical
        content.spacing = 16
        content.setCustomSpacing(24, after: content.arrangedSubviews[0])
        content.translatesAutoresizingMaskIntoConstraints = false

        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.addSubview(content)
        let frame = scrollView.frameLayoutGuide
        let contentGuide = scrollView.contentLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            content.leadingAnchor.constraint(equalTo: frame.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: frame.trailingAnchor, constant: -16),
            content.topAnchor.constraint(equalTo: contentGuide.topAnchor, constant: 24),
            content.bottomAnchor.constraint(equalTo: contentGuide.bottomAnchor, constant: -24),
        ])
        update()
        updateSwatches()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addCancelButtonIfPresented(action: #selector(close))
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if isNew { nameField.becomeFirstResponder() }
    }

    // MARK: Building

    private func makePreview() -> UIView {
        preview.isUserInteractionEnabled = false
        preview.accessibilityElementsHidden = true
        preview.setContentCompressionResistancePriority(.required, for: .horizontal)
        let stack = UIStackView(arrangedSubviews: [preview])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        return stack
    }

    private func makeNameCard() -> UIView {
        nameField.placeholder = "Work, Personal, Banking…"
        nameField.accessibilityLabel = "Tag name"
        nameField.font = .rounded(.title3, weight: .medium)
        nameField.adjustsFontForContentSizeCategory = true
        nameField.clearButtonMode = .whileEditing
        nameField.autocapitalizationType = .words
        nameField.returnKeyType = .done
        nameField.delegate = self
        nameField.addTarget(self, action: #selector(nameChanged), for: .editingChanged)
        nameField.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        errorLabel.font = .preferredFont(forTextStyle: .footnote)
        errorLabel.adjustsFontForContentSizeCategory = true
        errorLabel.textColor = .systemRed
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true

        return card(title: "Name", content: [nameField, errorLabel])
    }

    private func makeColorCard() -> UIView {
        swatches = TagPalette.keys.map(makeSwatch)
        let rows = stride(from: 0, to: swatches.count, by: 4).map { start -> UIStackView in
            let row = UIStackView(arrangedSubviews: Array(swatches[start..<min(start + 4, swatches.count)]))
            row.distribution = .equalSpacing
            row.alignment = .center
            return row
        }
        let grid = UIStackView(arrangedSubviews: rows)
        grid.axis = .vertical
        grid.spacing = 14
        grid.accessibilityContainerType = .semanticGroup
        grid.accessibilityLabel = "Tag color"
        return card(title: "Color", content: [grid])
    }

    private func makeSwatch(_ key: String) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = .tag(key)
        config.baseForegroundColor = .white
        config.cornerStyle = .capsule
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
            guard let self, self.selectedColor != key else {
                return
            }
            self.selectedColor = key
            UISelectionFeedbackGenerator().selectionChanged()
            self.update()
            self.updateSwatches()
        })
        button.accessibilityLabel = TagPalette.displayName(for: key)
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 52),
            button.heightAnchor.constraint(equalToConstant: 52),
        ])
        return button
    }

    private func card(title: String, content: [UIView]) -> UIView {
        let stack = UIStackView(arrangedSubviews: [sectionLabel(title)] + content)
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        let card = UIView()
        card.backgroundColor = .card
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
        ])
        return card
    }

    private func sectionLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .rounded(.footnote, weight: .semibold)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.accessibilityTraits.insert(.header)
        return label
    }

    // MARK: State

    private var trimmedName: String {
        nameField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func update() {
        let color = UIColor.tag(selectedColor)
        var config = preview.configuration ?? .filled()
        config.title = trimmedName.isEmpty ? "Tag name" : trimmedName
        config.image = UIImage(systemName: "number", withConfiguration: UIImage.SymbolConfiguration(weight: .bold))
        config.imagePadding = 6
        config.cornerStyle = .capsule
        config.baseBackgroundColor = color.withAlphaComponent(0.16)
        config.baseForegroundColor = trimmedName.isEmpty ? color.withAlphaComponent(0.5) : color
        config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 22)
        config.titleLineBreakMode = .byTruncatingTail
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.rounded(.title2, weight: .bold)
            return attributes
        }
        preview.configuration = config
        navigationItem.rightBarButtonItem?.setSaveEnabled(!trimmedName.isEmpty)
    }

    /// Marks the selected color. Kept apart from `update()`, which runs on every keystroke.
    private func updateSwatches() {
        for (key, swatch) in zip(TagPalette.keys, swatches) {
            let selected = key == selectedColor
            // Change a copy and assign it once, so each swatch is restyled once instead of once per property.
            guard var config = swatch.configuration else { continue }
            config.image = selected
                ? UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .bold))
                : nil
            config.background.strokeColor = selected ? .label : .clear
            config.background.strokeWidth = selected ? 3 : 0
            config.background.strokeOutset = selected ? 3 : 0
            swatch.configuration = config
            if selected { swatch.accessibilityTraits.insert(.selected) } else { swatch.accessibilityTraits.remove(.selected) }
        }
    }

    @objc
    private func nameChanged() {
        errorLabel.isHidden = true
        update()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        save()
        return false
    }

    // MARK: Actions

    @objc
    private func close() {
        closeEditor()
    }

    @objc
    private func save() {
        guard !trimmedName.isEmpty else {
            nameField.becomeFirstResponder()
            Haptics.notify(.warning)
            return
        }
        do {
            try onSave(trimmedName, selectedColor)
            close()
        } catch {
            errorLabel.text = error.localizedDescription
            errorLabel.isHidden = false
            Haptics.notify(.error)
        }
    }
}
