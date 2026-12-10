//
//  ScannerOverlayView.swift
//  Authenticator
//
//  Copyright (c) 2013-2017 Authenticator authors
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

class ScannerOverlayView: UIView {
    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        self.layer.needsDisplayOnBoundsChange = true
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isOpaque = false
        self.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.layer.needsDisplayOnBoundsChange = true
    }

    override func draw(_ rect: CGRect) {
        let smallestDimension = min(bounds.width, bounds.height)
        let windowSize = 0.72 * smallestDimension
        let window = CGRect(x: bounds.midX - windowSize / 2, y: bounds.midY - windowSize / 2,
                            width: windowSize, height: windowSize)
        let radius: CGFloat = 28

        // Dim everything outside a rounded viewfinder.
        UIColor(white: 0, alpha: 0.6).setFill()
        let shade = UIBezierPath(rect: bounds)
        shade.append(UIBezierPath(roundedRect: window, cornerRadius: radius))
        shade.usesEvenOddFillRule = true
        shade.fill()

        // Draw accent corner brackets around the viewfinder.
        let length = windowSize * 0.16
        let corners = UIBezierPath()
        let (minX, minY, maxX, maxY) = (window.minX, window.minY, window.maxX, window.maxY)
        corners.move(to: CGPoint(x: minX, y: minY + length))
        corners.addArc(withCenter: CGPoint(x: minX + radius, y: minY + radius), radius: radius,
                       startAngle: .pi, endAngle: 1.5 * .pi, clockwise: true)
        corners.addLine(to: CGPoint(x: minX + length, y: minY))
        corners.move(to: CGPoint(x: maxX - length, y: minY))
        corners.addArc(withCenter: CGPoint(x: maxX - radius, y: minY + radius), radius: radius,
                       startAngle: 1.5 * .pi, endAngle: 0, clockwise: true)
        corners.addLine(to: CGPoint(x: maxX, y: minY + length))
        corners.move(to: CGPoint(x: maxX, y: maxY - length))
        corners.addArc(withCenter: CGPoint(x: maxX - radius, y: maxY - radius), radius: radius,
                       startAngle: 0, endAngle: 0.5 * .pi, clockwise: true)
        corners.addLine(to: CGPoint(x: maxX - length, y: maxY))
        corners.move(to: CGPoint(x: minX + length, y: maxY))
        corners.addArc(withCenter: CGPoint(x: minX + radius, y: maxY - radius), radius: radius,
                       startAngle: 0.5 * .pi, endAngle: .pi, clockwise: true)
        corners.addLine(to: CGPoint(x: minX, y: maxY - length))
        corners.lineWidth = 5
        corners.lineCapStyle = .round
        UIColor.authenticatorAccent.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).setStroke()
        corners.stroke()
    }
}
