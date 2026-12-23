import AppKit

// What is left of the full-screen zoom, which the lens replaced (Lens.swift). Alignment Guides
// still places its lines through this mapping, always at 1x with no pan, where it changes
// nothing. To be removed together with those parameters.

/// The zoom levels the overlay used to cycle through.
package enum ZoomLevel: CGFloat {
    case one = 1.0
}

/// A zoom level and pan offset. Always 1x and zero now.
package struct ZoomState {
    package var level: ZoomLevel = .one
    package var panOffset: CGPoint = .zero

    package init() {}
}

/// A capture point as a window point: the same point, at 1x.
package func capturePointToWindowPoint(_ capturePoint: NSPoint, zoomState: ZoomState) -> NSPoint {
    let s = zoomState.level.rawValue
    return NSPoint(x: (capturePoint.x + zoomState.panOffset.x) * s, y: (capturePoint.y + zoomState.panOffset.y) * s)
}
