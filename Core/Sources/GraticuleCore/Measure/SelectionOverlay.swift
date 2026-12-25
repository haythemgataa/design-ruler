import AppKit
import QuartzCore

/// A single selection overlay: a rectangle's outline (layers) and its size inside it (a glass pill).
///
/// The rect is in window coordinates, which are the capture's: nothing on screen scales.
/// While the zoom lens is open the outline shows in it too, enlarged (`showInLens`).
package final class SelectionOverlay {
    package enum State { case normal, hovered }

    /// The selection rect, in window coordinates.
    /// Package-level setter for SelectionManager to update during drag.
    package var captureRect: CGRect

    /// The rect as last drawn.
    package private(set) var rect: CGRect

    package private(set) var state: State = .normal
    private var dimensionW: Int = 0
    private var dimensionH: Int = 0
    private let screenSize: CGSize

    // Layers
    package let rectLayer = CAShapeLayer()
    package let fillLayer = CAShapeLayer()
    /// The outline again, inside the zoom lens.
    private let lensOutline = CAShapeLayer()
    /// W and H, once the selection has snapped.
    private var pill: GlassPill?
    private weak var pills: NSView?

    // Colors
    private let normalStroke = CGColor(gray: 1.0, alpha: 1.0)
    private let hoveredStroke = DesignTokens.Color.hoverRed
    private let normalFill = CGColor(gray: 1.0, alpha: 0.04)
    private let hoveredFill = DesignTokens.Color.hoverRedFill

    // Pill layout
    private let pillGap: CGFloat = 6        // to the outline, when the pill doesn't fit inside
    private let pillRoom: CGFloat = 8       // around the pill, for it to fit inside
    private let screenMargin: CGFloat = 4

    /// Create a selection overlay. `pills` is the view its size goes in, `lensMarks` the zoom lens's
    /// group for marks drawn in white.
    package init(captureRect: CGRect, parentLayer: CALayer, pills: NSView, lensMarks: CALayer?, scale: CGFloat) {
        self.captureRect = captureRect
        self.rect = captureRect
        self.screenSize = parentLayer.bounds.size
        self.pills = pills
        setupLayers(parentLayer: parentLayer, scale: scale)
        lensOutline.fillColor = nil
        lensOutline.strokeColor = normalStroke
        lensOutline.lineWidth = 1.0
        lensOutline.lineDashPattern = [4, 3]
        lensOutline.contentsScale = scale
        lensMarks?.addSublayer(lensOutline)
        updateRect(rect, animated: false)
    }

    /// Draw the outline where the lens shows it. Call inside `CATransaction.instant`.
    package func showInLens(_ lens: Lens) {
        guard lens.isOpen else {
            lensOutline.path = nil
            return
        }
        // Half a point out as it shows, so the line runs along the outside of the edge it marks
        let rect = captureRect.insetBy(dx: -0.5 / lens.zoom, dy: -0.5 / lens.zoom)
        let corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                       CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
        if corners.allSatisfy({ hypot($0.x - lens.focus.x, $0.y - lens.focus.y) * lens.zoom < lens.flatRadius }) {
            let a = lens.shown(corners[0]), b = lens.shown(corners[2])
            lensOutline.path = CGPath(rect: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y), transform: nil)
        } else {
            // Side by side: each finds its own way to the rim, or stops where the lens stops showing it
            let outline = CGMutablePath()
            for (i, corner) in corners.enumerated() {
                guard let side = lens.shownPart(from: corner, to: corners[(i + 1) % 4]) else { continue }
                outline.addPath(lens.path(from: side.from, to: side.to))
            }
            lensOutline.path = outline
        }
    }

    private func setupLayers(parentLayer: CALayer, scale: CGFloat) {
        // Fill layer — very subtle
        fillLayer.fillColor = normalFill
        fillLayer.strokeColor = nil
        parentLayer.addSublayer(fillLayer)

        // Rect outline — difference blend
        rectLayer.fillColor = nil
        rectLayer.strokeColor = normalStroke
        rectLayer.lineWidth = 1.0
        rectLayer.lineDashPattern = [4, 3]
        rectLayer.compositingFilter = BlendMode.difference
        parentLayer.addSublayer(rectLayer)
    }

    /// Update the selection rectangle (during drag or snap).
    package func updateRect(_ newRect: CGRect, animated: Bool) {
        rect = newRect

        // Stroke sits outside: outset by half line width
        let strokeInset = -rectLayer.lineWidth / 2

        let duration = animated ? DesignTokens.Animation.standard : nil
        rectLayer.setPath(CGPath(rect: rect.insetBy(dx: strokeInset, dy: strokeInset), transform: nil), duration: duration)
        fillLayer.setPath(CGPath(rect: rect, transform: nil), duration: duration)
    }

    /// Animate the snap to the detected edges, and split the size out of a drop inside them.
    package func animateSnap(to newCaptureRect: CGRect, w: Int, h: Int) {
        captureRect = newCaptureRect
        dimensionW = w
        dimensionH = h

        let windowRect = newCaptureRect

        // Remove dash pattern for finalized selection
        rectLayer.lineDashPattern = nil
        lensOutline.lineDashPattern = nil

        rect = windowRect
        let strokeInset = -rectLayer.lineWidth / 2
        rectLayer.setPath(CGPath(rect: windowRect.insetBy(dx: strokeInset, dy: strokeInset), transform: nil), duration: DesignTokens.Animation.standard)
        fillLayer.setPath(CGPath(rect: windowRect, transform: nil), duration: DesignTokens.Animation.standard)

        guard let pills else { return }
        let pill = GlassPill()
        pills.addSubview(pill)
        self.pill = pill
        pill.show(.size(width: w, height: h))
        layoutPill()
        pill.split()
    }

    package func setHovered(_ hovered: Bool) {
        let newState: State = hovered ? .hovered : .normal
        guard newState != state else { return }
        state = newState

        CATransaction.animated(duration: DesignTokens.Animation.fast) {
            rectLayer.strokeColor = hovered ? hoveredStroke : normalStroke
            rectLayer.compositingFilter = hovered ? nil : BlendMode.difference
            fillLayer.fillColor = hovered ? hoveredFill : normalFill
        }
        // The two plates flow into one that says what a click does, and back
        pill?.show(hovered ? .action("Clear") : .size(width: dimensionW, height: dimensionH), morphs: true)
        layoutPill()
    }

    /// Shake horizontally (macOS login rejection idiom) with overlapping fade out.
    package func shakeAndRemove() {
        let shake = CAKeyframeAnimation(keyPath: "position.x")
        shake.values = [0, -10, 10, -6, 6, -2, 2, 0]
        shake.keyTimes = [0, 0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 1.0] as [NSNumber]
        shake.duration = 0.4
        shake.isAdditive = true

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0
        fade.toValue = 0.0
        fade.beginTime = 0.1
        fade.duration = 0.3
        fade.fillMode = .forwards

        let group = CAAnimationGroup()
        group.animations = [shake, fade]
        group.duration = 0.4
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false

        let layers: [CALayer] = [rectLayer, fillLayer, lensOutline]

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            layers.forEach { $0.removeFromSuperlayer() }
        }
        for layer in layers {
            layer.opacity = 0  // model value matches final state
            layer.add(group, forKey: "shakeAndFade")
        }
        CATransaction.commit()
    }

    package func remove(animated: Bool) {
        let layers: [CALayer] = [rectLayer, fillLayer, lensOutline]
        if animated {
            pill?.fadeOutAndRemove()
            CATransaction.begin()
            CATransaction.setAnimationDuration(DesignTokens.Animation.fast)
            CATransaction.setCompletionBlock {
                layers.forEach { $0.removeFromSuperlayer() }
            }
            layers.forEach { $0.opacity = 0 }
            CATransaction.commit()
        } else {
            layers.forEach { $0.removeFromSuperlayer() }
            pill?.removeFromSuperview()
        }
    }

    /// Hit-test in capture-space with slight padding for easier clicking.
    package func contains(_ point: CGPoint) -> Bool {
        let padding: CGFloat = 4
        return captureRect.insetBy(dx: -padding, dy: -padding).contains(point)
    }

    // MARK: - Pill layout

    /// In the middle of the selection, or below it (above near the screen's bottom) if it doesn't fit.
    private func layoutPill() {
        guard let pill else { return }
        let size = pill.size
        // Whether the size fits decides, also while the smaller "Clear" stands in its place
        let needed = GlassPill.size(of: .size(width: dimensionW, height: dimensionH))
        var origin = CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
        if rect.width < needed.width + pillRoom * 2 || rect.height < needed.height + pillRoom * 2 {
            origin.y = rect.minY - pillGap - size.height
            if origin.y < screenMargin { origin.y = rect.maxY + pillGap }
        }
        origin.x = min(max(origin.x, screenMargin), max(screenMargin, screenSize.width - size.width - screenMargin))
        origin.y = min(max(origin.y, screenMargin), max(screenMargin, screenSize.height - size.height - screenMargin))
        pill.move(to: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()))
    }
}
