import AppKit
import QuartzCore

/// Manages the preview line and collection of placed guide lines.
package final class GuideLineManager {
    private let previewLine: GuideLine
    private var placedLines: [GuideLine] = []

    private var currentDirection: Direction = .vertical
    private var currentStyle: GuideLineStyle = .dynamic

    private let parentLayer: CALayer
    private let scale: CGFloat
    private let screenSize: CGSize

    // Zoom state (set via updateForZoom only)
    private var zoomState = ZoomState()

    /// Extract the window-space coordinate along the guide axis (perpendicular to the line).
    private func alongAxis(_ point: NSPoint) -> CGFloat {
        currentDirection == .vertical ? point.y : point.x
    }

    // Current preview state (for placing) — capture-space
    private var currentPosition: CGFloat = 0
    private var currentCursorAlongAxis: CGFloat = 0

    // Hover state
    package private(set) var hoveredLine: GuideLine? = nil

    /// False while the cursor is on another screen.
    private var isActive = true

    /// The preview line is hidden under the guide just placed, until the cursor moves on.
    private var isPreviewCovered = false

    /// The launch animation is still playing in place of the pill.
    private var isPillHeld = false

    // Color indicator
    private var colorIndicator: ColorRingIndicator?

    package init(parentLayer: CALayer, scale: CGFloat, screenSize: CGSize) {
        self.parentLayer = parentLayer
        self.scale = scale
        self.screenSize = screenSize

        // Create preview line
        self.previewLine = GuideLine(
            direction: .vertical,
            position: 0,
            style: .dynamic,
            isPreview: true,
            parentLayer: parentLayer,
            scale: scale
        )
    }

    /// Update preview line position to follow cursor.
    /// `capturePoint` is in capture-space (caller converts). `windowPoint` is in window-space for color indicator.
    package func updatePreview(capturePoint: NSPoint, windowPoint: NSPoint) {
        let position: CGFloat
        let cursorAlongAxis: CGFloat

        if currentDirection == .vertical {
            position = capturePoint.x
            cursorAlongAxis = capturePoint.y
        } else {
            position = capturePoint.y
            cursorAlongAxis = capturePoint.x
        }

        currentPosition = position
        currentCursorAlongAxis = cursorAlongAxis
        uncoverPreview()

        previewLine.update(
            capturePosition: position,
            cursorAlongAxis: alongAxis(windowPoint),
            screenSize: screenSize,
            direction: currentDirection,
            style: currentStyle,
            zoomState: zoomState
        )

        // Follow cursor with color indicator (window-space)
        colorIndicator?.place(at: windowPoint, direction: currentDirection, screenSize: screenSize)

        // Hide pill when color indicator is showing, or the launch animation hasn't got to it yet
        if isPillHeld || (colorIndicator?.isVisible == true && !previewLine.isInRemoveMode) {
            previewLine.hidePill()
        }
    }

    /// Place a guide line at the current preview position. It grows out of the click.
    package func placeGuide(windowPoint: NSPoint) {
        let newLine = GuideLine(
            direction: currentDirection,
            position: currentPosition,
            style: currentStyle,
            isPreview: false,
            parentLayer: parentLayer,
            scale: scale
        )

        // Update position immediately
        newLine.update(
            capturePosition: currentPosition,
            cursorAlongAxis: currentCursorAlongAxis,
            screenSize: screenSize,
            direction: currentDirection,
            style: currentStyle,
            zoomState: zoomState
        )

        newLine.drawOut(from: alongAxis(windowPoint), zoomState: zoomState, screenSize: screenSize)

        // The preview sits right where the new line grows: it would hide the growth, and in the dynamic
        // color the two would invert each other away
        previewLine.setLineVisible(false)
        isPreviewCovered = true

        placedLines.append(newLine)
    }

    /// Bring the preview line back after placing a guide, unless that guide is being hovered.
    private func uncoverPreview() {
        guard isPreviewCovered else { return }
        isPreviewCovered = false
        if hoveredLine == nil { previewLine.setLineVisible(true) }
    }

    /// Toggle preview direction between vertical and horizontal.
    /// `windowPoint` is needed to compute the window-space cursor-along-axis for pill positioning.
    package func toggleDirection(windowPoint: NSPoint) {
        currentDirection = currentDirection.toggled()
        uncoverPreview()

        // Swap axes: vertical position=x, along=y; horizontal position=y, along=x
        swap(&currentPosition, &currentCursorAlongAxis)

        previewLine.update(
            capturePosition: currentPosition,
            cursorAlongAxis: alongAxis(windowPoint),
            screenSize: screenSize,
            direction: currentDirection,
            style: currentStyle,
            zoomState: zoomState
        )

        // The color ring turns with the guide, and keeps the pill's place
        if let colorIndicator, colorIndicator.isVisible {
            colorIndicator.place(at: windowPoint, direction: currentDirection, screenSize: screenSize)
            previewLine.hidePill()
        }
    }

    /// Cycle to next style preset with color indicator.
    /// `windowPoint` is in window-space for color indicator positioning.
    package func cycleStyle(windowPoint: NSPoint) {
        currentStyle = currentStyle.next()
        uncoverPreview()
        let styleIndex = GuideLineStyle.allCases.firstIndex(of: currentStyle)!

        // Update preview line to new color
        previewLine.update(
            capturePosition: currentPosition,
            cursorAlongAxis: alongAxis(windowPoint),
            screenSize: screenSize,
            direction: currentDirection,
            style: currentStyle,
            zoomState: zoomState
        )

        // Show/update color indicator (window-space)
        let indicator = colorIndicator ?? ColorRingIndicator(parentLayer: parentLayer, scale: scale)
        colorIndicator = indicator
        indicator.onHidden = { [weak self] in self?.showPill() }
        indicator.show(at: windowPoint, activeIndex: styleIndex, direction: currentDirection, screenSize: screenSize)
        previewLine.hidePill()
    }

    /// Get current direction for cursor management.
    package var direction: Direction {
        currentDirection
    }

    /// Get current style index for color indicator.
    private var currentStyleIndex: Int {
        GuideLineStyle.allCases.firstIndex(of: currentStyle)!
    }

    /// Set preview line style (for global color sync across multi-monitor).
    package func setPreviewStyle(_ style: GuideLineStyle) {
        currentStyle = style
    }

    /// Set preview line direction (for global direction sync across multi-monitor).
    package func setDirection(_ direction: Direction) {
        currentDirection = direction
    }

    /// Get current style value (for propagating to coordinator).
    package var currentStyleValue: GuideLineStyle {
        currentStyle
    }

    /// Check for hover over placed lines.
    package var hasHoveredLine: Bool {
        hoveredLine != nil
    }

    /// Update hover state based on cursor position (capture-space).
    package func updateHover(at point: NSPoint) {
        // 5px threshold in screen-space → divide by zoom scale for capture-space comparison
        let threshold = 5.0 / zoomState.level.rawValue
        let newHovered = findNearestLine(to: point, within: threshold)

        if newHovered !== hoveredLine {
            // Unhover old line
            hoveredLine?.setHovered(false, cursorPosition: point)

            // Hover new line
            newHovered?.setHovered(true, cursorPosition: point)

            hoveredLine = newHovered

            // Toggle preview line mode: hide line + show "Remove" pill when hovering
            previewLine.isInRemoveMode = (newHovered != nil)
            previewLine.setLineVisible(newHovered == nil)
        }
    }

    /// Find nearest placed line to point within threshold (both in capture-space).
    private func findNearestLine(to point: NSPoint, within threshold: CGFloat) -> GuideLine? {
        var nearest: GuideLine? = nil
        var minDistance = threshold

        for line in placedLines {
            let distance: CGFloat
            if line.direction == .vertical {
                distance = abs(point.x - line.capturePosition)
            } else {
                distance = abs(point.y - line.capturePosition)
            }

            if distance < minDistance {
                minDistance = distance
                nearest = line
            }
        }

        return nearest
    }

    /// Remove a placed line: it opens at the click and runs off both edges.
    package func removeLine(_ line: GuideLine, windowPoint: NSPoint) {
        line.part(at: line.direction == .vertical ? windowPoint.y : windowPoint.x, zoomState: zoomState, screenSize: screenSize)
        placedLines.removeAll { $0 === line }
        hoveredLine = nil
    }

    /// Reset preview line state after a removal.
    package func resetRemoveMode() {
        previewLine.isInRemoveMode = false
        previewLine.setLineVisible(true)
    }

    /// The launch animation stands in for the preview line and its pill, until `showPillAfterLaunch`
    /// and `showLineAfterLaunch`.
    package func holdForLaunch() {
        isPillHeld = true
        previewLine.hidePill()
        previewLine.setLineVisible(false)
    }

    package func showPillAfterLaunch() {
        isPillHeld = false
        previewLine.fadeInPill()
    }

    package func showLineAfterLaunch() {
        previewLine.setLineVisible(true)
    }

    /// Hide preview line and pill (for multi-monitor deactivation).
    package func hidePreview() {
        isActive = false
        isPreviewCovered = false
        previewLine.setLineVisible(false)
        previewLine.hidePill()
    }

    /// Show preview line (for multi-monitor activation).
    package func showPreview() {
        isActive = true
        isPreviewCovered = false
        previewLine.setLineVisible(true)
    }

    /// The color ring has gone: its place by the cursor is the position pill's again.
    private func showPill() {
        guard isActive else { return }
        let point = capturePointToWindowPoint(currentCapturePoint, zoomState: zoomState)
        previewLine.update(
            capturePosition: currentPosition,
            cursorAlongAxis: alongAxis(point),
            screenSize: screenSize,
            direction: currentDirection,
            style: currentStyle,
            zoomState: zoomState
        )
    }

    private var currentCapturePoint: NSPoint {
        currentDirection == .vertical
            ? NSPoint(x: currentPosition, y: currentCursorAlongAxis)
            : NSPoint(x: currentCursorAlongAxis, y: currentPosition)
    }

    /// Reposition all lines after zoom/pan change.
    package func updateForZoom(_ newZoomState: ZoomState) {
        zoomState = newZoomState

        // Reposition preview line — derive window-space cursor-along-axis from capture-space
        let windowPt = capturePointToWindowPoint(currentCapturePoint, zoomState: zoomState)

        previewLine.update(
            capturePosition: currentPosition,
            cursorAlongAxis: alongAxis(windowPt),
            screenSize: screenSize,
            direction: currentDirection,
            style: currentStyle,
            zoomState: zoomState
        )

        // Reposition all placed lines
        for line in placedLines {
            line.updateRenderPosition(zoomState: zoomState, screenSize: screenSize)
        }
    }
}
