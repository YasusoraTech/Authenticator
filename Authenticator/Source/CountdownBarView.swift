//
//  CountdownBarView.swift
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

import UIKit

struct ProgressRingViewModel: Equatable {
    let startTime: Date
    let endTime: Date

    var duration: TimeInterval {
        return endTime.timeIntervalSince(startTime)
    }
}

/// A thin bar along the bottom of a token card that drains as the current code ages,
/// switching to the expiring color for the last few seconds.
final class CountdownBarView: UIView {
    private let track = CAShapeLayer()
    private let fill = CAShapeLayer()
    private var viewModel: ProgressRingViewModel?

    private static let warningInterval: TimeInterval = 5

    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        isUserInteractionEnabled = false
        for layer in [track, fill] {
            layer.lineCap = .round
            layer.fillColor = nil
            self.layer.addSublayer(layer)
        }
        updateColors()
        // Running animations are stripped when the app moves to the background or the bar leaves the window (e.g.
        // under a full-screen modal), which would leave the bar at its empty resting state. Restart the countdown
        // when it's back on screen.
        NotificationCenter.default.addObserver(self, selector: #selector(restoreAnimation),
                                               name: UIScene.willEnterForegroundNotification, object: nil)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        restoreAnimation()
    }

    @objc private func restoreAnimation() {
        guard window != nil, let viewModel, fill.animation(forKey: "countdown") == nil else {
            return
        }
        update(with: viewModel)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath()
        let y = bounds.midY
        path.move(to: CGPoint(x: bounds.minX + bounds.height / 2, y: y))
        path.addLine(to: CGPoint(x: bounds.maxX - bounds.height / 2, y: y))
        for layer in [track, fill] {
            layer.frame = bounds
            layer.lineWidth = bounds.height
            layer.path = path.cgPath
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        // Opening a menu reports a color appearance change even though these colors stay the same. Only restart the
        // countdown when they actually changed (e.g. switching to dark mode), so the bar doesn't jump or flash.
        guard traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection),
              accent != appliedColors?.accent || expiring != appliedColors?.expiring else {
            return
        }
        updateColors()
        if let viewModel { update(with: viewModel) }
    }

    private var accent: CGColor { UIColor.authenticatorAccent.resolvedColor(with: traitCollection).cgColor }
    private var expiring: CGColor { UIColor.expiring.resolvedColor(with: traitCollection).cgColor }
    /// The colors the bar is currently drawn with.
    private var appliedColors: (accent: CGColor, expiring: CGColor)?

    private func updateColors() {
        withoutImplicitAnimations {
            track.strokeColor = UIColor.authenticatorAccent.resolvedColor(with: traitCollection)
                .withAlphaComponent(0.14).cgColor
            fill.strokeColor = accent
        }
    }

    /// Sets layer properties without Core Animation's implicit fades, which would briefly show the bar's resting
    /// state (empty, in the expiring color) over the countdown.
    private func withoutImplicitAnimations(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }

    func update(with viewModel: ProgressRingViewModel) {
        self.viewModel = viewModel
        let accent = self.accent, expiring = self.expiring
        appliedColors = (accent, expiring)
        let duration = max(viewModel.duration, 1)
        let warnFraction = max(0, 1 - Self.warningInterval / duration)

        withoutImplicitAnimations {
            fill.removeAllAnimations()

            if CommandLine.isDemo {
                let elapsed = DisplayTime.demoTime.date.timeIntervalSince(viewModel.startTime) / duration
                fill.strokeEnd = CGFloat(1 - elapsed)
                fill.strokeColor = elapsed >= warnFraction ? expiring : accent
                return
            }

            let now = fill.convertTime(CACurrentMediaTime(), from: nil)
            let begin = now + viewModel.startTime.timeIntervalSinceNow

            let drain = CABasicAnimation(keyPath: "strokeEnd")
            drain.fromValue = 1
            drain.toValue = 0

            let color = CAKeyframeAnimation(keyPath: "strokeColor")
            color.values = [accent, accent, expiring, expiring]
            color.keyTimes = [0, NSNumber(value: warnFraction), NSNumber(value: min(1, warnFraction + 0.02)), 1]

            let group = CAAnimationGroup()
            group.animations = [drain, color]
            group.beginTime = begin
            group.duration = duration
            group.fillMode = .backwards
            group.isRemovedOnCompletion = true

            // Keep the bar empty once the code expires, until the next code is displayed.
            fill.strokeEnd = 0
            fill.strokeColor = expiring
            fill.add(group, forKey: "countdown")
        }
    }
}
