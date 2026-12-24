import CoreGraphics
import Foundation

/// A screen capture's pixels and the scans that find edges in them.
///
/// The pixels are the capture's own bytes, never converted to another color space: only
/// differences between them matter, and a conversion widens the capture's dither (see `init(capture:)`).
package final class ColorMap {
    package let width: Int
    package let height: Int
    package let screenFrame: CGRect  // CG coords: the screen area this covers
    package let scale: CGFloat       // pixels per point (2.0 on Retina)

    private let data: CFData                 // keeps `base` alive
    private let base: UnsafePointer<UInt8>   // 4 bytes per pixel, rows `bytesPerRow` apart
    private let bytesPerRow: Int
    private let colorOffset: Int             // where a pixel's three color bytes start: 0, or 1 after a leading alpha

    /// The numbers the scans run on. A level is one step of an 8-bit channel; a change is measured
    /// on the channel that changes most.
    private enum Tune {
        /// In a flat, clean area a change this large is an edge.
        static let flatEdge: Int32 = 2
        /// Anywhere else, a pixel this far off the color's trend is an edge. The capture's dither
        /// moves a pixel up to 2 levels off its neighbor, a gradient or a soft shadow less than this.
        static let trendEdge: Float = 3.5
        /// A miss up to this size has to last: the next pixel must be `lastingMiss` off the trend
        /// the same way. A larger one is an edge at once, so a one-pixel line still stops the scan.
        static let sureEdge: Float = 5.5
        static let lastingMiss: Float = 2
        /// How fast the trend follows the pixels: the share of each miss that goes into its level and its slope.
        static let levelGain: Float = 0.5
        static let slopeGain: Float = 0.2
        /// Levels per pixel a gradient may climb. Anything steeper reads as an edge.
        static let maxSlope: Float = 8
        /// Pixels each way around the start that must hold no 1-level change for it to count as clean.
        static let cleanReach = 4
        /// A skipped edge is behind once this many pixels in a row are each within `settleStep` of the last.
        static let settleCount = 3
        static let settleStep: Int32 = 3
        /// A 1px border: pixels within `borderSame` of each other, then a change of `borderEdge`.
        static let borderSame: Int32 = 2
        static let borderEdge: Int32 = 4
        /// An in-between pixel is only weighed as anti-aliasing where the two sides are this far apart.
        static let antialiasContrast: Float = 8
        /// How far past a break to look for the larger one a ramp is heading for.
        static let rampReach = 8
    }

    // MARK: - Taking in a capture

    /// Takes the capture's bytes as they are. Converting to sRGB (as drawing into a device RGB
    /// context does) widens the ±1 dither of a wide-gamut display to 4 levels for a saturated
    /// blue and 7 for a green, and costs about 20ms a screen at launch.
    package convenience init?(capture image: CGImage, screenFrame: CGRect) {
        guard image.width > 0, image.height > 0, screenFrame.width > 0 else { return nil }
        if image.bitsPerComponent == 8, image.bitsPerPixel == 32,
           !image.bitmapInfo.contains(.floatComponents), image.decode == nil,
           let offset = Self.colorOffset(of: image), let data = image.dataProvider?.data,
           CFDataGetLength(data) >= image.bytesPerRow * (image.height - 1) + image.width * 4 {
            self.init(data: data, width: image.width, height: image.height, bytesPerRow: image.bytesPerRow,
                      colorOffset: offset, screenFrame: screenFrame)
            return
        }
        // Any other layout: redraw as RGBA in the image's own color space, which converts nothing
        var space = CGColorSpaceCreateDeviceRGB()
        if let own = image.colorSpace, own.model == .rgb, own.supportsOutput { space = own }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        guard let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        self.init(width: image.width, height: image.height, pixels: pixels, screenFrame: screenFrame)
    }

    /// RGBA pixels, 4 bytes each, rows packed.
    package convenience init(width: Int, height: Int, pixels: [UInt8], screenFrame: CGRect) {
        precondition(pixels.count >= width * height * 4)
        self.init(data: Data(pixels) as CFData, width: width, height: height, bytesPerRow: width * 4,
                  colorOffset: 0, screenFrame: screenFrame)
    }

    private init(data: CFData, width: Int, height: Int, bytesPerRow: Int, colorOffset: Int, screenFrame: CGRect) {
        self.data = data
        self.base = CFDataGetBytePtr(data)
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.colorOffset = colorOffset
        self.screenFrame = screenFrame
        self.scale = CGFloat(width) / screenFrame.width
    }

    /// Where the three color bytes sit in a 32-bit pixel. Their order doesn't matter here.
    private static func colorOffset(of image: CGImage) -> Int? {
        guard image.colorSpace?.model == .rgb else { return nil }
        let alphaFirst: Bool
        switch image.alphaInfo {
        case .premultipliedFirst, .first, .noneSkipFirst: alphaFirst = true
        case .premultipliedLast, .last, .noneSkipLast: alphaFirst = false
        default: return nil
        }
        switch image.byteOrderInfo {
        case .orderDefault, .order32Big: return alphaFirst ? 1 : 0
        case .order32Little: return alphaFirst ? 0 : 1    // BGRA, what ScreenCaptureKit returns
        default: return nil
        }
    }

    // MARK: - Pixels

    private typealias Color = SIMD3<Int32>

    @inline(__always) private func color(_ x: Int, _ y: Int) -> Color {
        let p = base + (y * bytesPerRow + x * 4 + colorOffset)
        return Color(Int32(p[0]), Int32(p[1]), Int32(p[2]))
    }

    /// The largest change on any channel.
    @inline(__always) private static func change(_ a: Color, _ b: Color) -> Int32 {
        let d = a &- b
        return pointwiseMax(d, 0 &- d).max()
    }

    @inline(__always) private static func size(_ v: SIMD3<Float>) -> Float {
        pointwiseMax(v, -v).max()
    }

    /// The pixels on a line through (x, y): `step` counts along the scan, `side` across it.
    private struct Line {
        let map: ColorMap
        let x: Int, y: Int, dx: Int, dy: Int
        let reach: Int      // pixels ahead before the capture ends
        let behind: Int     // pixels behind

        init(_ map: ColorMap, x: Int, y: Int, dx: Int, dy: Int) {
            (self.map, self.x, self.y, self.dx, self.dy) = (map, x, y, dx, dy)
            let right = map.width - 1 - x, down = map.height - 1 - y
            reach = dx > 0 ? right : dx < 0 ? x : dy > 0 ? down : y
            behind = dx > 0 ? x : dx < 0 ? right : dy > 0 ? y : down
        }

        /// Unchecked: `step` must be within `-behind...reach`.
        @inline(__always) func color(_ step: Int) -> Color { map.color(x + dx * step, y + dy * step) }

        @inline(__always) func at(_ step: Int) -> Color? {
            step >= -behind && step <= reach ? color(step) : nil
        }

        func across(_ step: Int, _ side: Int) -> Color? {
            let px = x + dx * step + abs(dy) * side, py = y + dy * step + abs(dx) * side
            return px >= 0 && px < map.width && py >= 0 && py < map.height ? map.color(px, py) : nil
        }
    }

    // MARK: - One direction

    /// Where a scan stops: `steps` pixels from its start to the first pixel past the edge, and the
    /// width in pixels of a 1px border that starts there (0 if there is none).
    package struct Stop: Equatable {
        package let steps: Int
        package let border: Int
    }

    /// How the scan reads the area it is in.
    private enum Reading {
        /// Flat and clean: every pixel is within a level of `color`.
        case flat(Color)
        /// Anything else (dither, a gradient, a shadow): the color follows a trend.
        case trend(level: SIMD3<Float>, slope: SIMD3<Float>)
    }

    /// Walk from (x, y) along (dx, dy) to the edge after `skip` nearer ones, looking no further
    /// than `limit` pixels for it. Nil when the capture (or the limit) ends first.
    ///
    /// An edge is a break in the color, not a drift: the scan follows gradients, soft shadows and
    /// the capture's dither, and stops where a pixel leaves what they predict.
    private func walk(x: Int, y: Int, dx: Int, dy: Int, skip: Int = 0, limit: Int = .max) -> Stop? {
        let line = Line(self, x: x, y: y, dx: dx, dy: dy)
        let reach = min(line.reach, limit)
        var reading = self.reading(on: line, at: 0, floor: -line.behind)
        var step = 0
        var skipped = 0

        while true {
            // The next edge: the first pixel that breaks from the area's reading
            var edge = -1
            var before = SIMD3<Float>()     // the color the area would have had there
            var softened = false            // found as a faint edge softened over a pixel
            var i = step + 1
            search: while i <= reach {
                let pixel = line.color(i)
                switch reading {
                case .flat(let flat):
                    let change = Self.change(pixel, flat)
                    if change >= Tune.flatEdge {
                        (edge, before) = (i, SIMD3<Float>(flat))
                        break search
                    }
                    if change == 1 {
                        // A faint edge softened over this pixel: the next ones sit still, 2 or more away
                        if let next = line.at(i + 1), Self.change(next, flat) >= Tune.flatEdge,
                           line.at(i + 2) == next, line.at(i + 3) == next {
                            (edge, before, softened) = (i + 1, SIMD3<Float>(flat), true)
                            break search
                        }
                        // Otherwise the area isn't flat after all: follow it
                        reading = .trend(level: SIMD3<Float>(pixel), slope: .zero)
                    }
                case .trend(let level, let slope):
                    let predicted = level + slope
                    let miss = SIMD3<Float>(pixel) - predicted
                    if Self.size(miss) > Tune.trendEdge {
                        if Self.size(miss) > Tune.sureEdge || lasts(miss, at: i, trend: predicted + slope, on: line) {
                            (edge, before) = (i, predicted)
                            break search
                        }
                        // One pixel out of line and the next back on it: not an edge. Don't let it bend the trend
                        reading = .trend(level: predicted, slope: slope)
                        i += 1
                        continue search
                    }
                    let steepest = SIMD3<Float>(repeating: Tune.maxSlope)
                    reading = .trend(level: predicted + Tune.levelGain * miss,
                                     slope: (slope + Tune.slopeGain * miss).clamped(lowerBound: -steepest, upperBound: steepest))
                }
                i += 1
            }
            guard edge >= 0, edge <= reach else { return nil }
            if softened == false, rampRunsOn(from: edge, on: line) {
                // Not an edge yet: a ramp getting steeper on its way to one (a tight shadow against
                // its card). Follow it from here.
                let steepest = SIMD3<Float>(repeating: Tune.maxSlope)
                let rise = SIMD3<Float>(line.color(edge) &- line.color(edge - 1))
                reading = .trend(level: SIMD3<Float>(line.color(edge)),
                                 slope: rise.clamped(lowerBound: -steepest, upperBound: steepest))
                step = edge
                continue
            }
            edge = settled(edge, before: before, on: line)

            if skipped == skip {
                return Stop(steps: edge, border: borderWidth(at: edge, before: before, on: line))
            }

            // Skip it: the next area starts where the pixels settle again. Each is compared with
            // the one before it, never with the area left behind, which a new area always differs from.
            skipped += 1
            var start = edge + 1
            var run = 1
            var j = start + 1
            while run < Tune.settleCount {
                guard j <= line.reach else { return nil }
                if Self.change(line.color(j), line.color(j - 1)) <= Tune.settleStep {
                    run += 1
                } else {
                    (start, run) = (j, 1)
                }
                j += 1
            }
            step = start + Tune.settleCount - 1
            guard step <= reach else { return nil }
            reading = self.reading(on: line, at: step, floor: start)
        }
    }

    /// How to read the area around `step`. `floor` is the nearest step behind that still belongs to it.
    private func reading(on line: Line, at step: Int, floor: Int) -> Reading {
        let here = line.color(step)
        let low = max(step - Tune.cleanReach, floor), high = min(step + Tune.cleanReach, line.reach)

        // Flat and clean: no two neighbors, along the scan or across it, are one level apart
        // (that is dither or a gentle ramp), and the scan doesn't start on an even, steep ramp.
        var clean = true
        if low < high {
            for i in (low + 1)...high where Self.change(line.color(i), line.color(i - 1)) == 1 {
                clean = false
                break
            }
        }
        if clean {
            var previous: Color?
            for side in -Tune.cleanReach...Tune.cleanReach {
                let pixel = line.across(step, side)
                if let pixel, let previous, Self.change(pixel, previous) == 1 {
                    clean = false
                    break
                }
                previous = pixel
            }
        }
        if clean, step + 1 <= line.reach, step - 1 >= floor {
            let ahead = line.color(step + 1) &- here, back = here &- line.color(step - 1)
            let climb = Self.change(ahead, .zero)
            if climb > 0, Float(climb) <= Tune.maxSlope, Self.change(ahead, back) <= 1 { clean = false }
        }
        if clean { return .flat(here) }

        // A trend: the line that best fits the smooth run around the start, up to 3 pixels each way
        let jump = Int32(Tune.maxSlope) + 2
        var first = step, last = step
        while last < min(step + 3, line.reach), Self.change(line.color(last + 1), line.color(last)) <= jump { last += 1 }
        while first > max(step - 3, floor), Self.change(line.color(first - 1), line.color(first)) <= jump { first -= 1 }
        guard last - first >= 2 else { return .trend(level: SIMD3<Float>(here), slope: .zero) }
        let count = Float(last - first + 1)
        let middle = Float(first + last) / 2
        var mean = SIMD3<Float>(), lean = SIMD3<Float>(), spread: Float = 0
        for i in first...last { mean += SIMD3<Float>(line.color(i)) }
        mean /= count
        for i in first...last {
            let offset = Float(i) - middle
            lean += offset * (SIMD3<Float>(line.color(i)) - mean)
            spread += offset * offset
        }
        let steepest = SIMD3<Float>(repeating: Tune.maxSlope)
        let slope = (lean / spread).clamped(lowerBound: -steepest, upperBound: steepest)
        return .trend(level: mean + slope * (Float(step) - middle), slope: slope)
    }

    /// Whether a break just over the limit holds for a second pixel: the next one is off the
    /// trend the same way. An edge moves every pixel after it; dither on top of a gradient's own
    /// small steps (CoreGraphics doubles one now and then) moves a single pixel.
    private func lasts(_ miss: SIMD3<Float>, at step: Int, trend next: SIMD3<Float>, on line: Line) -> Bool {
        guard let pixel = line.at(step + 1) else { return true }
        var channel = 0
        for c in 1..<3 where abs(miss[c]) > abs(miss[channel]) { channel = c }
        let nextMiss = Float(pixel[channel]) - next[channel]
        return nextMiss * miss[channel] > 0 && abs(nextMiss) > Tune.lastingMiss
    }

    /// Whether the break at `edge` is a ramp on its way to a bigger one: every pixel after it keeps
    /// moving the same way, up to a change at least twice as large within `rampReach` pixels.
    /// A soft shadow steepens toward the object that casts it, so the trend breaks a pixel or
    /// two early; the edge is the object. An edge with a flat area after it never qualifies.
    private func rampRunsOn(from edge: Int, on line: Line) -> Bool {
        let first = line.color(edge) &- line.color(edge - 1)
        var channel = 0
        for c in 1..<3 where abs(first[c]) > abs(first[channel]) { channel = c }
        let direction: Int32 = first[channel] > 0 ? 1 : -1
        let larger = max(2 * abs(first[channel]), Int32(Tune.antialiasContrast))
        var previous = line.color(edge)
        var j = edge + 1
        while j <= min(edge + Tune.rampReach, line.reach) {
            let pixel = line.color(j)
            if Self.change(pixel, previous) >= larger { return true }
            if (pixel[channel] - previous[channel]) * direction < 1 { return false }
            previous = pixel
            j += 1
        }
        return false
    }

    /// An anti-aliased edge has one pixel in between its two sides. It belongs to the side it is
    /// closer to, so both sides agree on where the edge is: a pill is as wide from inside as the
    /// gap beside it is short. Returns the first pixel that belongs to the far side.
    private func settled(_ edge: Int, before: SIMD3<Float>, on line: Line) -> Int {
        guard let next = line.at(edge + 1) else { return edge }
        let pixel = SIMD3<Float>(line.color(edge)), far = SIMD3<Float>(next)
        let toPixel = pixel - before, toFar = far - before, onward = far - pixel
        var channel = 0
        for c in 1..<3 where abs(toFar[c]) > abs(toFar[channel]) { channel = c }
        // In between: on the way to the far side, short of it
        guard abs(toFar[channel]) >= Tune.antialiasContrast, toPixel[channel] * toFar[channel] > 0,
              abs(toPixel[channel]) < abs(toFar[channel]) else { return edge }
        // ...on every channel. A pixel that turns back on one is a line of its own (a hairline border)
        for c in 0..<3 where abs(toPixel[c]) >= 2 && abs(onward[c]) >= 2 && toPixel[c] * onward[c] < 0 { return edge }
        return abs(toPixel[channel]) * 2 < abs(toFar[channel]) ? edge + 1 : edge
    }

    /// The width in pixels of a 1px border that starts at `edge`, 0 if what starts there isn't one:
    /// a line of one color no wider than a point, with a real edge on its far side.
    private func borderWidth(at edge: Int, before: SIMD3<Float>, on line: Line) -> Int {
        let widest = max(Int(scale.rounded()), 1)
        guard let first = line.at(edge) else { return 0 }
        var width = 1
        var last = first
        while let next = line.at(edge + width), Self.change(next, first) <= Tune.borderSame {
            width += 1
            last = next
            if width > widest { return 0 }      // wider than a point: an area, not a 1px border
        }
        guard let far = line.at(edge + width),
              Self.change(far, first) >= Tune.borderEdge, Self.change(far, last) >= Tune.borderEdge else { return 0 }
        // The far side settles. A tight shadow's first pixel also stands apart from the next,
        // but the shadow goes on fading
        if let onward = line.at(edge + width + 1), Self.change(onward, far) * 2 >= Self.change(far, last) { return 0 }
        if width == 1 {
            // One pixel between two colors is anti-aliasing unless it turns back on some channel
            let into = SIMD3<Float>(first) - before, out = SIMD3<Float>(far &- first)
            var turnsBack = false
            for c in 0..<3 where abs(into[c]) >= 2 && abs(out[c]) >= 2 && into[c] * out[c] < 0 { turnsBack = true }
            if !turnsBack { return 0 }
        }
        return width
    }

    // MARK: - Hover: four directions from the cursor

    /// The stops around a point, before deciding whether their borders count.
    package struct Scan {
        package let cursor: CGPoint
        package let left: Stop?, right: Stop?, top: Stop?, bottom: Stop?
        fileprivate let pixel: (x: Int, y: Int)
        fileprivate let frame: CGRect
        fileprivate let scale: CGFloat

        /// The edge on one side, with its 1px border counted or not.
        package func edge(_ direction: EdgeDetector.Direction, countingBorder: Bool) -> EdgeHit? {
            let stop: Stop?
            switch direction {
            case .left: stop = left
            case .right: stop = right
            case .top: stop = top
            case .bottom: stop = bottom
            }
            guard let stop else { return nil }
            let counted = countingBorder && stop.border > 0
            let steps = stop.steps + (counted ? stop.border : 0)
            // Left and up, the edge is the near side of the pixel before the first one past it
            let towardOrigin = direction == .left || direction == .top
            let distance = CGFloat(towardOrigin ? steps - 1 : steps) / scale
            let position: CGFloat
            switch direction {
            case .left: position = frame.minX + CGFloat(pixel.x - steps + 1) / scale
            case .right: position = frame.minX + CGFloat(pixel.x + steps) / scale
            case .top: position = frame.minY + CGFloat(pixel.y - steps + 1) / scale
            case .bottom: position = frame.minY + CGFloat(pixel.y + steps) / scale
            }
            return EdgeHit(distance: distance, screenPosition: position, borderAbsorbed: counted)
        }

        package func edges(countingBorders: Bool) -> DirectionalEdges {
            DirectionalEdges(cursorPosition: cursor,
                             left: edge(.left, countingBorder: countingBorders),
                             right: edge(.right, countingBorder: countingBorders),
                             top: edge(.top, countingBorder: countingBorders),
                             bottom: edge(.bottom, countingBorder: countingBorders))
        }
    }

    /// Scan from a screen point (CG coords) in the four directions, skipping `skip…` nearer edges.
    package func scan(from point: CGPoint, skipLeft: Int = 0, skipRight: Int = 0,
                      skipTop: Int = 0, skipBottom: Int = 0) -> Scan {
        let px = min(max(Int((point.x - screenFrame.origin.x) * scale), 0), width - 1)
        let py = min(max(Int((point.y - screenFrame.origin.y) * scale), 0), height - 1)
        return Scan(cursor: point,
                    left: walk(x: px, y: py, dx: -1, dy: 0, skip: skipLeft),
                    right: walk(x: px, y: py, dx: 1, dy: 0, skip: skipRight),
                    top: walk(x: px, y: py, dx: 0, dy: -1, skip: skipTop),
                    bottom: walk(x: px, y: py, dx: 0, dy: 1, skip: skipBottom),
                    pixel: (px, py), frame: screenFrame, scale: scale)
    }

    // MARK: - Snap: inward from a dragged rectangle

    /// Scan inward from each side of a rectangle to the object inside it.
    /// `rect` is in CG screen coords. Returns the snapped rect, or nil unless edges are found on all 4 sides.
    ///
    /// The same scan as hovering, so it passes through a shadow around the object and stops at the
    /// object. `borders` decides whether the object's own 1px border is part of it, as it does for
    /// a hover inside: a drag around a box then reads what hovering in it reads.
    package func snap(_ rect: CGRect, borders: CorrectionMode, samplesPerSide: Int = 7) -> CGRect? {
        let s = scale
        let sf = screenFrame

        let pLeft = min(max(Int((rect.minX - sf.origin.x) * s), 0), width - 1)
        let pRight = min(max(Int((rect.maxX - sf.origin.x) * s), 0), width - 1)
        let pTop = min(max(Int((rect.minY - sf.origin.y) * s), 0), height - 1)
        let pBottom = min(max(Int((rect.maxY - sf.origin.y) * s), 0), height - 1)
        guard pLeft < pRight, pTop < pBottom else { return nil }

        let sampleYs = evenlySpaced(from: pTop, to: pBottom, count: samplesPerSide)
        let sampleXs = evenlySpaced(from: pLeft, to: pRight, count: samplesPerSide)

        // Each side: the outermost edge its samples reach (the bounding box, so a curved object is
        // caught by the sample nearest its middle) and the border found there. Positions are pixel
        // boundaries: the object's first pixel on the near sides, one past its last on the far sides.
        func side(_ stops: [Stop?], from start: Int, toward direction: Int) -> (outer: Int, inner: Int)? {
            let found = stops.compactMap { $0 }
            guard found.count >= 2, let nearest = found.map(\.steps).min() else { return nil }
            let border = found.filter { $0.steps == nearest }.map(\.border).max() ?? 0
            let outer = direction > 0 ? start + nearest : start - nearest + 1
            return (outer, outer + direction * border)
        }
        let across = pRight - pLeft, down = pBottom - pTop
        guard let left = side(sampleYs.map { walk(x: pLeft, y: $0, dx: 1, dy: 0, limit: across) }, from: pLeft, toward: 1),
              let right = side(sampleYs.map { walk(x: pRight, y: $0, dx: -1, dy: 0, limit: across) }, from: pRight, toward: -1),
              let top = side(sampleXs.map { walk(x: $0, y: pTop, dx: 0, dy: 1, limit: down) }, from: pTop, toward: 1),
              let bottom = side(sampleXs.map { walk(x: $0, y: pBottom, dx: 0, dy: -1, limit: down) }, from: pBottom, toward: -1)
        else { return nil }

        let (x0, x1) = Self.span(left, right, borders: borders, scale: s)
        let (y0, y1) = Self.span(top, bottom, borders: borders, scale: s)
        guard x0 < x1, y0 < y1 else { return nil }
        return CGRect(x: sf.origin.x + CGFloat(x0) / s, y: sf.origin.y + CGFloat(y0) / s,
                      width: CGFloat(x1 - x0) / s, height: CGFloat(y1 - y0) / s)
    }

    /// One axis of a snap: both ends with their borders (Always), without (Never), or, under
    /// Smart, the first mix whose size lands on the 4pt grid, counting borders where it can.
    private static func span(_ near: (outer: Int, inner: Int), _ far: (outer: Int, inner: Int),
                             borders: CorrectionMode, scale: CGFloat) -> (Int, Int) {
        switch borders {
        case .include: return (near.outer, far.outer)
        case .none: return (near.inner, far.inner)
        case .smart:
            let options = [(near.outer, far.outer), (near.outer, far.inner), (near.inner, far.outer), (near.inner, far.inner)]
            let sizes = options.map { Int(CGFloat($0.1 - $0.0) / scale) }
            if sizes[0] == sizes[3] { return options[0] }
            return options[sizes.firstIndex { $0 % 4 == 0 } ?? 0]
        }
    }

    private func evenlySpaced(from start: Int, to end: Int, count: Int) -> [Int] {
        guard count > 1 else { return [(start + end) / 2] }
        // Inset slightly from the corners to avoid sampling along the boundary itself
        let inset = max(1, (end - start) / (count * 2))
        let inStart = start + inset
        let inEnd = end - inset
        guard inStart < inEnd else { return [(start + end) / 2] }

        let step = CGFloat(inEnd - inStart) / CGFloat(count - 1)
        return (0..<count).map { i in
            inStart + Int(round(CGFloat(i) * step))
        }
    }
}
