import AppKit

package enum CorrectionMode: String {
    case smart = "smart"
    case include = "include"
    case none = "none"
}

package final class EdgeDetector {
    private var colorMap: ColorMap?
    package private(set) var skipCounts = (left: 0, right: 0, top: 0, bottom: 0)
    private var lastCursorPosition: CGPoint?
    package var correctionMode: CorrectionMode = .smart

    package init() {}

    /// Apply a screen capture taken before the window exists. Call from main thread.
    package func applyCapture(cgImage: CGImage, screenFrame: CGRect) {
        colorMap = ColorMap(capture: cgImage, screenFrame: screenFrame)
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

    /// Scan the capture at point (CG coords) with current skip counts. One scan serves every mode:
    /// it finds each edge and the 1px border behind it, and the mode decides whether that counts.
    private func currentEdges(at point: CGPoint) -> DirectionalEdges? {
        guard let map = colorMap else { return nil }
        let scan = map.scan(from: point,
                            skipLeft: skipCounts.left, skipRight: skipCounts.right,
                            skipTop: skipCounts.top, skipBottom: skipCounts.bottom)
        switch correctionMode {
        case .include: return scan.edges(countingBorders: true)
        case .none: return scan.edges(countingBorders: false)
        case .smart: return smartEdges(scan, in: map.screenFrame)
        }
    }

    /// Smart mode: try all 4 per-edge combinations per axis,
    /// pick the combo whose displayed dimension lands on the 4px grid.
    private func smartEdges(_ scan: ColorMap.Scan, in sf: CGRect) -> DirectionalEdges {
        let absorbed = scan.edges(countingBorders: true)
        let normal = scan.edges(countingBorders: false)
        let point = scan.cursor

        // Cursor-to-screen-boundary distances (used when an edge is nil)
        let fbLeft = point.x - sf.origin.x
        let fbRight = sf.origin.x + sf.width - point.x
        let fbTop = point.y - sf.origin.y
        let fbBottom = sf.origin.y + sf.height - point.y

        let (finalLeft, finalRight) = bestCombo(
            absA: absorbed.left, absB: absorbed.right,
            normA: normal.left, normB: normal.right,
            fallbackA: fbLeft, fallbackB: fbRight
        )
        let (finalTop, finalBottom) = bestCombo(
            absA: absorbed.top, absB: absorbed.bottom,
            normA: normal.top, normB: normal.bottom,
            fallbackA: fbTop, fallbackB: fbBottom
        )

        return DirectionalEdges(cursorPosition: point, origin: scan.origin,
                                left: finalLeft, right: finalRight,
                                top: finalTop, bottom: finalBottom)
    }

    /// Try all 4 combinations of absorbed/normal for an opposing edge pair.
    /// Computes the full displayed dimension (using fallback for nil edges)
    /// and picks the first combo that lands on the 4px grid.
    /// Prefers more absorption when multiple combos fit.
    private func bestCombo(
        absA: EdgeHit?, absB: EdgeHit?,
        normA: EdgeHit?, normB: EdgeHit?,
        fallbackA: CGFloat, fallbackB: CGFloat
    ) -> (EdgeHit?, EdgeHit?) {
        // 4 combinations ordered by absorption preference (most → least)
        let options: [(EdgeHit?, EdgeHit?)] = [
            (absA, absB),   // both absorbed
            (absA, normB),  // A absorbed, B normal
            (normA, absB),  // A normal, B absorbed
            (normA, normB), // both normal
        ]

        let dims = options.map { pair -> Int in
            let dA = pair.0?.distance ?? fallbackA
            let dB = pair.1?.distance ?? fallbackB
            return Int(dA + dB)
        }

        // If all same, no border was absorbed — use absorbed (default)
        if dims[0] == dims[3] { return (absA, absB) }

        // Pick first combo (most absorption) whose dimension lands on 4px grid
        for i in 0..<4 {
            if dims[i] % 4 == 0 { return options[i] }
        }

        // No combo fits grid — default to absorbed
        return (absA, absB)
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

    /// The same, with the rect in the capture's own coordinates (CG, top-left origin). The mode
    /// applies here as it does to a hover, so a drag around a box reads what hovering in it reads.
    package func snap(_ rect: CGRect) -> CGRect? {
        colorMap?.snap(rect, borders: correctionMode)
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
