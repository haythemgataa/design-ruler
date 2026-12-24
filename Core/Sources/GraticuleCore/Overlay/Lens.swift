import CoreGraphics
import Foundation

// Zoom is a lens: a glass circle on the cursor that shows the screenshot enlarged around the pixel
// under it. Nothing else on screen scales or pans, so a point of the window is always the same
// point of the capture. See CLAUDE.md section 8.

/// The lens's look and timing, as settled in the browser prototype.
package enum LensLook {
    /// Across, at 2x zoom.
    package static let diameterAt2x: CGFloat = 320
    /// Added to that for every further doubling of the zoom.
    package static let growthPerStep: CGFloat = 100
    package static let shadowOpacity: Float = 0.2
    /// The share of the radius that is flat glass, where pixels are exactly where they show.
    package static let flatMiddle: CGFloat = 0.75
    /// How far the curved edge pulls its picture back toward the middle, in radii.
    package static let bend: Float = 0.6
    /// How much more blue bends than red, as a share of the bend.
    package static let colorFringe: Float = 0.1
    /// Strength of the edge's highlight and shade.
    package static let depth: Float = 0.11
    package static let ticks: Float = 40
    package static let tickLength: Float = 8
    /// The ring of ticks turns this far for every doubling of the zoom, like a focus ring.
    package static let ringTurnPerStep: CGFloat = .pi / 4
    package static let highestZoom: CGFloat = 16
    /// Roughly how long a change of zoom takes to settle.
    package static let zoomTime: CFTimeInterval = 0.25
    /// The point grid is fully in at this zoom, and starts coming in at half of it.
    package static let gridFrom: CGFloat = 8
}

/// The lens for one frame: how far in, and where.
package struct Lens: Equatable {
    /// How far in. 1 is closed.
    package var zoom: CGFloat = 1
    /// The middle of the pixel under the cursor, in window coordinates: the point of the screen
    /// the lens enlarges around.
    package var focus: CGPoint = .zero
    /// Where the lens's own middle is on screen: a corner of that pixel. A pixel boundary, so at a
    /// whole zoom every enlarged pixel covers whole pixels of the screen.
    package var middle: CGPoint = .zero

    package init(zoom: CGFloat = 1, focus: CGPoint = .zero, middle: CGPoint? = nil) {
        (self.zoom, self.focus, self.middle) = (zoom, focus, middle ?? focus)
    }

    /// The lens over the screenshot pixel `pixel` (counted from the top left) of a screen
    /// `screenHeight` points high, at `scale` pixels a point.
    package init(zoom: CGFloat, pixel: (x: Int, y: Int), screenHeight: CGFloat, scale: CGFloat) {
        self.zoom = zoom
        focus = CGPoint(x: (CGFloat(pixel.x) + 0.5) / scale, y: screenHeight - (CGFloat(pixel.y) + 0.5) / scale)
        middle = CGPoint(x: CGFloat(pixel.x) / scale, y: screenHeight - CGFloat(pixel.y) / scale)
    }

    package var isOpen: Bool { zoom > 1.001 }

    /// How far open, 0 to 1: it opens over the first doubling of the zoom.
    package var opening: CGFloat {
        let open = min(max(zoom - 1, 0), 1)
        return 1 - pow(1 - open, 3)
    }

    /// It opens to `diameterAt2x`, then grows with every further doubling.
    package var diameter: CGFloat {
        LensLook.diameterAt2x * opening + LensLook.growthPerStep * max(0, log2(zoom) - 1)
    }

    package var radius: CGFloat { diameter / 2 }

    /// The flat middle. Marks are only drawn inside it: in the curved edge a pixel isn't where it shows.
    package var flatRadius: CGFloat { radius * LensLook.flatMiddle }

    /// How far the ring of ticks has turned, in radians.
    package var turn: CGFloat { log2(max(zoom, 1)) * LensLook.ringTurnPerStep }

    /// How strongly the point grid shows, 0 to 1.
    package var gridStrength: CGFloat {
        let half = LensLook.gridFrom / 2
        let t = min(max((zoom - half) / half, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Where a point of the window shows inside the lens.
    package func shown(_ point: CGPoint) -> CGPoint {
        CGPoint(x: shown(x: point.x), y: shown(y: point.y))
    }
    package func shown(x: CGFloat) -> CGFloat { middle.x + (x - focus.x) * zoom }
    package func shown(y: CGFloat) -> CGFloat { middle.y + (y - focus.y) * zoom }

    /// The largest the lens gets, for sizing what draws it.
    package static var largestDiameter: CGFloat { Lens(zoom: LensLook.highestZoom).diameter }
}

/// The zoom the user has asked for, counted in doublings, and the easing toward it.
package struct ZoomControl: Equatable {
    /// log2 of the zoom asked for: 0 is 1x, 4 is 16x. Scrolling and pinching move it smoothly.
    package private(set) var level: CGFloat = 0

    package init() {}

    package static var highestLevel: CGFloat { log2(LensLook.highestZoom) }
    package var target: CGFloat { pow(2, level) }

    /// Scroll or pinch: `steps` doublings in (or out, if negative).
    package mutating func nudge(by steps: CGFloat) {
        level = min(max(level + steps, 0), Self.highestLevel)
    }

    /// Z: on to the next whole doubling, and back to 1x after the highest.
    package mutating func stepUp() {
        let next = level.rounded() + 1
        level = next > Self.highestLevel ? 0 : next
    }

    package mutating func reset() { level = 0 }

    /// The zoom to show `dt` seconds after showing `zoom`: it closes a fixed share of the remaining
    /// ratio per moment, so 2x to 4x moves like 4x to 8x, and lands exactly on the target.
    package func eased(from zoom: CGFloat, after dt: CFTimeInterval, time: CFTimeInterval = LensLook.zoomTime) -> CGFloat {
        guard time > 0 else { return target }
        let share = 1 - exp(-dt / (time / 4))
        let next = exp(log(zoom) + (log(target) - log(zoom)) * share)
        return abs(next - target) <= 0.002 ? target : next
    }
}
