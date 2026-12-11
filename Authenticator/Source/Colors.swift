//
//  Colors.swift
//  Authenticator
//
//  Copyright (c) 2014-2023 Authenticator authors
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

/// The Authenticator palette: a warm paper canvas with ink-dark text, one indigo signal color for
/// anything interactive or time-sensitive, and a set of muted tones for account monograms.
extension UIColor {
    private static func dynamic(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) }
    }

    private convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }

    /// Interactive elements, the selected view, and the countdown.
    static let authenticatorAccent = dynamic(light: 0x3B3FD8, dark: 0x9EA3FF)
    /// Text and icons placed on top of the accent color.
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x101226)
    /// The countdown color for the last few seconds of a code.
    static let expiring = dynamic(light: 0xD9480F, dark: 0xFF8A4C)

    /// The screen background behind cards.
    static let canvas = dynamic(light: 0xF2F1EC, dark: 0x0D0E12)
    /// Cards and grouped rows.
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1A1B21)
    /// Hairline borders around cards.
    static let cardBorder = dynamic(light: 0xE3E1DA, dark: 0x2A2B33)
    /// Unselected chips and secondary fills.
    static let chip = dynamic(light: 0xE6E4DD, dark: 0x23242B)
    /// The background of the current view's row in the sidebar (the website's --accent-soft).
    static let selectedView = dynamic(light: 0xE2E3FA, dark: 0x262844)

    /// The code digits.
    static let code = dynamic(light: 0x16171C, dark: 0xF4F4F6)

    private static let monogramTones: [(light: UInt32, dark: UInt32)] = [
        (0x3B3FD8, 0x7C82FF), (0x0F8B6C, 0x3CCB9F), (0xC2410C, 0xFF8A4C), (0x9D2E8C, 0xE07ACD),
        (0x1D6FB8, 0x5AA9F0), (0x8A6A00, 0xE3B53B), (0xB42343, 0xFF6F8D), (0x4B5563, 0xA3ACB9),
    ]

    /// One shared color object per tone, so redrawing a card or tag reuses it instead of building a new one.
    private static let monogramColors = monogramTones.map { dynamic(light: $0.light, dark: $0.dark) }

    /// The color for a `TagPalette` key. The palette and the monogram tones share one order.
    static func tag(_ key: String) -> UIColor {
        let index = TagPalette.keys.firstIndex(of: key) ?? 0
        return monogramColors[index % monogramColors.count]
    }

    /// A stable color for an account, chosen from its service name.
    static func monogram(for name: String) -> UIColor {
        let sum = name.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return monogramColors[sum % monogramColors.count]
    }
}

extension UIFont {
    /// A text style font using the rounded system design, scaled for Dynamic Type.
    static func rounded(_ style: TextStyle, weight: Weight) -> UIFont {
        UIFontMetrics(forTextStyle: style).scaledFont(for: unscaledRounded(style, weight: weight))
    }

    private struct RoundedFontKey: Hashable {
        let style: TextStyle
        let weight: Weight
    }

    /// The rounded font at the default text size. It doesn't depend on the person's text size, so it's built once per
    /// style and weight: cells and button configurations ask for these fonts every time they update.
    private static var unscaledRoundedFonts: [RoundedFontKey: UIFont] = [:]

    private static func unscaledRounded(_ style: TextStyle, weight: Weight) -> UIFont {
        let key = RoundedFontKey(style: style, weight: weight)
        if let font = unscaledRoundedFonts[key] {
            return font
        }
        let standard = UITraitCollection(preferredContentSizeCategory: .large)
        let size = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style, compatibleWith: standard).pointSize
        var font = UIFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = font.fontDescriptor.withDesign(.rounded) {
            font = UIFont(descriptor: descriptor, size: size)
        }
        unscaledRoundedFonts[key] = font
        return font
    }
}
