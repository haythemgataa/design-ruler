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
    private let blueFirst: Bool              // the three bytes are blue, green, red (red, green, blue otherwise)
    private let colorSpace: CGColorSpace     // the capture's own, for showing one of its colors again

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
        /// A line of exactly one color (its pixels a level apart at most) stands out at `borderFaint`.
        static let borderSame: Int32 = 2
        static let borderEdge: Int32 = 4
        static let borderFaint: Int32 = 3
        /// Points along a box's side to follow a line of one color, looking for what proves it a border.
        static let followReach = 256
        /// An in-between pixel is only weighed as anti-aliasing where the two sides are this far apart.
        static let antialiasContrast: Float = 8
        /// How far past a break to look for the larger one a ramp is heading for.
        static let rampReach = 8
        /// Pixels after a break that stay within `borderSame` of it are a line, not a ramp, if the
        /// break was more than this many times what they moved.
        static let lineBreak: Int32 = 4
        /// Points around a found text box that belong to it: its anti-aliasing, a box drawn tight.
        static let textMargin: CGFloat = 1.5
        /// Text sits on one color if the pixels around it are all within this of each other.
        static let textGround: Int32 = 3
    }

    // MARK: - Taking in a capture

    /// Takes the capture's bytes as they are. Converting to sRGB (as drawing into a device RGB
    /// context does) widens the ±1 dither of a wide-gamut display to 4 levels for a saturated
    /// blue and 7 for a green, and costs about 20ms a screen at launch.
    package convenience init?(capture image: CGImage, screenFrame: CGRect) {
        guard image.width > 0, image.height > 0, screenFrame.width > 0 else { return nil }
        if image.bitsPerComponent == 8, image.bitsPerPixel == 32,
           !image.bitmapInfo.contains(.floatComponents), image.decode == nil,
           let offset = Self.colorOffset(of: image), let own = image.colorSpace, let data = image.dataProvider?.data,
           CFDataGetLength(data) >= image.bytesPerRow * (image.height - 1) + image.width * 4 {
            self.init(data: data, width: image.width, height: image.height, bytesPerRow: image.bytesPerRow,
                      colorOffset: offset, blueFirst: image.byteOrderInfo == .order32Little, colorSpace: own, screenFrame: screenFrame)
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
        self.init(width: image.width, height: image.height, pixels: pixels, colorSpace: space, screenFrame: screenFrame)
    }

    /// RGBA pixels, 4 bytes each, rows packed. sRGB unless `colorSpace` says otherwise.
    package convenience init(width: Int, height: Int, pixels: [UInt8], colorSpace: CGColorSpace? = nil, screenFrame: CGRect) {
        precondition(pixels.count >= width * height * 4)
        self.init(data: Data(pixels) as CFData, width: width, height: height, bytesPerRow: width * 4,
                  colorOffset: 0, blueFirst: false, colorSpace: colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, screenFrame: screenFrame)
    }

    private init(data: CFData, width: Int, height: Int, bytesPerRow: Int, colorOffset: Int, blueFirst: Bool,
                 colorSpace: CGColorSpace, screenFrame: CGRect) {
        self.data = data
        self.base = CFDataGetBytePtr(data)
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.colorOffset = colorOffset
        self.blueFirst = blueFirst
        self.colorSpace = colorSpace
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

        /// The parallel line `side` pixels across, nil off the capture. Its steps line up with this one's.
        func beside(_ side: Int) -> Line? {
            let bx = x + abs(dy) * side, by = y + abs(dx) * side
            return bx >= 0 && bx < map.width && by >= 0 && by < map.height ? Line(map, x: bx, y: by, dx: dx, dy: dy) : nil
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
        /// Which side of it the border wraps around: `.near` is the box the scan came from.
        package var wraps: Side = .neither
    }

    /// What a 1px border belongs to, from where a scan reached it.
    package enum Side: Equatable {
        /// It turns back around where the scan came from: the border of the box being measured.
        case near
        /// It turns away, around what lies past it: a neighbor's border.
        case far
        /// It turns neither way, or both: a divider, a grid line, or a line whose ends can't be seen.
        case neither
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
    ///
    /// `passingText`: text (`setText`) isn't an edge. The scan carries on from its far side, and a
    /// scan that starts on text leaves it first. Otherwise text stops the scan like anything else,
    /// and is skipped a block at a time.
    private func walk(x: Int, y: Int, dx: Int, dy: Int, skip: Int = 0, limit: Int = .max, passingText: Bool = false) -> Stop? {
        let line = Line(self, x: x, y: y, dx: dx, dy: dy)
        let reach = min(line.reach, limit)
        let hasText = !textMask.isEmpty
        var step = 0
        var areaStart = 0       // where the area being scanned begins: the start, or past the last skipped edge or text
        var skipped = 0
        var reading: Reading
        if hasText, passingText, isText(line, 0) {
            // The cursor is on text: measure what the text sits in
            step = textEnd(from: 0, on: line)
            guard step <= reach else { return nil }
            areaStart = step
            reading = self.reading(on: line, at: step, floor: step)
        } else {
            reading = self.reading(on: line, at: 0, floor: -line.behind)
        }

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
            if hasText, passingText, isText(line, edge) {
                // Text, not an edge: on from its far side, where the color it sits on shows again
                step = textEnd(from: edge, on: line)
                guard step <= reach else { return nil }
                areaStart = step
                reading = self.reading(on: line, at: step, floor: step)
                continue
            }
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
            if softened == false, let start = borderReached(at: edge, floor: areaStart, limit: reach, on: line) {
                // The scan came up to a bordered object through its shadow, and broke beside the
                // border, not on it. The edge is where the border begins.
                (edge, before) = (start, SIMD3<Float>(line.color(start - 1)))
            } else {
                edge = settled(edge, before: before, on: line)
            }

            if skipped == skip {
                return Stop(steps: edge, border: borderWidth(at: edge, before: before, on: line))
            }

            skipped += 1
            if hasText, isText(line, edge) {
                // Text that counts is skipped a block at a time, not a letter at a time
                step = textEnd(from: edge, on: line)
                guard step <= reach else { return nil }
                areaStart = step
                reading = self.reading(on: line, at: step, floor: step)
                continue
            }
            // Skip it: the next area starts where the pixels settle again. Each is compared with
            // the one before it, never with the area left behind, which a new area always differs from.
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
            areaStart = start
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
    ///
    /// Nor does a line of one color on the way to more of the same: a 1px border whose color lies
    /// between the colors on its two sides. The capture's dither, or a rounded corner's
    /// anti-aliasing, puts its second pixel a level or two further the same way now and then,
    /// with the far side as the larger change. Such pixels stay within a line's spread of the
    /// break, which was several times what they moved, and the color then goes on the same way.
    /// Where it turns back (a card is lighter than its shadow) the ramp does run on: beside a
    /// rounded corner, anti-aliasing holds a shadow's last pixel back in just that way.
    private func rampRunsOn(from edge: Int, on line: Line) -> Bool {
        let broke = line.color(edge)
        let first = broke &- line.color(edge - 1)
        var channel = 0
        for c in 1..<3 where abs(first[c]) > abs(first[channel]) { channel = c }
        let direction: Int32 = first[channel] > 0 ? 1 : -1
        let larger = max(2 * abs(first[channel]), Int32(Tune.antialiasContrast))
        var previous = broke
        var j = edge + 1
        while j <= min(edge + Tune.rampReach, line.reach) {
            let pixel = line.color(j)
            if Self.change(pixel, previous) >= larger {
                let moved = (previous[channel] - broke[channel]) * direction
                let isLine = j > edge + 1 && Self.change(previous, broke) <= Tune.borderSame
                    && abs(first[channel]) > Tune.lineBreak * moved
                    && (pixel[channel] - previous[channel]) * direction > 0
                return !isLine
            }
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
        let here = borderLine(at: edge, before: before, on: line)
        guard here.width > 0 else { return 0 }
        if proven(here, at: edge, before: before, on: line) { return here.width }
        // A line of one color, with nothing behind it here to tell it from a shadow: the shadow
        // starts at about its color. Follow it along the side of its box to where the shadow is
        // lighter or darker (it is uneven near the corners) and gives the line away.
        let reach = Tune.followReach * max(Int(scale.rounded()), 1)
        for direction in [-1, 1] {
            for side in 1...reach {
                guard let beside = line.beside(direction * side), sameLine(beside, as: line, from: edge, width: here.width) else { break }
                // Where something touches the line (a divider inside the card), it goes on behind it
                guard sameColor(beside, as: line, at: edge - 1) else { continue }
                let there = borderLine(at: edge, before: before, on: beside)
                if there.width == here.width, proven(there, at: edge, before: before, on: beside) { return here.width }
            }
        }
        return 0
    }

    /// What shows a line to be one of its own, and not the first pixels of what fades behind it.
    private enum Proof {
        /// The color behind it settles, or turns back on a channel: no shadow does that.
        case shape
        /// It is exactly one color for a point, and what follows starts at its steepest.
        case exactColor
    }

    /// Whether what `borderLine` found at `edge` holds. A proof by exact color can be faked on one
    /// row of pixels by the capture's dither, so the rows on both sides have to show it too.
    private func proven(_ found: (width: Int, proof: Proof?), at edge: Int, before: SIMD3<Float>, on line: Line) -> Bool {
        guard let proof = found.proof else { return false }
        if proof == .shape { return true }
        for side in [-1, 1] {
            guard let beside = line.beside(side) else { continue }
            let there = borderLine(at: edge, before: before, on: beside)
            if there.width != found.width || there.proof == nil { return false }
        }
        return true
    }

    /// Whether `other`, a parallel line, crosses the same line: the same `width` pixels from `start`.
    private func sameLine(_ other: Line, as line: Line, from start: Int, width: Int) -> Bool {
        for step in start..<(start + width) {
            guard let theirs = other.at(step), let ours = line.at(step), Self.change(theirs, ours) <= 1 else { return false }
        }
        return true
    }

    /// Whether `other` has about the color `line` has at `step`: beside a border, the same box.
    private func sameColor(_ other: Line, as line: Line, at step: Int) -> Bool {
        guard let theirs = other.at(step), let ours = line.at(step) else { return true }
        return Self.change(theirs, ours) <= Tune.borderSame
    }

    /// The line that starts at `edge`: its width in pixels (0 if nothing there is as thin as a
    /// border) and what proves it a border. No proof with a width: a line of exactly one color
    /// that could as well be where a shadow starts.
    private func borderLine(at edge: Int, before: SIMD3<Float>, on line: Line) -> (width: Int, proof: Proof?) {
        let widest = max(Int(scale.rounded()), 1)
        let none: (width: Int, proof: Proof?) = (0, nil)
        guard let first = line.at(edge) else { return none }

        // Exactly one color (a level apart at most) for up to a point: such a line takes less to
        // stand out, and can be followed along its box when nothing here proves it
        var exact = 1
        while exact <= widest, let next = line.at(edge + exact), Self.change(next, first) <= 1 { exact += 1 }
        if exact > widest {
            // More than a point of it: an area. Unless the pixel after its first point is another
            // color, however slightly: a line a shadow starts from at about its own color
            return widest > 1 && line.color(edge + widest) != first ? (widest, nil) : none
        }
        if exact > 1 {
            guard let far = line.at(edge + exact) else { return none }
            let last = line.color(edge + exact - 1), onward = line.at(edge + exact + 1)
            let jump = min(Self.change(far, first), Self.change(far, last))
            if jump >= Tune.borderFaint, let proof = Self.standsApart(last, from: far, then: onward, oneColor: true) {
                return (exact, jump >= Tune.borderEdge ? proof : .exactColor)
            }
            if let onward, Self.turnsBack(last, far, onward) { return (exact, .exactColor) }
            return (exact, nil)
        }

        // Any other line: its pixels within `borderSame`, a clear change behind it
        var width = 1
        var last = first
        while let next = line.at(edge + width), Self.change(next, first) <= Tune.borderSame {
            width += 1
            last = next
            if width > widest { return none }      // wider than a point: an area, not a 1px border
        }
        guard let far = line.at(edge + width),
              Self.change(far, first) >= Tune.borderEdge, Self.change(far, last) >= Tune.borderEdge,
              let proof = Self.standsApart(last, from: far, then: line.at(edge + width + 1), oneColor: false) else { return none }
        if width == 1 {
            // One pixel between two colors is anti-aliasing unless it turns back on some channel
            let into = SIMD3<Float>(first) - before, out = SIMD3<Float>(far &- first)
            var turnsBack = false
            for c in 0..<3 where abs(into[c]) >= 2 && abs(out[c]) >= 2 && into[c] * out[c] < 0 { turnsBack = true }
            if !turnsBack { return none }
        }
        return (width, proof)
    }

    /// Whether a line is one of its own, or just the first pixels of what fades behind it.
    /// `line` is its pixel next to `far`, the first pixel behind it; `onward` comes after `far`.
    ///
    /// Behind a border the color usually settles. Under a card's shadow it goes on changing, as it
    /// does where a shadow alone leaves a card. But a shadow leaves smoothly: it gets steeper little
    /// by little, and none of its channels turns back. So a line is a border if a channel turns
    /// back behind it, or if it is exactly one color for a point and what follows starts at its steepest.
    private static func standsApart(_ line: Color, from far: Color, then onward: Color?, oneColor: Bool) -> Proof? {
        guard let onward else { return .shape }
        let jump = change(far, line), next = change(onward, far)
        if next * 2 < jump || turnsBack(line, far, onward) { return .shape }      // it settles, or turns back
        return oneColor && next <= jump ? .exactColor : nil
    }

    /// Whether some channel goes one way from `a` to `b` and the other from `b` to `c`, by 2 levels or more each.
    private static func turnsBack(_ a: Color, _ b: Color, _ c: Color) -> Bool {
        for channel in 0..<3 {
            let into = b[channel] - a[channel], out = c[channel] - b[channel]
            if abs(into) >= 2, abs(out) >= 2, (into > 0) != (out > 0) { return true }
        }
        return false
    }

    /// The width of a 1px border that ends right before `object`, the first pixel of what it
    /// surrounds, seen from outside: pixels of exactly one color, a point wide, that stand apart
    /// from what the scan came through (see `standsApart`). 0 if there is none.
    private func borderBehind(_ object: Int, floor: Int, on line: Line) -> Int {
        let widest = max(Int(scale.rounded()), 1)
        guard widest > 1, object - 2 > floor, let inside = line.at(object) else { return 0 }
        let last = line.color(object - 1)       // the border's pixel next to the object
        var width = 1
        while object - 1 - width > floor, Self.change(line.color(object - 1 - width), last) <= 1 {
            width += 1
            if width > widest { return 0 }
        }
        guard width > 1, object - 1 - width >= floor else { return 0 }
        let first = line.color(object - width), far = line.color(object - 1 - width)
        guard Self.change(inside, first) >= Tune.borderEdge, Self.change(inside, last) >= Tune.borderEdge else { return 0 }
        let onward = object - 2 - width >= floor ? line.color(object - 2 - width) : nil
        if min(Self.change(far, first), Self.change(far, last)) >= Tune.borderFaint {
            return Self.standsApart(first, from: far, then: onward, oneColor: true) != nil ? width : 0
        }
        if let onward, Self.turnsBack(first, far, onward) { return width }
        return 0
    }

    /// `borderBehind` where it holds: on this row and the ones beside it (a dithered gradient can
    /// end in two pixels that look like a line on one row), or failing that further along the
    /// line, as `borderWidth` follows it.
    private func provenBorderBehind(_ object: Int, floor: Int, on line: Line) -> Int {
        func holds(_ width: Int, on line: Line) -> Bool {
            for side in [-1, 1] {
                guard let beside = line.beside(side) else { continue }
                if borderBehind(object, floor: floor, on: beside) != width { return false }
            }
            return true
        }
        let width = borderBehind(object, floor: floor, on: line)
        if width > 0 { return holds(width, on: line) ? width : 0 }

        // A point of one color before the object, and another color before that, however slightly
        let widest = max(Int(scale.rounded()), 1)
        guard widest > 1, object - widest - 1 >= floor, let inside = line.at(object) else { return 0 }
        let last = line.color(object - 1)
        for back in 2...widest where Self.change(line.color(object - back), last) > 1 { return 0 }
        guard Self.change(inside, last) >= Tune.borderEdge, line.color(object - widest - 1) != line.color(object - widest) else { return 0 }
        let reach = Tune.followReach * widest
        for direction in [-1, 1] {
            for side in 1...reach {
                guard let beside = line.beside(direction * side), sameLine(beside, as: line, from: object - widest, width: widest) else { break }
                guard sameColor(beside, as: line, at: object) else { continue }
                if borderBehind(object, floor: floor, on: beside) == widest, holds(widest, on: beside) { return widest }
            }
        }
        return 0
    }

    /// Where the 1px border the scan has come up to begins, when the break at `edge` isn't on it.
    /// A shadow under a border steepens toward it, so the trend breaks a pixel or two early, or it
    /// runs over the border and breaks at the object. Nil when there is no such border, or the
    /// break is already where it begins.
    private func borderReached(at edge: Int, floor: Int, limit: Int, on line: Line) -> Int? {
        let widest = max(Int(scale.rounded()), 1)
        guard widest > 1, edge - 1 >= floor else { return nil }
        // How far the ramp that broke here runs on: every pixel keeps moving the same way
        let first = line.color(edge) &- line.color(edge - 1)
        var channel = 0
        for c in 1..<3 where abs(first[c]) > abs(first[channel]) { channel = c }
        let direction: Int32 = first[channel] > 0 ? 1 : -1
        var rampEnd = edge
        while rampEnd < min(edge + Tune.rampReach, limit),
              (line.color(rampEnd + 1)[channel] - line.color(rampEnd)[channel]) * direction >= 1 { rampEnd += 1 }

        var object = edge
        while object <= min(rampEnd + 1 + widest, line.reach) {
            let width = provenBorderBehind(object, floor: floor, on: line)
            let start = object - width
            // Behind the break or under it: the scan ran over the border. Ahead: only at the ramp's end
            if width > 0, start <= rampEnd + 1, start <= limit {
                return start == edge ? nil : start
            }
            object += 1
        }
        return nil
    }

    // MARK: - Text

    /// A piece of the capture where there is text that lines pass through.
    package struct TextArea: Hashable {
        /// In the capture's pixels, top-left origin: a found box and the margin around it, or
        /// what another area left of them. No two overlap.
        package let x: Int, y: Int, width: Int, height: Int
        /// The one color the text sits on: red, green, blue as the capture holds them.
        package let ground: SIMD3<UInt8>

        package var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
        /// Where it is, whatever color it has: what tells one area from another.
        package var place: SIMD4<Int32> { SIMD4(Int32(x), Int32(y), Int32(width), Int32(height)) }
    }

    /// The text lines pass through: what `setText` kept of the boxes it was given.
    package private(set) var textAreas: [TextArea] = []
    /// One bit per pixel, set inside `textAreas`, in rows of `maskStride` words. Empty without text.
    private var textMask: [UInt64] = []
    private var maskStride = 0

    /// Whole pixels, both ends included.
    private struct PixelRect {
        var x0: Int, y0: Int, x1: Int, y1: Int

        /// `box` grown by `margin`, as far as it lies on a capture `width` by `height`. Nil for a
        /// box that isn't on the capture, or that leaves nothing of it uncovered to compare with.
        init?(_ box: CGRect, margin: Int, width: Int, height: Int) {
            guard box.minX.isFinite, box.minY.isFinite, box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0,
                  box.maxX > 0, box.maxY > 0, box.minX < CGFloat(width), box.minY < CGFloat(height) else { return nil }
            func pixel(_ v: CGFloat, upTo limit: Int) -> Int { Int(min(max(v, -1), CGFloat(limit) + 1)) }
            x0 = max(pixel(box.minX.rounded(.down), upTo: width) - margin, 0)
            y0 = max(pixel(box.minY.rounded(.down), upTo: height) - margin, 0)
            x1 = min(pixel(box.maxX.rounded(.up), upTo: width) - 1 + margin, width - 1)
            y1 = min(pixel(box.maxY.rounded(.up), upTo: height) - 1 + margin, height - 1)
            guard x0 <= x1, y0 <= y1, x0 > 0 || y0 > 0 || x1 < width - 1 || y1 < height - 1 else { return nil }
        }

        private init(x0: Int, y0: Int, x1: Int, y1: Int) {
            (self.x0, self.y0, self.x1, self.y1) = (x0, y0, x1, y1)
        }

        func touches(_ other: PixelRect) -> Bool {
            x0 <= other.x1 && other.x0 <= x1 && y0 <= other.y1 && other.y0 <= y1
        }

        /// What is left of this once `cut` is taken out: up to four pieces.
        func without(_ cut: PixelRect) -> [PixelRect] {
            guard touches(cut) else { return [self] }
            var pieces: [PixelRect] = []
            if cut.y0 > y0 { pieces.append(PixelRect(x0: x0, y0: y0, x1: x1, y1: cut.y0 - 1)) }
            if cut.y1 < y1 { pieces.append(PixelRect(x0: x0, y0: cut.y1 + 1, x1: x1, y1: y1)) }
            let top = max(y0, cut.y0), bottom = min(y1, cut.y1)
            if cut.x0 > x0 { pieces.append(PixelRect(x0: x0, y0: top, x1: cut.x0 - 1, y1: bottom)) }
            if cut.x1 < x1 { pieces.append(PixelRect(x0: cut.x1 + 1, y0: top, x1: x1, y1: bottom)) }
            return pieces
        }
    }

    /// Take the text a finder found: `boxes` in the capture's pixels, top-left origin. Pass all
    /// of it each time, as more is found.
    ///
    /// Lines only pass through text that sits on one color: the pixels just around its box, where
    /// no other such text lies, have to be within `textGround` of each other. Text on a gradient
    /// or a photo, or with an edge running through it, stays in the way. So on the far side of
    /// any text a line passes it is back in the area it left, and the text has one color to fade into.
    package func setText(_ boxes: [CGRect]) {
        let margin = Int((Tune.textMargin * scale).rounded(.up))
        var rects = boxes.compactMap { PixelRect($0, margin: margin, width: width, height: height) }
        var grounds: [Ground] = []
        var mask: [UInt64] = []
        let stride = (width + 63) / 64

        // A box's neighbors only stand in for its surroundings if they are kept themselves, so
        // drop what fails and look again, until nothing does. What isn't on one color goes first.
        // A box with other boxes all around it can't be told yet: it goes once those have held
        // (it lies inside them, so nothing is lost), not while they may still go themselves.
        while true {
            mask = [UInt64](repeating: 0, count: stride * height)
            for rect in rects { Self.fill(rect, in: &mask, stride: stride) }
            grounds = rects.map { ground(around: $0, mask: mask, stride: stride) }
            let failing: Ground = grounds.contains(.mixed) ? .mixed : .hidden
            let kept = zip(rects, grounds).filter { $0.1 != failing }.map(\.0)
            if kept.count == rects.count { break }
            rects = kept
        }

        // Boxes overlap (a line found twice where two tiles meet): each area is what the ones
        // before it left of its box
        var areas: [TextArea] = []
        for (index, rect) in rects.enumerated() {
            var pieces = [rect]
            for earlier in rects[..<index] where rect.touches(earlier) {
                pieces = pieces.flatMap { $0.without(earlier) }
            }
            guard case .one(let ground) = grounds[index] else { continue }
            areas += pieces.map {
                TextArea(x: $0.x0, y: $0.y0, width: $0.x1 - $0.x0 + 1, height: $0.y1 - $0.y0 + 1, ground: ground)
            }
        }
        textAreas = areas
        textMask = rects.isEmpty ? [] : mask
        maskStride = stride
    }

    /// An area's ground as a color in the capture's own color space, so it shows as the pixels
    /// around the text do.
    package func color(of area: TextArea, alpha: CGFloat = 1) -> CGColor {
        let c = area.ground
        return CGColor(colorSpace: colorSpace, components: [CGFloat(c.x) / 255, CGFloat(c.y) / 255, CGFloat(c.z) / 255, alpha])
            ?? CGColor(srgbRed: CGFloat(c.x) / 255, green: CGFloat(c.y) / 255, blue: CGFloat(c.z) / 255, alpha: alpha)
    }

    private static func fill(_ rect: PixelRect, in mask: inout [UInt64], stride: Int) {
        for y in rect.y0...rect.y1 {
            var x = rect.x0
            while x <= rect.x1 {
                let word = x >> 6
                let last = min(rect.x1 - (word << 6), 63)
                let upToLast = last == 63 ? ~UInt64(0) : (UInt64(1) << UInt64(last + 1)) - 1
                mask[y * stride + word] |= upToLast & ~((UInt64(1) << UInt64(x & 63)) - 1)
                x = (word + 1) << 6
            }
        }
    }

    /// What a box of text sits on.
    private enum Ground: Equatable {
        /// One color: red, green, blue.
        case one(SIMD3<UInt8>)
        /// More than one: a gradient, a photo, an edge.
        case mixed
        /// Can't be seen: other text lies all around the box.
        case hidden
    }

    /// What is around `rect`: the pixels just outside it that `mask` leaves free. One color (their
    /// mean) if they are within `textGround` of each other.
    private func ground(around rect: PixelRect, mask: [UInt64], stride: Int) -> Ground {
        var low = Color(repeating: 255), high = Color.zero, sum = Color.zero
        var count: Int32 = 0
        func take(_ x: Int, _ y: Int) {
            guard x >= 0, x < width, y >= 0, y < height,
                  (mask[y * stride + (x >> 6)] >> UInt64(x & 63)) & 1 == 0 else { return }
            let pixel = color(x, y)
            low = pointwiseMin(low, pixel)
            high = pointwiseMax(high, pixel)
            sum &+= pixel
            count += 1
        }
        for x in (rect.x0 - 1)...(rect.x1 + 1) {
            take(x, rect.y0 - 1)
            take(x, rect.y1 + 1)
        }
        for y in rect.y0...rect.y1 {
            take(rect.x0 - 1, y)
            take(rect.x1 + 1, y)
        }
        guard count > 0 else { return .hidden }
        guard (high &- low).max() <= Tune.textGround else { return .mixed }
        let mean = (sum &+ Color(repeating: count / 2)) / Color(repeating: count)
        let bytes = SIMD3<UInt8>(truncatingIfNeeded: mean)
        return .one(blueFirst ? SIMD3(bytes.z, bytes.y, bytes.x) : bytes)
    }

    @inline(__always) private func isText(_ line: Line, _ step: Int) -> Bool {
        let x = line.x + line.dx * step, y = line.y + line.dy * step
        return (textMask[y * maskStride + (x >> 6)] >> UInt64(x & 63)) & 1 == 1
    }

    /// The first step from `step` on that isn't on text: `line.reach + 1` if text runs to the capture's end.
    private func textEnd(from step: Int, on line: Line) -> Int {
        var end = step
        while end <= line.reach, isText(line, end) { end += 1 }
        return end
    }

    // MARK: - Hover: four directions from the cursor

    /// The stops around a point, before deciding whether their borders count.
    package struct Scan {
        package let cursor: CGPoint
        package let left: Stop?, right: Stop?, top: Stop?, bottom: Stop?
        fileprivate let pixel: (x: Int, y: Int)
        fileprivate let frame: CGRect
        fileprivate let scale: CGFloat

        /// The top-left corner of the cursor's pixel: where every distance is measured from.
        package var origin: CGPoint {
            CGPoint(x: frame.minX + CGFloat(pixel.x) / scale, y: frame.minY + CGFloat(pixel.y) / scale)
        }

        /// The edge on one side, with its 1px border counted or not.
        private func edge(_ direction: EdgeDetector.Direction, countingBorder: Bool) -> EdgeHit? {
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
            return EdgeHit(distance: CGFloat(towardOrigin ? steps - 1 : steps) / scale, borderAbsorbed: counted)
        }

        /// The edges around the cursor. `countingOwnBorders`: a 1px border counts where it is the
        /// measured box's own (`Stop.wraps`, which the scan has to have found). Never a neighbor's,
        /// never a divider.
        package func edges(countingOwnBorders: Bool) -> DirectionalEdges {
            func hit(_ direction: EdgeDetector.Direction, _ stop: Stop?) -> EdgeHit? {
                edge(direction, countingBorder: countingOwnBorders && stop?.wraps == .near)
            }
            return DirectionalEdges(cursorPosition: cursor, origin: origin,
                                    left: hit(.left, left), right: hit(.right, right), top: hit(.top, top), bottom: hit(.bottom, bottom))
        }
    }

    /// Scan from a screen point (CG coords) in the four directions, skipping `skip…` nearer edges.
    /// `findingSides` also works out whose border each stop's is (`Stop.wraps`), which costs a walk along it.
    /// `passingText`: lines pass through the text `setText` kept.
    package func scan(from point: CGPoint, skipLeft: Int = 0, skipRight: Int = 0,
                      skipTop: Int = 0, skipBottom: Int = 0, findingSides: Bool = false, passingText: Bool = false) -> Scan {
        let px = min(max(Int((point.x - screenFrame.origin.x) * scale), 0), width - 1)
        let py = min(max(Int((point.y - screenFrame.origin.y) * scale), 0), height - 1)
        func stop(_ dx: Int, _ dy: Int, _ skip: Int) -> Stop? {
            guard var stop = walk(x: px, y: py, dx: dx, dy: dy, skip: skip, passingText: passingText) else { return nil }
            if findingSides, stop.border > 0 {
                stop.wraps = side(ofBorderAt: stop.steps, width: stop.border, on: Line(self, x: px, y: py, dx: dx, dy: dy))
            }
            return stop
        }
        return Scan(cursor: point,
                    left: stop(-1, 0, skipLeft), right: stop(1, 0, skipRight),
                    top: stop(0, -1, skipTop), bottom: stop(0, 1, skipBottom),
                    pixel: (px, py), frame: screenFrame, scale: scale)
    }

    /// Which side of it the border that starts at `edge` wraps around.
    ///
    /// A border goes around its box, so at its ends it turns toward the box. The scan follows the
    /// line both ways along its length to where it stops being that line, and reads the turn there:
    /// - A square corner: over the line's last pixels its color carries on to one side, as the
    ///   border of the next side.
    /// - A rounded corner: the line drifts toward the box, so the pixel on its other side is the
    ///   first to lose the border's color.
    /// A turn shows against the color it turns into, and weighs as much as that color differed
    /// from the border's: a shadow that happens to have the border's color weighs next to nothing.
    private func side(ofBorderAt edge: Int, width: Int, on line: Line) -> Side {
        guard edge >= 1 else { return .neither }
        let border = line.color(edge)
        let across = 3      // pixels to the side of the line that must carry its color at a square corner
        var near: Int32 = 0, far: Int32 = 0
        func isBorder(_ color: Color?) -> Bool { color.map { Self.change($0, border) <= Tune.borderSame } ?? false }
        // What a turn to each side would show against: the colors beside the line where the scan crossed it
        let nearWeight = Self.change(line.color(edge - 1), border)
        let farWeight = line.at(edge + width).map { Self.change($0, border) } ?? 0

        for direction in [-1, 1] {
            // To the end of the line: the same pixels on every row
            var end = 0
            while let beside = line.beside(direction * (end + 1)), (0..<width).allSatisfy({ isBorder(beside.at(edge + $0)) }) { end += 1 }

            var turned = false
            for row in max(end - width + 1, 1)...max(end, 1) {
                guard let beside = line.beside(direction * row) else { break }
                if (1...across).allSatisfy({ isBorder(beside.at(edge - $0)) }) { near = max(near, nearWeight); turned = true }
                if (1...across).allSatisfy({ isBorder(beside.at(edge + width - 1 + $0)) }) { far = max(far, farWeight); turned = true }
            }
            guard !turned, let beside = line.beside(direction * (end + 1)) else { continue }
            if width > 1 {
                let nearEndHolds = isBorder(beside.at(edge)), farEndHolds = isBorder(beside.at(edge + width - 1))
                if nearEndHolds, !farEndHolds { near = max(near, nearWeight) }
                if farEndHolds, !nearEndHolds { far = max(far, farWeight) }
            } else {
                // One pixel wide (a border at 1x, a hairline at 2x): it has no two ends to compare.
                // Follow it into the curve instead, a pixel over at most on each row, as long as
                // it stands out from the pixels around it, and see which way it goes.
                var position = edge
                for row in (end + 1)...(end + 10) {
                    guard let beside = line.beside(direction * row) else { break }
                    func off(_ step: Int) -> Int32 { beside.at(step).map { Self.change($0, border) } ?? .max }
                    let best = [position, position - 1, position + 1].min { off($0) < off($1) }!
                    guard off(best) < .max, off(best) + Tune.borderEdge <= min(off(best - 2), off(best + 2)) else { break }
                    position = best
                    if position < edge { near = max(near, nearWeight) }
                    if position > edge { far = max(far, farWeight) }
                    if position != edge { break }
                }
            }
        }
        if near >= Tune.borderEdge, near >= 2 * far { return .near }
        if far >= Tune.borderEdge, far >= 2 * near { return .far }
        return .neither
    }

    // MARK: - Snap: inward from a dragged rectangle

    /// Scan inward from each side of a rectangle to the object inside it.
    /// `rect` is in CG screen coords. Returns the snapped rect, or nil unless edges are found on all 4 sides.
    ///
    /// The same scan as hovering, so it passes through a shadow around the object and stops at the
    /// object. A drag is around its object, so the object's 1px border is its own: `countingBorder`
    /// makes it part of the object, as it is for a hover inside. Text is an object here, whatever
    /// lines do when hovering: a drag around a paragraph snaps to it.
    package func snap(_ rect: CGRect, countingBorder: Bool, samplesPerSide: Int = 7) -> CGRect? {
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

        let (x0, x1) = countingBorder ? (left.outer, right.outer) : (left.inner, right.inner)
        let (y0, y1) = countingBorder ? (top.outer, bottom.outer) : (top.inner, bottom.inner)
        guard x0 < x1, y0 < y1 else { return nil }
        return CGRect(x: sf.origin.x + CGFloat(x0) / s, y: sf.origin.y + CGFloat(y0) / s,
                      width: CGFloat(x1 - x0) / s, height: CGFloat(y1 - y0) / s)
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
