import AppKit
import QuartzCore

/// GPU-composited crosshair using CAShapeLayer.
/// No draw() override — only layer property updates on mouse move.
package final class CrosshairView: NSView {
    package var cursorPosition: NSPoint = .zero

    // The crosshair again inside the zoom lens: arms, end marks and the point grid, in the lens's
    // two mark groups (white under the difference blend, and plain for the green end marks)
    private let lensLines = CAShapeLayer()
    private let lensFeet = CAShapeLayer()
    private let lensCountedFeet = CAShapeLayer()
    private let lensGrid = CAShapeLayer()
    private let lensGridFade = CAGradientLayer()
    private var lensLayers: [CAShapeLayer] { [lensLines, lensFeet, lensCountedFeet, lensGrid] }
    /// False while the crosshair is hidden (a drag, a hovered selection).
    private var isShown = true
    package var screenFrame: CGRect = .zero

    // Crosshair layers
    private let linesLayer = CAShapeLayer()
    private let leftFoot = CAShapeLayer()
    private let rightFoot = CAShapeLayer()
    private let topFoot = CAShapeLayer()
    private let bottomFoot = CAShapeLayer()

    // Pill (created by PillRenderer factory in setupLayers)
    private var pill: PillRenderer.DimensionPill!

    // Crosshair constants
    private let crossFootHalf: CGFloat = 4.0
    /// The arms stop this far from the cursor, so the pixel it points at stays visible.
    private let centerGap: CGFloat = 5.0

    // Pill layout constants
    private let pillHeight = DesignTokens.Pill.height
    private let sectionGap = DesignTokens.Pill.sectionGap
    private let outerRadius = DesignTokens.Pill.cornerRadius
    private let innerRadius = DesignTokens.Pill.innerCornerRadius
    private let labelValueGap: CGFloat = 4
    private let wPadLeft: CGFloat = 8
    private let wPadRight: CGFloat = 6
    private let hPadLeft: CGFloat = 6
    private let hPadRight: CGFloat = 8

    /// Where the arms end, in window space.
    private typealias Tips = (left: CGFloat, right: CGFloat, bottom: CGFloat, top: CGFloat)
    private var tips: Tips = (0, 0, 0, 0)

    // Pill position state (for swap animation)
    private var pillIsOnLeft = false
    private var pillIsBelow = false

    // Cross-foot colors (difference blend)
    private let lineColor = CGColor(gray: 1.0, alpha: 1.0)
    private let absorbedFootColor = CGColor(srgbRed: 0.29, green: 0.87, blue: 0.50, alpha: 1.0)

    // Font (SF Pro 12px Semibold with OpenType features for values)
    private static let font = PillRenderer.makeDesignFont(size: 12)

    override package init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setupLayers()
    }

    package required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        setupLayers()
    }

    /// Hide all crosshair elements (lines, feet, pill) during drag.
    package func hideForDrag() {
        CATransaction.instant {
            linesLayer.opacity = 0
            leftFoot.opacity = 0
            rightFoot.opacity = 0
            topFoot.opacity = 0
            bottomFoot.opacity = 0
            for pl in pillLayers { pl.opacity = 0 }
            for layer in lensLayers { layer.isHidden = true }
        }
        isShown = false
    }

    /// Show all crosshair elements after drag ends.
    package func showAfterDrag() {
        CATransaction.instant {
            linesLayer.opacity = 1
            leftFoot.opacity = 1
            rightFoot.opacity = 1
            topFoot.opacity = 1
            bottomFoot.opacity = 1
            for pl in pillLayers { pl.opacity = 1 }
            for layer in lensLayers { layer.isHidden = false }
        }
        isShown = true
    }

    override package func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let scale = window?.backingScaleFactor else { return }
        // Set contentsScale on ALL layers — shape layers need it for crisp
        // rendering on non-Retina / mixed-DPI displays
        for sl in [linesLayer, leftFoot, rightFoot, topFoot, bottomFoot] {
            sl.contentsScale = scale
        }
        for pl in pill.allLayers {
            pl.contentsScale = scale
        }
    }

    private func setupLayers() {
        guard let root = layer else { return }
        root.masksToBounds = false
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0

        // Crosshair lines — white + difference blend → black on light, white on dark
        linesLayer.strokeColor = lineColor
        linesLayer.lineWidth = 1.0
        linesLayer.fillColor = nil
        linesLayer.compositingFilter = BlendMode.difference
        linesLayer.frame = bounds
        root.addSublayer(linesLayer)

        // Cross-foot ticks — one layer per direction for independent color control
        for foot in [leftFoot, rightFoot, topFoot, bottomFoot] {
            foot.strokeColor = lineColor
            foot.lineWidth = 1.0
            foot.fillColor = nil
            foot.compositingFilter = BlendMode.difference
            foot.frame = bounds
            root.addSublayer(foot)
        }

        // Pill (backgrounds + text layers created by factory)
        pill = PillRenderer.makeDimensionPill(parentLayer: root, scale: scale)
    }

    /// Put the zoom lens in this view: under the size pill, over everything else here, with
    /// `selections` (the layer selections draw in) under the lens.
    package func install(_ lens: ZoomLens, selections: CALayer) {
        guard let root = layer, let lowestPill = pill.allLayers.first else { return }
        root.insertSublayer(selections, below: lowestPill)
        root.insertSublayer(lens.root, below: lowestPill)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        for line in [lensLines, lensFeet, lensGrid] {
            line.strokeColor = lineColor
            line.fillColor = nil
            line.lineWidth = 1
            line.contentsScale = scale
        }
        lensCountedFeet.strokeColor = absorbedFootColor
        lensCountedFeet.fillColor = nil
        lensCountedFeet.lineWidth = 2
        lensCountedFeet.contentsScale = scale
        // The grid fades out toward the edge of the flat middle
        lensGridFade.type = .radial
        lensGridFade.colors = [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0)]
        lensGridFade.locations = [0.35, 1]
        lensGridFade.startPoint = CGPoint(x: 0.5, y: 0.5)
        lensGridFade.endPoint = CGPoint(x: 1, y: 1)
        lensGrid.mask = lensGridFade
        lens.marks.addSublayer(lensGrid)
        lens.marks.addSublayer(lensLines)
        lens.marks.addSublayer(lensFeet)
        lens.colors.addSublayer(lensCountedFeet)
    }

    /// Batch-update cursor + edges. Only updates layer properties (GPU-composited).
    ///
    /// `anchor` is where the cursor's pixel is in the window: its top-left corner, which every
    /// distance in `edges` is measured from (`edges.origin`). The arms end at `anchor` ± distance,
    /// exactly on their edges wherever on that pixel the cursor is.
    /// While `lens` is open the crosshair shows again inside it, on the middle of the measured
    /// pixel with its arms on the enlarged edges, and the size moves out from under the glass.
    /// `glides` slides an arm to its new edge instead of jumping (arrow-key skips).
    package func update(cursor: NSPoint, edges: DirectionalEdges, anchor: NSPoint, lens: Lens = Lens(), glides: Bool = false) {
        cursorPosition = cursor

        let cx = cursor.x
        let cy = cursor.y
        let vw = bounds.width
        let vh = bounds.height

        // Distances for the dimension pill. A line with no edge runs to the screen's edge,
        // measured from the same pixel corner as the edges are
        let screen = CoordinateConverter.appKitRectToCG(screenFrame)
        let leftDist = edges.left?.distance ?? (edges.origin.x - screen.minX)
        let rightDist = edges.right?.distance ?? (screen.maxX - edges.origin.x)
        let topDist = edges.top?.distance ?? (edges.origin.y - screen.minY)
        let bottomDist = edges.bottom?.distance ?? (screen.maxY - edges.origin.y)

        // Where the arms end, from the pixel's corner
        let leftX = edges.left.map { anchor.x - $0.distance } ?? 0
        let rightX = edges.right.map { anchor.x + $0.distance } ?? vw
        let topY = edges.top.map { anchor.y + $0.distance } ?? vh
        let bottomY = edges.bottom.map { anchor.y - $0.distance } ?? 0

        let glide = glides ? DesignTokens.Animation.edgeGlide : nil
        CATransaction.instant {
            tips = (leftX, rightX, bottomY, topY)
            linesLayer.setPath(armsPath(cursor: cursor, tips: tips), duration: glide)

            // --- Cross-feet (absorbed: green, thicker, longer) ---
            let hf = crossFootHalf
            let ahf = crossFootHalf * 1.5  // absorbed feet are 50% longer

            let la = edges.left?.borderAbsorbed ?? false
            let ra = edges.right?.borderAbsorbed ?? false
            let ta = edges.top?.borderAbsorbed ?? false
            let ba = edges.bottom?.borderAbsorbed ?? false

            updateFoot(leftFoot, edge: edges.left, absorbed: la, glide: glide,
                       p1: CGPoint(x: leftX, y: cy - (la ? ahf : hf)),
                       p2: CGPoint(x: leftX, y: cy + (la ? ahf : hf)))
            updateFoot(rightFoot, edge: edges.right, absorbed: ra, glide: glide,
                       p1: CGPoint(x: rightX, y: cy - (ra ? ahf : hf)),
                       p2: CGPoint(x: rightX, y: cy + (ra ? ahf : hf)))
            updateFoot(topFoot, edge: edges.top, absorbed: ta, glide: glide,
                       p1: CGPoint(x: cx - (ta ? ahf : hf), y: topY),
                       p2: CGPoint(x: cx + (ta ? ahf : hf), y: topY))
            updateFoot(bottomFoot, edge: edges.bottom, absorbed: ba, glide: glide,
                       p1: CGPoint(x: cx - (ba ? ahf : hf), y: bottomY),
                       p2: CGPoint(x: cx + (ba ? ahf : hf), y: bottomY))
        }

        // --- Dimension pill (separate transaction for swap animation) ---
        // W×H always shows capture-space (unzoomed) distances
        let w = Int(leftDist + rightDist)
        let h = Int(topDist + bottomDist)

        layoutPill(cx: cx, cy: cy, vw: vw, w: w, h: h, lens: lens)
        updateLensMarks(lens, edges: edges, tips: tips, glide: glide)
    }

    /// The crosshair inside the lens: on the middle of the measured pixel, its arms ending on the
    /// enlarged edges, over a grid of points. Only the lens's flat middle is drawn on (the mark
    /// groups clip to it): an edge further out gets no end mark.
    private func updateLensMarks(_ lens: Lens, edges: DirectionalEdges, tips: Tips, glide: CFTimeInterval?) {
        guard lensLines.superlayer != nil else { return }
        guard lens.isOpen, isShown else {
            CATransaction.instant { for layer in lensLayers { layer.path = nil } }
            return
        }
        let (mx, my) = (lens.middle.x, lens.middle.y)
        let far = lens.radius + 40
        let scale = window?.backingScaleFactor ?? 2
        let pixel = lens.zoom / scale                                   // one screenshot pixel, enlarged
        let gap = max(centerGap, pixel / 2 + 3)
        let foot: CGFloat = 5
        let shown: Tips = (edges.left == nil ? mx - far : lens.shown(x: tips.left), edges.right == nil ? mx + far : lens.shown(x: tips.right),
                           edges.bottom == nil ? my - far : lens.shown(y: tips.bottom), edges.top == nil ? my + far : lens.shown(y: tips.top))

        let arms = CGMutablePath()
        arms.move(to: CGPoint(x: min(shown.left, mx - gap), y: my)); arms.addLine(to: CGPoint(x: mx - gap, y: my))
        arms.move(to: CGPoint(x: mx + gap, y: my)); arms.addLine(to: CGPoint(x: max(shown.right, mx + gap), y: my))
        arms.move(to: CGPoint(x: mx, y: min(shown.bottom, my - gap))); arms.addLine(to: CGPoint(x: mx, y: my - gap))
        arms.move(to: CGPoint(x: mx, y: my + gap)); arms.addLine(to: CGPoint(x: mx, y: max(shown.top, my + gap)))
        arms.move(to: CGPoint(x: mx - 0.5, y: my)); arms.addLine(to: CGPoint(x: mx + 0.5, y: my))

        // End marks: white for a plain edge, green (in the unblended group) for a counted border
        let plain = CGMutablePath(), counted = CGMutablePath()
        func mark(_ edge: EdgeHit?, from: CGPoint, to: CGPoint) {
            guard let edge else { return }
            let path = edge.borderAbsorbed ? counted : plain
            path.move(to: from); path.addLine(to: to)
        }
        mark(edges.left, from: CGPoint(x: shown.left, y: my - foot), to: CGPoint(x: shown.left, y: my + foot))
        mark(edges.right, from: CGPoint(x: shown.right, y: my - foot), to: CGPoint(x: shown.right, y: my + foot))
        mark(edges.bottom, from: CGPoint(x: mx - foot, y: shown.bottom), to: CGPoint(x: mx + foot, y: shown.bottom))
        mark(edges.top, from: CGPoint(x: mx - foot, y: shown.top), to: CGPoint(x: mx + foot, y: shown.top))

        // The grid: one square per point, the unit the size is shown in (two screenshot pixels on a
        // Retina display), on the screen's own point boundaries
        let flat = lens.flatRadius
        let grid = CGMutablePath()
        let strength = lens.gridStrength
        if strength > 0, lens.zoom > 0 {
            let reach = flat / lens.zoom                                // points the flat middle shows each way
            for x in stride(from: (lens.focus.x - reach).rounded(.up), through: lens.focus.x + reach, by: 1) {
                grid.move(to: CGPoint(x: lens.shown(x: x), y: my - flat)); grid.addLine(to: CGPoint(x: lens.shown(x: x), y: my + flat))
            }
            for y in stride(from: (lens.focus.y - reach).rounded(.up), through: lens.focus.y + reach, by: 1) {
                grid.move(to: CGPoint(x: mx - flat, y: lens.shown(y: y))); grid.addLine(to: CGPoint(x: mx + flat, y: lens.shown(y: y)))
            }
        }

        CATransaction.instant {
            lensLines.setPath(arms, duration: glide)
            lensFeet.setPath(plain, duration: glide)
            lensCountedFeet.setPath(counted, duration: glide)
            lensGrid.path = grid
            lensGrid.opacity = Float(0.2 * strength)
            // The grid layer covers the flat middle, with the window's coordinates inside it, so its
            // fade (a mask the size of the layer) is centered on the lens
            lensGrid.bounds = CGRect(x: mx - flat, y: my - flat, width: flat * 2, height: flat * 2)
            lensGrid.position = CGPoint(x: mx, y: my)
            lensGridFade.frame = lensGrid.bounds
        }
    }

    /// Four arms with a gap around the cursor, and a dot on it. An edge inside the gap leaves an empty
    /// arm, so the path always has the same elements and can morph.
    private func armsPath(cursor: NSPoint, tips: Tips) -> CGPath {
        let (cx, cy, gap) = (cursor.x, cursor.y, centerGap)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: min(tips.left, cx - gap), y: cy))
        path.addLine(to: CGPoint(x: cx - gap, y: cy))
        path.move(to: CGPoint(x: cx + gap, y: cy))
        path.addLine(to: CGPoint(x: max(tips.right, cx + gap), y: cy))
        path.move(to: CGPoint(x: cx, y: min(tips.bottom, cy - gap)))
        path.addLine(to: CGPoint(x: cx, y: cy - gap))
        path.move(to: CGPoint(x: cx, y: cy + gap))
        path.addLine(to: CGPoint(x: cx, y: max(tips.top, cy + gap)))
        path.move(to: CGPoint(x: cx - 0.5, y: cy))
        path.addLine(to: CGPoint(x: cx + 0.5, y: cy))
        return path
    }

    // MARK: - Launch

    /// Grow the arms out of the center with their end marks, over `duration`, and fade the pill in.
    /// Hidden until then with `hideForDrag()`; a mouse move on the way completes them at once.
    package func reveal(over duration: CFTimeInterval) {
        let (cx, cy, gap) = (cursorPosition.x, cursorPosition.y, centerGap)
        let feet = [(leftFoot, cx - gap - tips.left, 0), (rightFoot, cx + gap - tips.right, 0),
                    (bottomFoot, 0, cy - gap - tips.bottom), (topFoot, 0, cy + gap - tips.top)]
        CATransaction.instant {
            linesLayer.opacity = 1
            for layer in lensLayers { layer.isHidden = false }
        }
        isShown = true
        if duration > 0 {
            let arms = linesLayer.path
            linesLayer.setPath(armsPath(cursor: cursorPosition, tips: (cx, cx, cy, cy)))
            linesLayer.setPath(arms, duration: duration)
            for (foot, dx, dy) in feet {
                guard let path = foot.path else { continue }
                var toCenter = CGAffineTransform(translationX: dx, y: dy)
                foot.setPath(path.copy(using: &toCenter))
                foot.setPath(path, duration: duration)
            }
        }
        CATransaction.animated(duration: duration > 0 ? duration : 0.01) {
            for (foot, _, _) in feet { foot.opacity = 1 }
        }
        CATransaction.animated(duration: DesignTokens.Animation.fast) {
            for pillLayer in pillLayers { pillLayer.opacity = 1 }
        }
    }

    private var pillLayers: [CALayer] {
        pill.allLayers
    }

    // MARK: - Pill layout

    private func layoutPill(cx: CGFloat, cy: CGFloat, vw: CGFloat, w: Int, h: Int, lens: Lens = Lens()) {
        let wLabAttr = PillRenderer.labelText("W")
        let hLabAttr = PillRenderer.labelText("H")
        let wValAttr = PillRenderer.valueText(w)
        let hValAttr = PillRenderer.valueText(h)
        let wLabW = ceil(wLabAttr.size().width)
        let hLabW = ceil(hLabAttr.size().width)
        let wValW = ceil(wValAttr.size().width)
        let hValW = ceil(hValAttr.size().width)
        let textH = ceil(wValAttr.size().height)

        let wSectionW = wPadLeft + wLabW + labelValueGap + wValW + wPadRight
        let hSectionW = hPadLeft + hLabW + labelValueGap + hValW + hPadRight
        let totalPillW = wSectionW + sectionGap + hSectionW

        // Position pill near cursor
        var px = round(cx + 12)
        var py = round(cy - 12 - pillHeight)
        var nowOnLeft = px + totalPillW > vw - 12
        if nowOnLeft { px = round(cx - 12 - totalPillW) }
        var nowBelow = py < 12
        if nowBelow { py = round(cy + 12) }

        // With the lens open: out from under the glass, off its lower right
        var flipped = (nowOnLeft != pillIsOnLeft) || (nowBelow != pillIsBelow)
        if lens.isOpen {
            let out = lens.radius * 0.72 + 10
            px = min(max(round(lens.middle.x + out), 6), vw - totalPillW - 6)
            py = min(max(round(lens.middle.y - out - pillHeight), 6), bounds.height - pillHeight - 6)
            (nowOnLeft, nowBelow, flipped) = (false, false, false)
        }
        pillIsOnLeft = nowOnLeft
        pillIsBelow = nowBelow

        let pillBody = {
            let textY = round(py + (self.pillHeight - textH) / 2)

            // W section — set frame for position animation, path at local origin
            let wRect = CGRect(x: px, y: py, width: wSectionW, height: self.pillHeight)
            self.pill.wBgLayer.frame = wRect
            self.pill.wBgLayer.path = PillRenderer.sectionPath(rect: CGRect(origin: .zero, size: wRect.size),
                                         leftRadius: self.outerRadius, rightRadius: self.innerRadius)

            let wLabX = round(wRect.minX + self.wPadLeft)
            self.pill.wLabelLayer.string = wLabAttr
            self.pill.wLabelLayer.frame = CGRect(x: wLabX, y: textY, width: wLabW, height: textH)

            let wValX = round(wLabX + wLabW + self.labelValueGap)
            self.pill.wValueLayer.string = wValAttr
            self.pill.wValueLayer.frame = CGRect(x: wValX, y: textY, width: wValW, height: textH)

            // H section — set frame for position animation, path at local origin
            let hRect = CGRect(x: px + wSectionW + self.sectionGap, y: py, width: hSectionW, height: self.pillHeight)
            self.pill.hBgLayer.frame = hRect
            self.pill.hBgLayer.path = PillRenderer.sectionPath(rect: CGRect(origin: .zero, size: hRect.size),
                                         leftRadius: self.innerRadius, rightRadius: self.outerRadius)

            let hLabX = round(hRect.minX + self.hPadLeft)
            self.pill.hLabelLayer.string = hLabAttr
            self.pill.hLabelLayer.frame = CGRect(x: hLabX, y: textY, width: hLabW, height: textH)

            let hValX = round(hLabX + hLabW + self.labelValueGap)
            self.pill.hValueLayer.string = hValAttr
            self.pill.hValueLayer.frame = CGRect(x: hValX, y: textY, width: hValW, height: textH)
        }

        if flipped {
            CATransaction.animated(duration: DesignTokens.Animation.fast, pillBody)
        } else {
            CATransaction.instant(pillBody)
        }
    }

    // MARK: - Foot helper

    private func updateFoot(_ foot: CAShapeLayer, edge: EdgeHit?, absorbed: Bool, glide: CFTimeInterval?, p1: CGPoint, p2: CGPoint) {
        guard edge != nil else {
            foot.setPath(nil)
            return
        }
        let path = CGMutablePath()
        path.move(to: p1)
        path.addLine(to: p2)
        foot.setPath(path, duration: glide)
        foot.strokeColor = absorbed ? absorbedFootColor : lineColor
        foot.lineWidth = absorbed ? 2.0 : 1.0
        foot.compositingFilter = absorbed ? nil : BlendMode.difference
    }
}
