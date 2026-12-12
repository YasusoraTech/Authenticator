//
//  CountdownBarViewTests.swift
//  Authenticator
//
//  Copyright (c) 2014-2026 Authenticator authors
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
@testable import Authenticator

class CountdownBarViewTests: XCTestCase {
    private var window: UIWindow!
    private var bar: CountdownBarView!

    override func setUp() {
        super.setUp()
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 100))
        window.isHidden = false
        bar = CountdownBarView(frame: CGRect(x: 0, y: 0, width: 300, height: 4))
        window.addSubview(bar)
        bar.update(with: ProgressRingViewModel(startTime: Date().addingTimeInterval(-10),
                                               endTime: Date().addingTimeInterval(20)))
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        bar = nil
        super.tearDown()
    }

    /// The layer that drains; the track is drawn underneath it.
    private var fill: CALayer {
        bar.layer.sublayers![1]
    }

    func testStartsCountdown() {
        XCTAssertNotNil(fill.animation(forKey: "countdown"))
    }

    /// Going to the background strips running animations; they come back when the app returns.
    func testRestoresCountdownWhenReturningToForeground() {
        fill.removeAllAnimations()
        NotificationCenter.default.post(name: UIScene.willEnterForegroundNotification, object: nil)
        XCTAssertNotNil(fill.animation(forKey: "countdown"))
    }

    /// A full-screen modal takes the list out of the window, which strips running animations.
    func testRestoresCountdownWhenReturningToWindow() {
        bar.removeFromSuperview()
        fill.removeAllAnimations()
        window.addSubview(bar)
        XCTAssertNotNil(fill.animation(forKey: "countdown"))
    }

    func testRestoredCountdownKeepsOriginalTiming() throws {
        let original = try XCTUnwrap(fill.animation(forKey: "countdown"))
        fill.removeAllAnimations()
        NotificationCenter.default.post(name: UIScene.willEnterForegroundNotification, object: nil)
        let restored = try XCTUnwrap(fill.animation(forKey: "countdown"))
        XCTAssertEqual(restored.duration, original.duration, accuracy: 0.001)
        XCTAssertEqual(restored.beginTime, original.beginTime, accuracy: 0.1)
    }

    func testDoesNotRestartRunningCountdown() throws {
        let original = try XCTUnwrap(fill.animation(forKey: "countdown"))
        NotificationCenter.default.post(name: UIScene.willEnterForegroundNotification, object: nil)
        let after = try XCTUnwrap(fill.animation(forKey: "countdown"))
        XCTAssertEqual(after.beginTime, original.beginTime)
    }

    /// Opening a menu reports a color appearance change without changing these colors; the countdown keeps running.
    func testDoesNotRestartWhenColorsStayTheSame() throws {
        let original = try XCTUnwrap(fill.animation(forKey: "countdown"))
        bar.traitCollectionDidChange(UITraitCollection(userInterfaceLevel: .elevated))
        let after = try XCTUnwrap(fill.animation(forKey: "countdown"))
        XCTAssertEqual(after.beginTime, original.beginTime)
        XCTAssertNil(fill.animation(forKey: "strokeColor"))
        XCTAssertNil(fill.animation(forKey: "strokeEnd"))
    }
}
