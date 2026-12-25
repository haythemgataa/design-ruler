import CoreGraphics
import Foundation

// Zoom is a lens: a glass circle on the cursor that shows the screenshot enlarged around the pixel
// under it. Nothing else on screen scales or pans, so a point of the window is always the same
// point of the capture. See CLAUDE.md section 8.

/// The lens's look and timing, as settled in the browser prototype (its size since, by eye).
package enum LensLook {
    /// Across, at 2x zoom: the smallest it stays open at.
    package static let diameterAt2x: CGFloat = 440
    /// Added to that for every further doubling of the zoom.
    package static let growthPerStep: CGFloat = 60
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
    /// Scrolling or pinching this far, in doublings of the zoom, opens the lens straight to 2x, and
    /// as far back from 2x closes it: it never stays in between, and a stray touch does neither.
    package static let openingEffort: CGFloat = 0.15
    /// Roughly how long a change of zoom takes to settle.
    package static let zoomTime: CFTimeInterval = 0.25
    /// The point grid is fully in at this zoom, and starts coming in at half of it.
    package static let gridFrom: CGFloat = 8
}

/// The lens for one frame: how far in, and where.
package struct Lens: Equatable {
    /// How far in. 1 is closed.
    package var zoom: CGFloat = 1
    /// The point of the screen the lens enlarges around, in window coordinates: the middle of the
    /// pixel under the cursor, or (for a guide) the pixel boundary the guide is on.
    package var focus: CGPoint = .zero
    /// Where the lens's own middle is on screen: `focus`, or the top left corner of its pixel. A pixel
    /// boundary, so at a whole zoom every enlarged pixel covers whole pixels of the screen.
    package var middle: CGPoint = .zero

    /// On its way back to 1x.
    package var isClosing = false

    /// The zoom to tell the user, nil if there is none to tell. The lens only passes through less than
    /// 2x, on its way open or closed.
    package var toldZoom: CGFloat? { isOpen && !isClosing ? max(zoom, 2) : nil }

    package init(zoom: CGFloat = 1, focus: CGPoint = .zero, middle: CGPoint? = nil) {
        (self.zoom, self.focus, self.middle) = (zoom, focus, middle ?? focus)
    }

    /// The lens over `spot`, counted in screenshot pixels from the top left: x.5 is the middle of a
    /// pixel, a whole number the boundary before it. The screen is `screenHeight` points high, at
    /// `scale` pixels a point.
    package init(zoom: CGFloat, spot: CGPoint, screenHeight: CGFloat, scale: CGFloat) {
        self.zoom = zoom
        focus = CGPoint(x: spot.x / scale, y: screenHeight - spot.y / scale)
        middle = CGPoint(x: spot.x.rounded(.down) / scale, y: screenHeight - spot.y.rounded(.down) / scale)
    }

    /// The lens over the middle of the screenshot pixel `pixel`, counted from the top left.
    package init(zoom: CGFloat, pixel: (x: Int, y: Int), screenHeight: CGFloat, scale: CGFloat) {
        self.init(zoom: zoom, spot: CGPoint(x: CGFloat(pixel.x) + 0.5, y: CGFloat(pixel.y) + 0.5), screenHeight: screenHeight, scale: scale)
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

    /// The flat middle, where a point of the picture is exactly where `shown` says. In the curved
    /// edge around it the glass moves the picture, and lines run back to their real place: see `LensLines`.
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

    /// How far from the lens's middle an edge shows that is `distance` points of the screen from it.
    /// Nil outside the flat middle, where the lens doesn't show it: a line to it runs to the rim.
    package func reach(of distance: CGFloat) -> CGFloat? {
        distance * zoom <= flatRadius ? distance * zoom : nil
    }

    /// The straight line between two points of the window as it crosses the lens: enlarged and straight
    /// in the flat middle, then back to its real place at the rim. Empty if it doesn't cross.
    package func path(from a: CGPoint, to b: CGPoint) -> CGPath {
        let path = CGMutablePath()
        let length = hypot(b.x - a.x, b.y - a.y)
        guard isOpen, length > 0 else { return path }
        // Along the line, counted from its nearest point to the lens's middle
        let way = CGPoint(x: (b.x - a.x) / length, y: (b.y - a.y) / length)
        let from = CGPoint(x: a.x - focus.x, y: a.y - focus.y)
        let start = from.x * way.x + from.y * way.y, end = start + length
        let nearest = CGPoint(x: from.x - start * way.x, y: from.y - start * way.y)
        let off = hypot(nearest.x, nearest.y)
        guard off < radius else { return path }
        let half = sqrt(radius * radius - off * off)
        let first = max(start, -half), last = min(end, half)
        guard last > first else { return path }

        // Evenly along the line as it shows, not as it is: most of it on screen is the flat middle
        func along(shownAt r: CGFloat) -> CGFloat {
            let place = LensLines.place(shownAt: r, zoom: zoom, radius: radius)
            return sqrt(max(place * place - off * off, 0))
        }
        let closest = LensLines.shown(off, zoom: zoom, radius: radius) ?? radius
        let steps = 40
        var stops: [CGFloat] = [first, last]
        for i in 0...steps {
            // Closer together at both ends: near its closest point the line runs around the middle
            let t = (1 - cos(CGFloat(i) / CGFloat(steps) * .pi)) / 2
            let s = along(shownAt: closest + (radius - closest) * t)
            stops += [s, -s].filter { $0 > first && $0 < last }
        }
        for (i, s) in stops.sorted().enumerated() {
            let x = nearest.x + s * way.x, y = nearest.y + s * way.y, distance = hypot(x, y)
            let grown = distance > 0 ? (LensLines.shown(min(distance, radius), zoom: zoom, radius: radius) ?? radius) / distance : zoom
            let point = CGPoint(x: middle.x + x * grown, y: middle.y + y * grown)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    /// The part of a line between two points of the window to draw in the lens. An end in the curved
    /// edge isn't shown there, so the line stops where it leaves the flat middle toward it; an end past
    /// the rim is left alone. Nil if nothing is left.
    package func shownPart(from a: CGPoint, to b: CGPoint) -> (from: CGPoint, to: CGPoint)? {
        let length = hypot(b.x - a.x, b.y - a.y), flat = flatRadius / zoom
        guard length > 0 else { return nil }
        func isHidden(_ p: CGPoint) -> Bool {
            let distance = hypot(p.x - focus.x, p.y - focus.y)
            return distance > flat && distance < radius
        }
        guard isHidden(a) || isHidden(b) else { return (a, b) }
        // Where the line crosses the flat middle, counted along it from `a`
        let way = CGPoint(x: (b.x - a.x) / length, y: (b.y - a.y) / length)
        let nearest = (focus.x - a.x) * way.x + (focus.y - a.y) * way.y
        let off = hypot(a.x + nearest * way.x - focus.x, a.y + nearest * way.y - focus.y)
        guard off < flat else { return nil }
        let half = sqrt(flat * flat - off * off)
        let start = isHidden(a) ? max(nearest - half, 0) : 0, end = isHidden(b) ? min(nearest + half, length) : length
        guard end > start else { return nil }
        return (CGPoint(x: a.x + start * way.x, y: a.y + start * way.y), CGPoint(x: a.x + end * way.x, y: a.y + end * way.y))
    }

    /// The largest the lens gets, for sizing what draws it.
    package static var largestDiameter: CGFloat { Lens(zoom: LensLook.highestZoom).diameter }
}

/// How lines cross the lens. In its flat middle they are exactly where the enlarged picture is. From
/// there to the rim they come back to their real place on screen, so a line meets itself at the rim:
/// a guide off the middle bows out around it, like a meridian on a globe.
///
/// They don't follow the picture through the curved edge: the glass (`LensRenderer`) turns that
/// around and shows it a second time, mirrored, and a line drawn that way curls up.
package enum LensLines {
    /// How far from the lens's middle, in points on screen, the place shows that is `r` points from it
    /// in a lens of `radius` at `zoom`.
    package static func place(shownAt r: CGFloat, zoom: CGFloat, radius: CGFloat) -> CGFloat {
        let flat = radius * LensLook.flatMiddle
        let t = max(r - flat, 0) / (radius - flat)
        return r / zoom + radius * (1 - 1 / zoom) * t * t * t
    }

    /// Where a place `distance` points from the lens's middle shows: the other way around.
    /// Nil past the rim.
    package static func shown(_ distance: CGFloat, zoom: CGFloat, radius: CGFloat) -> CGFloat? {
        let flat = radius * LensLook.flatMiddle
        if distance * zoom <= flat { return distance * zoom }
        guard distance <= radius else { return nil }
        var near = flat, far = radius
        for _ in 0..<24 {
            let r = (near + far) / 2
            if place(shownAt: r, zoom: zoom, radius: radius) < distance { near = r } else { far = r }
        }
        return (near + far) / 2
    }
}

/// The zoom the user has asked for, counted in doublings, and the easing toward it.
package struct ZoomControl: Equatable {
    /// log2 of the zoom asked for: 0 is 1x, 1 is 2x, 4 is 16x. Scrolling and pinching move it
    /// smoothly from 1 up, and never leave it between 0 and 1.
    package private(set) var level: CGFloat = 0
    /// How far a scroll or pinch has gone toward opening the closed lens, or closing it from 2x.
    private var effort: CGFloat = 0

    package init() {}

    package static var highestLevel: CGFloat { log2(LensLook.highestZoom) }
    package var target: CGFloat { pow(2, level) }

    /// Scroll or pinch: `steps` doublings in (or out, if negative). From 1x it opens straight to 2x,
    /// and from 2x it closes, each once the scroll has gone `openingEffort` that way.
    package mutating func nudge(by steps: CGFloat) {
        if level == 0 {
            effort = max(effort + steps, 0)
            if effort >= LensLook.openingEffort { (level, effort) = (1, 0) }
        } else if level + steps < 1 {
            effort += level + steps - 1
            level = 1
            if effort <= -LensLook.openingEffort { reset() }
        } else {
            level = min(level + steps, Self.highestLevel)
            effort = 0
        }
    }

    /// A new scroll or pinch starts: what an earlier one left unfinished doesn't count toward it.
    package mutating func startGesture() { effort = 0 }

    /// Z: on to the next whole doubling, and back to 1x after the highest.
    package mutating func stepUp() {
        let next = level.rounded() + 1
        level = next > Self.highestLevel ? 0 : next
        effort = 0
    }

    package mutating func reset() { (level, effort) = (0, 0) }

    /// The zoom to show `dt` seconds after showing `zoom`: it closes a fixed share of the remaining
    /// ratio per moment, so 2x to 4x moves like 4x to 8x, and lands exactly on the target.
    package func eased(from zoom: CGFloat, after dt: CFTimeInterval, time: CFTimeInterval = LensLook.zoomTime) -> CGFloat {
        guard time > 0 else { return target }
        let share = 1 - exp(-dt / (time / 4))
        let next = exp(log(zoom) + (log(target) - log(zoom)) * share)
        return abs(next - target) <= 0.002 ? target : next
    }
}
