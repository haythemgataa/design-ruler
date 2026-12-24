import AppKit

package final class EdgeDetector {
    private var colorMap: ColorMap?
    package private(set) var skipCounts = (left: 0, right: 0, top: 0, bottom: 0)
    private var lastCursorPosition: CGPoint?
    /// Count 1px Borders: a box measures with its own border. Off, no border counts.
    package var countsBorders = true
    /// Lines Pass Through Text: a line runs through text and icons to the edge of what they sit
    /// in. Off, they stop it like anything else. A drag snaps to them either way. Changing it
    /// starts the arrow presses over: they counted edges of the other kind.
    package var passesThroughText = true {
        didSet { if passesThroughText != oldValue { skipCounts = (0, 0, 0, 0) } }
    }
    /// Every box of text handed over so far, in the capture's pixels.
    private var text: [CGRect] = []

    package init() {}

    /// Apply a screen capture taken before the window exists. Call from main thread.
    package func applyCapture(cgImage: CGImage, screenFrame: CGRect) {
        colorMap = ColorMap(capture: cgImage, screenFrame: screenFrame)
        text = []
    }

    // MARK: - Text

    /// Hand over text found in the capture: boxes in its pixels, top-left origin. It adds to
    /// what was handed over before, since a screen is read a tile at a time. Reads the capture's
    /// ink on this thread if nobody has (`ColorMap.setText`): for tests, not for a whole screen.
    package func addText(_ boxes: [CGRect]) {
        text += boxes
        colorMap?.setText(text)
    }

    /// Take what lines pass through, worked out off the main thread from `pixels`.
    package func setText(_ mask: TextMask) {
        colorMap?.setText(mask)
    }

    /// The capture's bytes, for `Ink` to read off the main thread.
    package var pixels: Pixels? { colorMap?.pixels }

    /// The rectangles of ink to fade (`TextMask.areas`).
    package var textAreas: [ColorMap.TextArea] { colorMap?.textAreas ?? [] }

    /// The color an area's text sits on, in the capture's own color space.
    package func color(of area: ColorMap.TextArea, alpha: CGFloat = 1) -> CGColor? {
        colorMap?.color(of: area, alpha: alpha)
    }

    /// The reading where the cursor last was, with the arrow presses made since. For when what a
    /// scan sees changes under a still cursor: text was found, or passing through it was switched.
    package func reread() -> DirectionalEdges? {
        lastCursorPosition.flatMap { currentEdges(at: $0) }
    }

    /// Called on every mouse move. Resets skip counts, returns edges.
    /// Point is in AppKit screen coords (bottom-left origin).
    package func onMouseMoved(at appKitPoint: NSPoint) -> DirectionalEdges? {
        moved(to: CoordinateConverter.appKitToAX(appKitPoint))
    }

    /// The same, with the point in the capture's own coordinates (CG, top-left origin).
    package func moved(to point: CGPoint) -> DirectionalEdges? {
        skipCounts = (0, 0, 0, 0)
        lastCursorPosition = point
        return currentEdges(at: point)
    }

    /// Scan the capture at point (CG coords) with current skip counts. The scan finds each edge
    /// and the 1px border behind it; whether a border counts is up to whose it is.
    private func currentEdges(at point: CGPoint) -> DirectionalEdges? {
        guard let map = colorMap else { return nil }
        return map.scan(from: point,
                        skipLeft: skipCounts.left, skipRight: skipCounts.right,
                        skipTop: skipCounts.top, skipBottom: skipCounts.bottom,
                        findingSides: countsBorders, passingText: passesThroughText)
            .edges(countingOwnBorders: countsBorders)
    }

    package enum Direction { case left, right, top, bottom }

    /// Arrow key: push edge further away. Returns updated edges, or nil once the line already
    /// runs to the screen edge in that direction.
    package func incrementSkip(_ direction: Direction) -> DirectionalEdges? {
        guard let p = lastCursorPosition else { return nil }
        let before = currentEdges(at: p)
        changeSkip(direction, by: 1)
        let after = currentEdges(at: p)
        // No edge before or after: past the last edge. Stop at the screen edge, or presses pile up
        // skips there that Shift+arrow has to take back one by one
        if before?.edge(direction) == nil && after?.edge(direction) == nil {
            changeSkip(direction, by: -1)
            return nil
        }
        return after
    }

    private func changeSkip(_ direction: Direction, by delta: Int) {
        switch direction {
        case .left:   skipCounts.left = max(0, skipCounts.left + delta)
        case .right:  skipCounts.right = max(0, skipCounts.right + delta)
        case .top:    skipCounts.top = max(0, skipCounts.top + delta)
        case .bottom: skipCounts.bottom = max(0, skipCounts.bottom + delta)
        }
    }

    /// Snap a user-drawn rectangle to the object inside it.
    /// `windowRect` is in AppKit window-local coords; `screenBounds` is the screen's AppKit frame.
    /// Returns snapped rect in window-local AppKit coords, or nil if snap fails.
    package func snapSelection(windowRect: CGRect, screenBounds: CGRect) -> CGRect? {
        // Window-local AppKit -> screen AppKit -> CG (flip Y), and back
        let screenRect = windowRect.offsetBy(dx: screenBounds.origin.x, dy: screenBounds.origin.y)
        guard let snapped = snap(CoordinateConverter.appKitRectToCG(screenRect)) else { return nil }
        return CoordinateConverter.cgRectToAppKit(snapped).offsetBy(dx: -screenBounds.origin.x, dy: -screenBounds.origin.y)
    }

    /// The same, with the rect in the capture's own coordinates (CG, top-left origin). A drag is
    /// around its object, so the object's border is its own: a drag around a box reads what
    /// hovering in it reads.
    package func snap(_ rect: CGRect) -> CGRect? {
        colorMap?.snap(rect, countingBorder: countsBorders)
    }

    /// Shift+Arrow: bring edge back closer. Returns updated edges, or nil when it's already the
    /// nearest one.
    package func decrementSkip(_ direction: Direction) -> DirectionalEdges? {
        let counts = skipCounts
        changeSkip(direction, by: -1)
        guard let p = lastCursorPosition, skipCounts != counts else { return nil }
        return currentEdges(at: p)
    }
}
