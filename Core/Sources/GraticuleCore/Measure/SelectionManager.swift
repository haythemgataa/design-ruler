import AppKit
import QuartzCore

/// Manages the collection of active selection overlays and the drag lifecycle.
/// All coordinates are the window's, which are the capture's: nothing on screen scales.
package final class SelectionManager {
    package private(set) var selections: [SelectionOverlay] = []
    private let parentLayer: CALayer
    /// Where the selections' size pills go: over the outlines, under the zoom lens.
    private let pills: NSView
    private let edgeDetector: EdgeDetector
    private let scale: CGFloat
    /// The zoom lens's group for marks drawn in white: every selection shows in it too.
    private let lensMarks: CALayer?
    /// The lens as last shown.
    private var lens = Lens()

    // Drag state (capture-space)
    private var captureOrigin: CGPoint?
    private var liveSelection: SelectionOverlay?

    package init(parentLayer: CALayer, pills: NSView, lensMarks: CALayer?, edgeDetector: EdgeDetector, scale: CGFloat) {
        self.parentLayer = parentLayer
        self.pills = pills
        self.lensMarks = lensMarks
        self.edgeDetector = edgeDetector
        self.scale = scale
    }

    // MARK: - Drag lifecycle

    /// Start drag at a capture-space point. Creates a live selection overlay.
    package func startDrag(at point: CGPoint) {
        captureOrigin = point
        let captureRect = CGRect(origin: point, size: .zero)
        let sel = SelectionOverlay(captureRect: captureRect, parentLayer: parentLayer, pills: pills, lensMarks: lensMarks, scale: scale)
        liveSelection = sel
    }

    /// Update drag to a point.
    package func updateDrag(to point: CGPoint) {
        guard let origin = captureOrigin, let sel = liveSelection else { return }
        let captureRect = rectFromPoints(origin, point)
        sel.captureRect = captureRect
        sel.updateRect(captureRect, animated: false)
        CATransaction.instant { sel.showInLens(lens) }
    }

    /// End drag and attempt to snap. Returns true if snap succeeded.
    /// `screenBounds` is the screen's AppKit frame.
    package func endDrag(at point: CGPoint, screenBounds: CGRect) -> Bool {
        guard let origin = captureOrigin, let sel = liveSelection else { return false }
        let dragRect = rectFromPoints(origin, point)
        captureOrigin = nil
        liveSelection = nil

        // Minimum drag distance check (in capture-space points)
        guard dragRect.width >= 4, dragRect.height >= 4 else {
            sel.remove(animated: false)
            return false
        }

        // Attempt snap via edge detection — snapSelection expects window-local AppKit coords.
        if let snapped = edgeDetector.snapSelection(windowRect: dragRect, screenBounds: screenBounds) {
            // Truncate like the crosshair pill. On Retina a size can end in .5: a browser draws an
            // 80.4px button as 161 device pixels. Rounding showed 81 where hovering it showed 80
            let w = Int(snapped.width)
            let h = Int(snapped.height)
            sel.animateSnap(to: snapped, w: w, h: h)
            CATransaction.instant { sel.showInLens(lens) }
            selections.append(sel)
            return true
        } else {
            sel.shakeAndRemove()
            return false
        }
    }

    /// Cancel an in-progress drag without snapping.
    package func cancelDrag() {
        captureOrigin = nil
        if let sel = liveSelection {
            sel.remove(animated: false)
            liveSelection = nil
        }
    }

    // MARK: - Hit testing & hover

    package func hitTest(_ point: CGPoint) -> SelectionOverlay? {
        selections.reversed().first { $0.contains(point) }
    }

    package func updateHover(at point: CGPoint) {
        let hovered = hitTest(point)
        for sel in selections {
            sel.setHovered(sel === hovered)
        }
    }

    // MARK: - Zoom lens

    /// Redraw every selection's outline in the lens. Called whenever the lens moves or zooms.
    package func updateLens(_ lens: Lens) {
        self.lens = lens
        CATransaction.instant {
            for sel in selections { sel.showInLens(lens) }
            liveSelection?.showInLens(lens)
        }
    }

    // MARK: - Removal

    package func removeSelection(_ selection: SelectionOverlay) {
        selection.remove(animated: true)
        selections.removeAll { $0 === selection }
    }

    package func clearAll() {
        for sel in selections {
            sel.remove(animated: true)
        }
        selections.removeAll()
    }

    package var hasSelections: Bool { !selections.isEmpty }
    package var isDragging: Bool { captureOrigin != nil }

    // MARK: - Helpers

    private func rectFromPoints(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
               width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}
