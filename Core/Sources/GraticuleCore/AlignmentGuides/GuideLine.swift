import AppKit
import QuartzCore

/// Direction for guide lines. Raw values are the names the app persists.
package enum Direction: String {
    case vertical, horizontal

    package func toggled() -> Direction {
        self == .vertical ? .horizontal : .vertical
    }
}

/// A single guide line rendered as CALayers (line + position pill).
/// Used for both preview line and placed lines.
package final class GuideLine {
    package let direction: Direction
    package var capturePosition: CGFloat
    package let style: GuideLineStyle

    // Layers
    private let lineLayer = CAShapeLayer()
    /// Only the preview has one: placed guides don't say where they are.
    private let pill: GlassPill?

    private weak var parentLayer: CALayer?
    private let scale: CGFloat

    // Hover state
    package private(set) var isHovered = false
    /// Whether the line itself shows (the preview hides under a guide just placed, and while another is hovered).
    package private(set) var isLineVisible = true
    /// How far along the line the pill has to sit from the cursor to clear the zoom lens: its radius, or 0.
    package var pillClearance: CGFloat = 0
    /// The zoom lens's level, to tell with the position. Nil while the lens is closed.
    package var toldZoom: CGFloat?
    package var isInRemoveMode = false
    /// Something else has the pill's place (the launch animation, the color ring): it stays hidden.
    package var holdsPill = false

    // Pill position state (for swap animation)
    private var pillOnFarSide = false
    private var pillBelowOrAfter = false

    /// `pill` is the preview's, which the caller has put in the window. Nil for a placed guide.
    package init(direction: Direction, position: CGFloat, style: GuideLineStyle, pill: GlassPill?, parentLayer: CALayer, scale: CGFloat) {
        self.direction = direction
        self.capturePosition = position
        self.style = style
        self.pill = pill
        self.parentLayer = parentLayer
        self.scale = scale

        setupLayers()
    }

    private func setupLayers() {
        guard let parent = parentLayer else { return }

        // Line layer
        lineLayer.strokeColor = style.color
        lineLayer.lineWidth = 1.0
        lineLayer.fillColor = nil
        if style.useDifferenceBlend {
            lineLayer.compositingFilter = BlendMode.difference
        }
        lineLayer.contentsScale = scale
        parent.addSublayer(lineLayer)
    }

    /// Convert capture-space position to window-space for rendering.
    private func renderPosition(direction dir: Direction, zoomState: ZoomState) -> CGFloat {
        if dir == .vertical {
            return (capturePosition + zoomState.panOffset.x) * zoomState.level.rawValue
        } else {
            return (capturePosition + zoomState.panOffset.y) * zoomState.level.rawValue
        }
    }

    /// Build a full-screen line path at the given window-space position.
    private func makeLinePath(direction dir: Direction, renderPos: CGFloat, screenSize: CGSize) -> CGPath {
        let length = dir == .vertical ? screenSize.height : screenSize.width
        return makeSegments([(0, length)], direction: dir, renderPos: renderPos)
    }

    /// Pieces of the line, each from one coordinate along it to another (window-space).
    private func makeSegments(_ segments: [(from: CGFloat, to: CGFloat)], direction dir: Direction, renderPos: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for (from, to) in segments {
            for (i, along) in [from, to].enumerated() {
                let point = dir == .vertical ? CGPoint(x: renderPos, y: along) : CGPoint(x: along, y: renderPos)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }

    /// Update line path, pill position/text based on current capture-space position + cursor location.
    package func update(capturePosition: CGFloat, cursorAlongAxis: CGFloat, screenSize: CGSize, direction: Direction, style: GuideLineStyle, zoomState: ZoomState) {
        self.capturePosition = capturePosition

        let renderPos = renderPosition(direction: direction, zoomState: zoomState)

        // Line update — always instant
        CATransaction.instant {
            lineLayer.setPath(makeLinePath(direction: direction, renderPos: renderPos, screenSize: screenSize))

            lineLayer.strokeColor = style.color
            if style.useDifferenceBlend {
                lineLayer.compositingFilter = BlendMode.difference
            } else {
                lineLayer.compositingFilter = nil
            }
        }

        // Pill update — animated on flip, instant otherwise
        // Pill is positioned at renderPos (window-space) but displays capturePosition (screen-space value)
        layoutPill(renderPosition: renderPos, capturePosition: capturePosition, cursorAlongAxis: cursorAlongAxis, screenSize: screenSize, direction: direction)
    }

    /// Reposition line path from stored capturePosition after zoom/pan change.
    /// Only updates the line path, not the pill (placed lines have hidden pills).
    package func updateRenderPosition(zoomState: ZoomState, screenSize: CGSize) {
        let renderPos = renderPosition(direction: direction, zoomState: zoomState)
        CATransaction.instant {
            lineLayer.setPath(makeLinePath(direction: direction, renderPos: renderPos, screenSize: screenSize))
        }
    }

    private func layoutPill(renderPosition: CGFloat, capturePosition: CGFloat, cursorAlongAxis: CGFloat, screenSize: CGSize, direction: Direction) {
        guard let pill else { return }      // a placed guide
        let content = GlassPill.Content.position(axis: direction == .vertical ? "X" : "Y", value: Int(round(capturePosition)), zoom: toldZoom)
        pill.show(isInRemoveMode ? .action("Remove") : content, morphs: true, anchor: .start)
        let (pillW, pillHeight) = (pill.size.width, pill.size.height)

        // Position pill offset from line
        var pillX: CGFloat
        var pillY: CGFloat
        var nowFarSide = false
        var nowBelowOrAfter = false

        if direction == .vertical {
            // Vertical line: pill to the right (or left if near right edge)
            let onRight = renderPosition + 8 + pillW < screenSize.width - 12
            nowFarSide = !onRight
            pillX = onRight ? renderPosition + 8 : renderPosition - 8 - pillW

            // Position along axis relative to cursor (12px offset, past the zoom lens if it's open)
            pillY = cursorAlongAxis - 12 - pillClearance - pillHeight
            nowBelowOrAfter = pillY < 12
            if nowBelowOrAfter { pillY = cursorAlongAxis + 12 + pillClearance }
        } else {
            // Horizontal line: pill above (or below if near top)
            let above = renderPosition - 8 - pillHeight > 12
            nowFarSide = !above
            pillY = above ? renderPosition - 8 - pillHeight : renderPosition + 8

            // Position along axis relative to cursor (12px offset, past the zoom lens if it's open)
            pillX = cursorAlongAxis + 12 + pillClearance
            nowBelowOrAfter = pillX + pillW > screenSize.width - 12
            if nowBelowOrAfter {
                pillX = cursorAlongAxis - 12 - pillClearance - pillW
            }
        }

        // Detect flip
        let flipped = (nowFarSide != pillOnFarSide) || (nowBelowOrAfter != pillBelowOrAfter)
        pillOnFarSide = nowFarSide
        pillBelowOrAfter = nowBelowOrAfter

        pill.move(to: CGPoint(x: pillX, y: pillY), glides: flipped)
        pill.isShown = !holdsPill
    }

    /// Set hover state: red + dashed line visual on placed lines.
    package func setHovered(_ isHovered: Bool, cursorPosition: CGPoint) {
        CATransaction.instant {
            if isHovered {
                self.isHovered = true
                lineLayer.strokeColor = DesignTokens.Color.hoverRed
                lineLayer.lineDashPattern = [4, 3]
                lineLayer.compositingFilter = nil
            } else {
                self.isHovered = false
                lineLayer.strokeColor = style.color
                lineLayer.lineDashPattern = nil
                if style.useDifferenceBlend {
                    lineLayer.compositingFilter = BlendMode.difference
                }
            }
        }
    }

    /// Bring the pill in, out of a drop: its place is its own again.
    package func bringPillIn() {
        guard holdsPill else { return }
        holdsPill = false
        pill?.split()
    }

    /// Hide the pill until `bringPillIn`.
    package func hidePill() {
        holdsPill = true
        pill?.isShown = false
    }

    /// Show or hide the line layer (used to hide preview line during hover-to-remove).
    package func setLineVisible(_ visible: Bool) {
        isLineVisible = visible
        CATransaction.instant {
            lineLayer.opacity = visible ? 1.0 : 0
        }
    }

    /// Grow the line out of the click that placed it, to both edges of the screen.
    /// `along` is the click's window-space coordinate along the line.
    package func drawOut(from along: CGFloat, zoomState: ZoomState, screenSize: CGSize) {
        let renderPos = renderPosition(direction: direction, zoomState: zoomState)
        lineLayer.setPath(makeSegments([(along, along)], direction: direction, renderPos: renderPos))
        lineLayer.setPath(makeLinePath(direction: direction, renderPos: renderPos, screenSize: screenSize),
                          duration: DesignTokens.Animation.guideDraw)
    }

    /// Open the line at the click that removed it, run both halves off the screen, then remove it.
    package func part(at along: CGFloat, zoomState: ZoomState, screenSize: CGSize) {
        let renderPos = renderPosition(direction: direction, zoomState: zoomState)
        let length = direction == .vertical ? screenSize.height : screenSize.width
        CATransaction.begin()
        CATransaction.setCompletionBlock { self.removeLayers() }  // keeps the line alive until it's gone
        lineLayer.setPath(makeSegments([(0, along), (along, length)], direction: direction, renderPos: renderPos))
        lineLayer.setPath(makeSegments([(0, 0), (length, length)], direction: direction, renderPos: renderPos),
                          duration: DesignTokens.Animation.guidePart, timing: .easeIn)
        CATransaction.commit()
    }

    private func removeLayers() {
        lineLayer.removeFromSuperlayer()
    }
}
