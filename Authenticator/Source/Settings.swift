//
//  Settings.swift
//  Authenticator
//
//  Copyright (c) 2018 Authenticator authors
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

import Foundation

private let digitGroupSizeKey = "password.digitGroupSize"
private let defaultDigitGroupSize = 2
private let requiresDeviceOwnerAuthenticationKey = "security.requiresDeviceOwnerAuthentication"

final class Settings {
    let userDefaults: UserDefaults

    init(userDefaults: UserDefaults) {
        self.userDefaults = userDefaults
    }

    var digitGroupSize: Int {
        get {
            guard userDefaults.object(forKey: digitGroupSizeKey) != nil else {
                return defaultDigitGroupSize
            }
            let storedValue = userDefaults.integer(forKey: digitGroupSizeKey)
            // Ignore a corrupt or unexpected stored value instead of passing it on to the password formatter.
            return storedValue > 0 ? storedValue : defaultDigitGroupSize
        }
        set {
            userDefaults.set(newValue, forKey: digitGroupSizeKey)
        }
    }

    /// Whether opening the app asks for Face ID, Touch ID or the device passcode. Off unless the person turns it on.
    var requiresDeviceOwnerAuthentication: Bool {
        get {
            userDefaults.bool(forKey: requiresDeviceOwnerAuthenticationKey)
        }
        set {
            userDefaults.set(newValue, forKey: requiresDeviceOwnerAuthenticationKey)
        }
    }
}
