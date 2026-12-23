import AppKit
import QuartzCore

/// The 5 color presets as a ring of segments around the cursor, like the loupe's rim, the current one
/// thicker. Appears on spacebar press, follows the cursor, hides itself about a second later.
package final class ColorRingIndicator {
    /// Called when the ring has hidden itself, so the position pill it replaced can come back.
    package var onHidden: (() -> Void)?
    package private(set) var isVisible = false

    /// Zero-sized, at the cursor; the segments are drawn around its origin.
    private let ring = CALayer()
    /// Per preset: the color on top of a wider dark edge that sets it off from any background.
    private var segments: [(edge: CAShapeLayer, colors: [CAShapeLayer])] = []
    private var hideWorkItem: DispatchWorkItem?
    private var generation = 0  // a hide that was overtaken by a new show must not finish

    private enum Look {
        static let radius: CGFloat = 24
        static let gap: CGFloat = 0.09  // radians left out at each end of a segment
        static let width: (normal: CGFloat, active: CGFloat) = (3, 7)
        static let edge: CGFloat = 2    // added to the width
        static let hold: TimeInterval = 1.1
    }

    package init(parentLayer: CALayer, scale: CGFloat) {
        ring.opacity = 0
        let styles = GuideLineStyle.allCases
        let span = 2 * CGFloat.pi / CGFloat(styles.count)
        for (i, style) in styles.enumerated() {
            // Clockwise from the left, a little above the middle
            let start = 0.9 * .pi - CGFloat(i) * span - Look.gap
            let end = start - span + 2 * Look.gap
            func arc(from: CGFloat, to: CGFloat, color: CGColor) -> CAShapeLayer {
                let layer = CAShapeLayer()
                let path = CGMutablePath()
                path.addArc(center: .zero, radius: Look.radius, startAngle: from, endAngle: to, clockwise: true)
                layer.path = path
                layer.fillColor = nil
                layer.strokeColor = color
                layer.lineCap = .round
                layer.contentsScale = scale
                ring.addSublayer(layer)
                return layer
            }
            let edge = arc(from: start, to: end, color: CGColor(gray: 0, alpha: 0.45))
            // Dynamic inverts what's under it: half light, half dark
            let colors = style == .dynamic
                ? [arc(from: start, to: end, color: CGColor(gray: 1, alpha: 1)),
                   arc(from: (start + end) / 2, to: end, color: CGColor(gray: 0.08, alpha: 1))]
                : [arc(from: start, to: end, color: style.color)]
            segments.append((edge, colors))
        }
        parentLayer.addSublayer(ring)
    }

    /// Show the ring at the cursor with `activeIndex` marked, or move the mark if it's already showing.
    package func show(at cursor: NSPoint, activeIndex: Int) {
        hideWorkItem?.cancel()
        generation += 1
        let wasVisible = isVisible
        isVisible = true

        CATransaction.instant {
            ring.position = cursor
            if !wasVisible {
                setActive(activeIndex)
                ring.transform = CATransform3DMakeScale(0.8, 0.8, 1)
            }
        }
        CATransaction.animated(duration: DesignTokens.Animation.fast) {
            if wasVisible { setActive(activeIndex) }
            ring.opacity = 1
            ring.transform = CATransform3DIdentity
        }

        let item = DispatchWorkItem { [weak self] in self?.hide() }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Look.hold, execute: item)
    }

    /// Follow the cursor (called on every mouseMoved).
    package func updatePosition(at cursor: NSPoint) {
        guard isVisible else { return }
        CATransaction.instant { ring.position = cursor }
    }

    private func setActive(_ index: Int) {
        for (i, segment) in segments.enumerated() {
            let width = i == index ? Look.width.active : Look.width.normal
            segment.edge.lineWidth = width + Look.edge
            segment.colors.forEach { $0.lineWidth = width }
        }
    }

    private func hide() {
        let current = generation
        CATransaction.animated(duration: DesignTokens.Animation.standard) { ring.opacity = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + DesignTokens.Animation.standard) { [weak self] in
            guard let self, self.generation == current else { return }
            self.isVisible = false
            self.onHidden?()
        }
    }
}
