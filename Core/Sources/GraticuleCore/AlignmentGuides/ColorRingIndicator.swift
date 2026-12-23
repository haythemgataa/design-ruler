import AppKit
import QuartzCore

/// The 5 guide colors as a ring around the cursor that turns like the loupe's bezel. The current one is
/// always where the guide crosses the ring, thicker, so segment and guide read as one stroke. The ring
/// fans out of the guide on the first spacebar press, turns one click on each further press, follows the
/// cursor, and folds back into the guide about a second after the last one.
package final class ColorRingIndicator {
    /// Called when the ring has folded away, so the position pill it replaced can come back.
    package var onHidden: (() -> Void)?
    package private(set) var isVisible = false

    /// Zero-sized, at the cursor, turned so that its x axis points to where the guide crosses the ring.
    private let ring = CALayer()
    /// The same for the dynamic segment, which inverts what's behind it: inside `ring` it would only
    /// invert the ring, because a turned layer is composited as a group.
    private let invertedRing = CALayer()
    /// One per preset, drawn around the x axis and turned into place.
    private let segments: [CAShapeLayer]
    /// Where each segment is, in steps clockwise from the guide.
    private var steps: [Int]
    private var active = 0
    private var crossing: CGFloat = .pi / 2
    private var hideWorkItem: DispatchWorkItem?
    private var generation = 0  // a hide that was overtaken by a new show must not finish

    private enum Look {
        static let radius: CGFloat = 26
        static let step = 2 * CGFloat.pi / CGFloat(GuideLineStyle.allCases.count)
        static let gap: CGFloat = 0.2             // radians between segments
        static let width: (normal: CGFloat, active: CGFloat) = (2.5, 6)
        static let hold: TimeInterval = 1.1
        static let open: CFTimeInterval = 0.32
        static let close: CFTimeInterval = 0.2
        static let turn: CFTimeInterval = 0.26
        static let openCurve = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
        /// Goes a little too far and settles, like a detent.
        static let turnCurve = CAMediaTimingFunction(controlPoints: 0.3, 1.45, 0.5, 1)
        static let closeCurve = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.8, 0.4)
        static var length: CGFloat { radius * (step - gap) }
    }

    package init(parentLayer: CALayer, scale: CGFloat) {
        let half = (Look.step - Look.gap) / 2
        let arc = CGMutablePath()
        arc.addArc(center: .zero, radius: Look.radius, startAngle: half, endAngle: -half, clockwise: true)
        segments = GuideLineStyle.allCases.map { style in
            let segment = CAShapeLayer()
            segment.path = arc
            segment.fillColor = nil
            segment.strokeColor = style.color
            segment.lineWidth = Look.width.normal
            segment.contentsScale = scale
            segment.opacity = 0
            if !style.useDifferenceBlend {
                // Sets the color off from a background close to it
                segment.shadowColor = CGColor(gray: 0, alpha: 1)
                segment.shadowOffset = .zero
                segment.shadowRadius = 1.5
                segment.shadowOpacity = 0.3
            }
            return segment
        }
        steps = Array(segments.indices)
        for (style, segment) in zip(GuideLineStyle.allCases, segments) {
            (style.useDifferenceBlend ? invertedRing : ring).addSublayer(segment)
        }
        invertedRing.compositingFilter = BlendMode.difference
        parentLayer.addSublayer(ring)
        parentLayer.addSublayer(invertedRing)
    }

    /// Show the ring with `index` current, or turn it there if it's already open.
    package func show(at cursor: NSPoint, activeIndex index: Int, direction: Direction, screenSize: CGSize) {
        hideWorkItem?.cancel()
        generation += 1
        let count = segments.count
        let turned = (index - active + count) % count
        active = index

        if isVisible {
            steps = steps.map { $0 - turned }
            place(at: cursor, direction: direction, screenSize: screenSize)
            arrange(over: Look.turn, curve: Look.turnCurve)
        } else {
            isVisible = true
            // Two on each side of the current one, all starting on the guide
            steps = segments.indices.map { (($0 - index + count + count / 2) % count) - count / 2 }
            crossing = Self.crossing(at: cursor, direction: direction, screenSize: screenSize)
            CATransaction.instant {
                for layer in [ring, invertedRing] {
                    layer.position = cursor
                    layer.transform = CATransform3DMakeRotation(crossing, 0, 0, 1)
                }
            }
            fold()
            arrange(over: Look.open, curve: Look.openCurve)
        }

        let item = DispatchWorkItem { [weak self] in self?.hide() }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Look.hold, execute: item)
    }

    /// Follow the cursor and the guide's direction, turning the ring when the guide crosses it elsewhere.
    package func place(at cursor: NSPoint, direction: Direction, screenSize: CGSize) {
        guard isVisible else { return }
        CATransaction.instant {
            ring.position = cursor
            invertedRing.position = cursor
        }
        let new = Self.crossing(at: cursor, direction: direction, screenSize: screenSize)
        guard new != crossing else { return }
        for layer in [ring, invertedRing] {
            animate(layer, "transform.rotation.z", to: new, over: Look.turn, curve: Look.openCurve)
        }
        crossing = new
    }

    /// The end of the guide with room for the ring: up, or down near the top; right, or left near the
    /// right edge.
    private static func crossing(at cursor: NSPoint, direction: Direction, screenSize: CGSize) -> CGFloat {
        let reach = Look.radius + Look.width.active
        switch direction {
        case .vertical: return cursor.y + reach > screenSize.height ? -.pi / 2 : .pi / 2
        case .horizontal: return cursor.x + reach > screenSize.width ? .pi : 0
        }
    }

    // MARK: - Motion

    /// All segments on the guide, shrunk to nothing.
    private func fold() {
        CATransaction.instant {
            for segment in segments {
                segment.removeAllAnimations()
                segment.transform = CATransform3DIdentity
                (segment.strokeStart, segment.strokeEnd, segment.lineDashPhase, segment.opacity) = (0.5, 0.5, Look.length / 2, 0)
                segment.lineWidth = Look.width.normal
            }
        }
    }

    /// Turn every segment to its step, fully drawn.
    private func arrange(over duration: CFTimeInterval, curve: CAMediaTimingFunction) {
        for (i, segment) in segments.enumerated() {
            let isActive = i == active
            segment.zPosition = isActive ? 1 : 0
            animate(segment, "transform.rotation.z", to: -CGFloat(steps[i]) * Look.step, over: duration, curve: curve)
            animate(segment, "strokeStart", to: 0, over: duration, curve: Look.openCurve)
            animate(segment, "strokeEnd", to: 1, over: duration, curve: Look.openCurve)
            animate(segment, "lineDashPhase", to: 0, over: duration, curve: Look.openCurve)  // dashes start at strokeStart
            animate(segment, "lineWidth", to: isActive ? Look.width.active : Look.width.normal, over: duration, curve: Look.openCurve)
            animate(segment, "opacity", to: 1, over: duration / 2, curve: Look.openCurve)
            if GuideLineStyle.allCases[i].useDifferenceBlend {
                // The guide crosses it here and inverts too: leave the guide's width open for it to fill,
                // or the two would cancel out
                let side = (Look.length - 1) / 2
                CATransaction.instant { segment.lineDashPattern = isActive ? [side as NSNumber, 1, side as NSNumber, 1] : nil }
            }
        }
    }

    private func hide() {
        let current = generation
        for segment in segments {
            animate(segment, "transform.rotation.z", to: 0, over: Look.close, curve: Look.closeCurve)
            animate(segment, "strokeStart", to: 0.5, over: Look.close, curve: Look.closeCurve)
            animate(segment, "strokeEnd", to: 0.5, over: Look.close, curve: Look.closeCurve)
            animate(segment, "lineDashPhase", to: Look.length / 2, over: Look.close, curve: Look.closeCurve)
            animate(segment, "lineWidth", to: 1, over: Look.close, curve: Look.closeCurve)
            animate(segment, "opacity", to: 0, over: Look.close, curve: Look.closeCurve)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Look.close) { [weak self] in
            guard let self, self.generation == current else { return }
            self.isVisible = false
            self.onHidden?()
        }
    }

    /// Animate from what's on screen. With Reduce Motion only opacity takes time.
    private func animate(_ layer: CALayer, _ keyPath: String, to: CGFloat, over duration: CFTimeInterval, curve: CAMediaTimingFunction) {
        let shown = layer.animation(forKey: keyPath) != nil ? layer.presentation() ?? layer : layer
        var start = shown.value(forKeyPath: keyPath) as? CGFloat ?? to
        if keyPath == "transform.rotation.z" { start += 2 * .pi * ((to - start) / (2 * .pi)).rounded() }  // the short way round
        CATransaction.instant { layer.setValue(to, forKeyPath: keyPath) }
        layer.removeAnimation(forKey: keyPath)
        guard keyPath == "opacity" || !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = start
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = curve
        layer.add(animation, forKey: keyPath)
    }
}
