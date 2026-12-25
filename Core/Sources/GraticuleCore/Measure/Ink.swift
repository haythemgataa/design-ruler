import CoreGraphics
import Foundation

/// A capture's bytes as `ColorMap` holds them, for reading off the main thread: they never change.
package struct Pixels: @unchecked Sendable {
    let data: CFData                 // keeps `base` alive
    let base: UnsafePointer<UInt8>   // 4 bytes per pixel, rows `bytesPerRow` apart
    package let width: Int, height: Int
    let bytesPerRow: Int
    let colorOffset: Int             // where a pixel's three color bytes start
    let blueFirst: Bool
    package let scale: CGFloat       // pixels per point
}

/// What lines pass through on a capture: a bit per pixel, and the same as rectangles to fade.
package struct TextMask: Sendable {
    /// One bit per pixel, in rows of `stride` words.
    package let bits: [UInt64]
    package let stride: Int
    /// The rectangles that are passed whole, each with the one color its ink sits on. None overlap.
    package let areas: [ColorMap.TextArea]
}

/// The ink on a capture: the letters, icons and other small marks that sit on one ground, which
/// Measure's lines pass through.
///
/// The capture is cut into its smooth areas: pixels within 2 levels of a neighbor belong
/// together, so a flat fill, a gentle gradient and the capture's dither are each one area. A mark
/// is whatever a single area surrounds completely: a letter with its anti-aliasing and the
/// counters inside it, an icon, a bullet. What it is doesn't matter, only that the area it sits on
/// carries on all around it, so a line that passes it is back where it was.
///
/// Two kinds of mark are ink:
/// - Small ones, found without being told: no larger than `Tune.largest` points either way.
/// - Whatever lies in a box the text finder found, at any size: a headline's letters.
/// A plain filled rectangle or circle is a box, not a mark, however small, and so is a cell of a
/// grid.
///
/// Built once per capture, off the main thread: it reads every pixel a few times, 50 to 90 ms
/// for a MacBook's screen, and holds 4 bytes a pixel. `text(in:)` then answers for any list of
/// found boxes. Nothing in it changes after `init`.
package final class Ink: @unchecked Sendable {
    package enum Tune {
        /// Neighbors within this of each other, on every channel, belong to one area. A wide-gamut
        /// display's capture puts one neighbor in ten 2 levels off, in what an AppKit view draws.
        static let same: Int32 = 2
        /// Points: a mark no larger than this each way is ink without being told (an icon, a letter).
        static let largest: CGFloat = 22
        /// A mark has a pixel at least this far from its ground: anything less is the capture's dither.
        static let contrast: Int32 = 4
        /// Points out from a mark's box where its ground still has to be a good share of what
        /// there is. A cell of a grid is surrounded by the grid's lines, not sitting on a ground.
        static let roomAt: CGFloat = 1.5
        static let roomShare = 0.4
        /// Points: a plain filled shape at least this large each way is a box, not a mark.
        static let plainBox: CGFloat = 6
        /// The share of its box a plain shape fills: a circle fills 0.79 of its square.
        static let plainFill = 0.7
        /// The ground of a found box of text: the area most of the box is, and at least this share of it.
        static let groundShare = 0.3
        /// How far past a found box its letters may reach: this share of its height, `reachLeast` points at least.
        static let reach: CGFloat = 0.3
        static let reachLeast: CGFloat = 2
        /// Points: a found box taller than this isn't a line of text, whatever the finder says.
        static let tallestLine: CGFloat = 256
        /// Marks side by side on one ground become one rectangle when the gap between them is
        /// within this share of the taller one's height.
        static let wordGap: CGFloat = 0.75
        /// A rectangle's ground is one color when its pixels are within this of each other.
        static let oneColor: Int32 = 3
    }

    private let pixels: Pixels
    private let width: Int, height: Int
    /// Per pixel: the number of the smooth area it is in.
    private let area: UnsafeMutablePointer<Int32>
    /// Per area: the mark it is part of (the lowest-numbered area of the mark), for the areas of
    /// small marks. -1 for every other area.
    private let markOf: UnsafeMutablePointer<Int32>
    /// The small marks, found without being told.
    private var marks: [Piece] = []
    /// Their pixels.
    private var marked: Bits

    /// A mark that lines pass through: its box in pixels (both ends included) and its ground's area.
    private struct Piece {
        var x0: Int, y0: Int, x1: Int, y1: Int
        var ground: Int32
        var width: Int { x1 - x0 + 1 }
        var height: Int { y1 - y0 + 1 }
    }

    /// One bit per pixel.
    private struct Bits {
        var words: [UInt64]
        let stride: Int

        init(width: Int, height: Int) {
            stride = (width + 63) / 64
            words = [UInt64](repeating: 0, count: stride * height)
        }

        @inline(__always) func has(_ x: Int, _ y: Int) -> Bool {
            (words[y * stride + (x >> 6)] >> UInt64(x & 63)) & 1 == 1
        }

        @inline(__always) mutating func set(_ x: Int, _ y: Int) {
            words[y * stride + (x >> 6)] |= UInt64(1) << UInt64(x & 63)
        }

        /// Every set bit and the eight around it.
        func grown() -> Bits {
            var out = self
            let rows = words.count / max(stride, 1)
            // Sideways first, then that up and down
            for y in 0..<rows {
                let row = y * stride
                for i in 0..<stride {
                    let word = words[row + i]
                    var wide = word | (word << 1) | (word >> 1)
                    if i > 0 { wide |= words[row + i - 1] >> 63 }
                    if i < stride - 1 { wide |= words[row + i + 1] << 63 }
                    out.words[row + i] = wide
                }
            }
            var result = out
            for y in 0..<rows {
                let row = y * stride
                for i in 0..<stride {
                    var word = out.words[row + i]
                    if y > 0 { word |= out.words[row - stride + i] }
                    if y < rows - 1 { word |= out.words[row + stride + i] }
                    result.words[row + i] = word
                }
            }
            return result
        }

        mutating func fill(x0: Int, y0: Int, x1: Int, y1: Int) {
            for y in y0...y1 {
                var x = x0
                while x <= x1 {
                    let word = x >> 6
                    let last = min(x1 - (word << 6), 63)
                    let upToLast = last == 63 ? ~UInt64(0) : (UInt64(1) << UInt64(last + 1)) - 1
                    words[y * stride + word] |= upToLast & ~((UInt64(1) << UInt64(x & 63)) - 1)
                    x = (word + 1) << 6
                }
            }
        }
    }

    deinit {
        area.deallocate()
        markOf.deallocate()
    }

    @inline(__always) private static func near(_ p: UnsafePointer<UInt8>, _ q: UnsafePointer<UInt8>) -> Bool {
        abs(Int32(p[0]) - Int32(q[0])) <= Tune.same && abs(Int32(p[1]) - Int32(q[1])) <= Tune.same
            && abs(Int32(p[2]) - Int32(q[2])) <= Tune.same
    }

    @inline(__always) private func color(_ x: Int, _ y: Int) -> SIMD3<Int32> {
        let p = pixels.base + (y * pixels.bytesPerRow + x * 4 + pixels.colorOffset)
        return SIMD3(Int32(p[0]), Int32(p[1]), Int32(p[2]))
    }

    @inline(__always) private static func change(_ a: SIMD3<Int32>, _ b: SIMD3<Int32>) -> Int32 {
        let d = a &- b
        return pointwiseMax(d, 0 &- d).max()
    }

    // MARK: - Reading a capture

    package init(_ pixels: Pixels) {
        self.pixels = pixels
        let w = pixels.width, h = pixels.height
        (width, height) = (w, h)
        let area = UnsafeMutablePointer<Int32>.allocate(capacity: w * h)
        self.area = area
        marked = Bits(width: w, height: h)

        // The smooth areas: each pixel joins the pixel to its left and the one above where it is
        // within `same` of them. `parent` chains an area's first numbers to its lowest.
        let parent = UnsafeMutablePointer<Int32>.allocate(capacity: w * h)
        defer { parent.deallocate() }
        var made: Int32 = 0
        let rowBytes = pixels.bytesPerRow
        for y in 0..<h {
            let row = pixels.base + (y * rowBytes + pixels.colorOffset)
            let line = area + y * w
            for x in 0..<w {
                let p = row + x * 4
                var label: Int32 = -1
                if x > 0, Self.near(p, p - 4) { label = line[x - 1] }
                if y > 0, Self.near(p, p - rowBytes) {
                    let above = line[x - w]
                    if label < 0 {
                        label = above
                    } else if label != above {
                        var a = label, b = above
                        while parent[Int(a)] != a { parent[Int(a)] = parent[Int(parent[Int(a)])]; a = parent[Int(a)] }
                        while parent[Int(b)] != b { parent[Int(b)] = parent[Int(parent[Int(b)])]; b = parent[Int(b)] }
                        if a < b { parent[Int(b)] = a } else if b < a { parent[Int(a)] = b }
                        label = min(a, b)
                    }
                }
                if label < 0 {
                    label = made
                    parent[Int(made)] = made
                    made += 1
                }
                line[x] = label
            }
        }
        // Number the areas from 0. A parent is never a higher number, so one pass in order does it.
        var count = 0
        for label in 0..<Int(made) {
            let p = Int(parent[label])
            if p == label {
                parent[label] = Int32(count)
                count += 1
            } else {
                parent[label] = parent[p]
            }
        }

        // Each area's box and size
        let minX = UnsafeMutablePointer<Int32>.allocate(capacity: count), maxX = UnsafeMutablePointer<Int32>.allocate(capacity: count)
        let minY = UnsafeMutablePointer<Int32>.allocate(capacity: count), maxY = UnsafeMutablePointer<Int32>.allocate(capacity: count)
        let size = UnsafeMutablePointer<Int32>.allocate(capacity: count)
        defer { minX.deallocate(); maxX.deallocate(); minY.deallocate(); maxY.deallocate(); size.deallocate() }
        minX.initialize(repeating: .max, count: count)
        maxX.initialize(repeating: -1, count: count)
        minY.initialize(repeating: -1, count: count)
        maxY.initialize(repeating: -1, count: count)
        size.initialize(repeating: 0, count: count)
        for y in 0..<h {
            let line = area + y * w
            for x in 0..<w {
                let a = Int(parent[Int(line[x])])
                line[x] = Int32(a)
                if Int32(x) < minX[a] { minX[a] = Int32(x) }
                if Int32(x) > maxX[a] { maxX[a] = Int32(x) }
                if minY[a] < 0 { minY[a] = Int32(y) }
                maxY[a] = Int32(y)
                size[a] += 1
            }
        }

        // Small areas that touch, corners included, make up one mark: a letter's strokes, its
        // anti-aliasing, the counters inside it. `markOf` chains a mark's areas to its lowest.
        let limit = Int32((Tune.largest * pixels.scale).rounded())
        let markOf = UnsafeMutablePointer<Int32>.allocate(capacity: max(count, 1))
        self.markOf = markOf
        for a in 0..<count {
            markOf[a] = maxX[a] - minX[a] < limit && maxY[a] - minY[a] < limit ? Int32(a) : -1
        }
        @inline(__always) func join(_ a: Int32, _ b: Int32) {
            var a = a, b = b
            while markOf[Int(a)] != a { markOf[Int(a)] = markOf[Int(markOf[Int(a)])]; a = markOf[Int(a)] }
            while markOf[Int(b)] != b { markOf[Int(b)] = markOf[Int(markOf[Int(b)])]; b = markOf[Int(b)] }
            if a < b { markOf[Int(b)] = a } else if b < a { markOf[Int(a)] = b }
        }
        for y in 0..<h {
            let line = area + y * w
            for x in 0..<w {
                let a = line[x]
                guard markOf[Int(a)] >= 0 else { continue }
                if x > 0 {
                    let b = line[x - 1]
                    if b != a, markOf[Int(b)] >= 0 { join(a, b) }
                }
                guard y > 0 else { continue }
                let above = line - w
                let b = above[x]
                if b != a, markOf[Int(b)] >= 0 { join(a, b) }
                if x > 0 {
                    let c = above[x - 1]
                    if c != a, markOf[Int(c)] >= 0 { join(a, c) }
                }
                if x < w - 1 {
                    let c = above[x + 1]
                    if c != a, markOf[Int(c)] >= 0 { join(a, c) }
                }
            }
        }
        // A mark's box and its size
        for a in 0..<count where markOf[a] >= 0 {
            let m = Int(markOf[Int(markOf[a])])     // a parent is never higher, and already points at its mark
            markOf[a] = Int32(m)
            guard m != a else { continue }
            minX[m] = min(minX[m], minX[a]); maxX[m] = max(maxX[m], maxX[a])
            minY[m] = min(minY[m], minY[a]); maxY[m] = max(maxY[m], maxY[a])
            size[m] += size[a]
        }

        // What surrounds each mark: one area all around, or it isn't a mark (it straddles an edge,
        // or is the anti-aliasing between two areas). `ground`: -1 not seen yet, -2 no single one.
        let ground = UnsafeMutablePointer<Int32>.allocate(capacity: max(count, 1))
        defer { ground.deallocate() }
        for a in 0..<count {
            ground[a] = markOf[a] == Int32(a) && maxX[a] - minX[a] < limit && maxY[a] - minY[a] < limit ? -1 : -2
        }
        for y in 0..<h {
            let line = area + y * w
            for x in 0..<w {
                let m = Int(markOf[Int(line[x])])
                guard m >= 0, ground[m] != -2 else { continue }
                guard x > 0, y > 0, x < w - 1, y < h - 1 else { ground[m] = -2; continue }
                for dy in -1...1 {
                    let other = line + dy * w
                    for dx in -1...1 {
                        let b = other[x + dx]
                        guard markOf[Int(b)] < 0 else { continue }
                        if ground[m] == -1 { ground[m] = b } else if ground[m] != b { ground[m] = -2 }
                    }
                }
            }
        }

        for m in 0..<count where markOf[m] == Int32(m) && ground[m] >= 0 {
            let piece = Piece(x0: Int(minX[m]), y0: Int(minY[m]), x1: Int(maxX[m]), y1: Int(maxY[m]), ground: ground[m])
            guard isInk(piece, mark: Int32(m), size: Int(size[m])) else { continue }
            marks.append(piece)
            for y in piece.y0...piece.y1 {
                let line = area + y * w
                for x in piece.x0...piece.x1 where markOf[Int(line[x])] == Int32(m) { marked.set(x, y) }
            }
        }
    }

    /// Whether a small thing on one ground is ink: it stands out, its ground is around it and not
    /// just a grid's lines, and it isn't a plain box.
    private func isInk(_ piece: Piece, mark: Int32, size: Int) -> Bool {
        // Its ground's color, from the pixels just around it
        var sum = SIMD3<Int32>(), count: Int32 = 0
        var low = SIMD3<Int32>(repeating: 255), high = SIMD3<Int32>.zero
        for y in max(piece.y0 - 1, 0)...min(piece.y1 + 1, height - 1) {
            for x in max(piece.x0 - 1, 0)...min(piece.x1 + 1, width - 1) where area[y * width + x] == piece.ground {
                let pixel = color(x, y)
                sum &+= pixel
                low = pointwiseMin(low, pixel)
                high = pointwiseMax(high, pixel)
                count += 1
            }
        }
        guard count > 0 else { return false }
        let mean = (sum &+ SIMD3<Int32>(repeating: count / 2)) / SIMD3<Int32>(repeating: count)
        var contrast: Int32 = 0
        for y in piece.y0...piece.y1 {
            for x in piece.x0...piece.x1 where markOf[Int(area[y * width + x])] == mark {
                contrast = max(contrast, Self.change(color(x, y), mean))
            }
        }
        // It stands out, and by more than its ground varies around it. A gradient that fades into
        // its page is one area with the page: on its hard edge, a bit of anti-aliasing has that
        // one area on both sides, at two colors further apart than it is from either.
        guard contrast >= Tune.contrast, contrast > (high &- low).max() else { return false }
        // A speck of less than a point's worth of pixels is a photo's grain, not a mark
        let pixel = Int(pixels.scale.rounded())
        guard size >= pixel * pixel || pixel < 2 else { return false }

        // Room around it: a few pixels out, a good share of what there is has to be its ground
        let r = max(Int((Tune.roomAt * pixels.scale).rounded()), 2)
        var ring = 0, open = 0
        func look(_ x: Int, _ y: Int) {
            ring += 1
            if x >= 0, y >= 0, x < width, y < height, area[y * width + x] == piece.ground { open += 1 }
        }
        for x in (piece.x0 - r)...(piece.x1 + r) {
            look(x, piece.y0 - r)
            look(x, piece.y1 + r)
        }
        for y in (piece.y0 - r + 1)...(piece.y1 + r - 1) {
            look(piece.x0 - r, y)
            look(piece.x1 + r, y)
        }
        guard Double(open) >= Double(ring) * Tune.roomShare else { return false }

        return !isPlainBox(piece, mark: mark, ground: mean)
    }

    /// A plain filled shape: one color inside, reaching the middle of all four sides of its box,
    /// its four corners cut alike. A rectangle, a rounded one, a circle: a swatch, a dot, a knob.
    /// Those are boxes to measure. A folder, a star or a letter isn't such a shape, nor is an
    /// outline around something else: a checkbox, ticked or not.
    private func isPlainBox(_ piece: Piece, mark: Int32, ground: SIMD3<Int32>) -> Bool {
        let least = Int((Tune.plainBox * pixels.scale).rounded())
        guard piece.width >= least, piece.height >= least else { return false }
        func has(_ x: Int, _ y: Int) -> Bool {
            x >= piece.x0 && x <= piece.x1 && y >= piece.y0 && y <= piece.y1 && markOf[Int(area[y * width + x])] == mark
        }
        let midX = (piece.x0 + piece.x1) / 2, midY = (piece.y0 + piece.y1) / 2
        // The middle of each side, on its outermost line or the next (anti-aliasing)
        guard has(midX, piece.y0) || has(midX, piece.y0 + 1), has(midX, piece.y1) || has(midX, piece.y1 - 1),
              has(piece.x0, midY) || has(piece.x0 + 1, midY), has(piece.x1, midY) || has(piece.x1 - 1, midY) else { return false }
        // What each corner's quarter of the box leaves empty
        var empty = [0, 0, 0, 0]
        for y in piece.y0...piece.y1 {
            for x in piece.x0...piece.x1 where !has(x, y) {
                empty[(y > midY ? 2 : 0) + (x > midX ? 1 : 0)] += 1
            }
        }
        let box = piece.width * piece.height
        let emptied = empty[0] + empty[1] + empty[2] + empty[3]
        let uneven = empty.max()! - empty.min()!
        // A plus or a diamond reaches all four sides too, and leaves most of its box empty
        guard Double(emptied) <= Double(box) * (1 - Tune.plainFill), uneven <= max(box / 48, 2) else { return false }

        // One color inside: two pixels in from its edge, past any anti-aliasing
        var low = SIMD3<Int32>(repeating: 255), high = SIMD3<Int32>.zero
        var deep = 0
        if piece.width > 4, piece.height > 4 {
            for y in (piece.y0 + 2)...(piece.y1 - 2) {
                for x in (piece.x0 + 2)...(piece.x1 - 2) {
                    var inside = true
                    for ny in (y - 2)...(y + 2) where inside {
                        for nx in (x - 2)...(x + 2) where !has(nx, ny) { inside = false; break }
                    }
                    guard inside else { continue }
                    let pixel = color(x, y)
                    low = pointwiseMin(low, pixel)
                    high = pointwiseMax(high, pixel)
                    deep += 1
                }
            }
        }
        guard deep > 0, (high &- low).max() <= Tune.oneColor else { return false }
        // And nothing in it but that color and its blend into the ground: an outline of another
        // color isn't part of a plain shape
        let from = pointwiseMin(low, ground) &- SIMD3<Int32>(repeating: Tune.oneColor)
        let to = pointwiseMax(high, ground) &+ SIMD3<Int32>(repeating: Tune.oneColor)
        for y in piece.y0...piece.y1 {
            for x in piece.x0...piece.x1 where has(x, y) {
                let pixel = color(x, y)
                if pointwiseMin(pixel, from) != from || pointwiseMax(pixel, to) != to { return false }
            }
        }
        return true
    }

    // MARK: - What lines pass through

    /// The ink of this capture: its small marks, and whatever sits in `boxes`, the text a finder
    /// found (in the capture's pixels, top-left origin).
    package func text(in boxes: [CGRect]) -> TextMask {
        var ink = marked
        var pieces = marks
        for box in boxes { take(box, into: &ink, &pieces) }

        // A mark's fringe: the pixel of ground next to it, which its anti-aliasing can leave a
        // level or two off. Every pixel around a mark is its ground, so this never reaches
        // anything else.
        var passed = ink.grown()

        // Marks in a row on one ground are one rectangle: a word, a line, a label with its icon.
        // A rectangle that holds nothing but its marks and their ground is passed whole, and
        // fades as one where that ground is one color.
        var areas: [ColorMap.TextArea] = []
        var whole: [Piece] = []
        for group in rows(of: pieces) {
            var box = group[0]
            for piece in group.dropFirst() {
                box.x0 = min(box.x0, piece.x0); box.y0 = min(box.y0, piece.y0)
                box.x1 = max(box.x1, piece.x1); box.y1 = max(box.y1, piece.y1)
            }
            let around = ground(of: box, in: passed)
            if around != .other { whole.append(box) }
            if case .one(let color) = around {
                areas.append(area(box, color))
                continue
            }
            // Not alone in its rectangle, or on a gradient: each mark by itself
            guard group.count > 1 else { continue }
            for piece in group {
                let own = ground(of: piece, in: passed)
                if own != .other, around == .other { whole.append(piece) }
                if case .one(let color) = own { areas.append(area(piece, color)) }
            }
        }
        for piece in whole {
            passed.fill(x0: max(piece.x0 - 1, 0), y0: max(piece.y0 - 1, 0), x1: min(piece.x1 + 1, width - 1), y1: min(piece.y1 + 1, height - 1))
        }
        return TextMask(bits: passed.words, stride: passed.stride, areas: Self.apart(areas))
    }

    private func area(_ piece: Piece, _ color: SIMD3<UInt8>) -> ColorMap.TextArea {
        let x0 = max(piece.x0 - 1, 0), y0 = max(piece.y0 - 1, 0)
        let x1 = min(piece.x1 + 1, width - 1), y1 = min(piece.y1 + 1, height - 1)
        return ColorMap.TextArea(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1, ground: color)
    }

    /// What a rectangle of ink sits on.
    private enum Around: Equatable {
        /// Its ground, at one color: red, green, blue as the capture holds them.
        case one(SIMD3<UInt8>)
        /// Its ground, at more than one color: a gradient.
        case shaded
        /// Something else lies in the rectangle too.
        case other
    }

    /// What is in a rectangle and the pixel around it, besides its ink: nothing but the ground
    /// (at one color or not), or something else as well. A pixel that isn't ground but has its
    /// color, to within `oneColor`, is as good as ground: a faint speck of anti-aliasing.
    private func ground(of piece: Piece, in passed: Bits) -> Around {
        var low = SIMD3<Int32>(repeating: 255), high = SIMD3<Int32>.zero, sum = SIMD3<Int32>.zero
        var count: Int32 = 0
        var strays: [SIMD3<Int32>] = []
        for y in max(piece.y0 - 2, 0)...min(piece.y1 + 2, height - 1) {
            for x in max(piece.x0 - 2, 0)...min(piece.x1 + 2, width - 1) {
                // The pixel next to ink is its fringe, ground or not: its color says nothing
                guard !passed.has(x, y) else { continue }
                if area[y * width + x] == piece.ground {
                    let pixel = color(x, y)
                    low = pointwiseMin(low, pixel)
                    high = pointwiseMax(high, pixel)
                    sum &+= pixel
                    count += 1
                } else {
                    strays.append(color(x, y))
                    if strays.count > 64 { return .other }
                }
            }
        }
        guard count > 0 else { return .other }
        for stray in strays where Self.change(stray, low) > Tune.oneColor || Self.change(stray, high) > Tune.oneColor { return .other }
        guard (high &- low).max() <= Tune.oneColor else { return .shaded }
        let mean = (sum &+ SIMD3<Int32>(repeating: count / 2)) / SIMD3<Int32>(repeating: count)
        let bytes = SIMD3<UInt8>(truncatingIfNeeded: mean)
        return .one(pixels.blueFirst ? SIMD3(bytes.z, bytes.y, bytes.x) : bytes)
    }

    /// Group marks that stand side by side on one ground.
    private func rows(of pieces: [Piece]) -> [[Piece]] {
        let order = pieces.indices.sorted {
            pieces[$0].ground != pieces[$1].ground ? pieces[$0].ground < pieces[$1].ground : pieces[$0].x0 < pieces[$1].x0
        }
        var group = Array(pieces.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while group[i] != i { group[i] = group[group[i]]; i = group[i] }
            return i
        }
        var open: [Int] = []    // marks on the ground being swept that a later one may still reach
        var reach = 0           // the farthest any mark's gap can span, on this ground so far
        var current: Int32 = -1
        for i in order {
            let piece = pieces[i]
            if piece.ground != current {
                (current, open, reach) = (piece.ground, [], 0)
            }
            let span = Int(Tune.wordGap * CGFloat(piece.height)) + 1
            open.removeAll { pieces[$0].x1 + reach < piece.x0 - span }
            for j in open {
                let other = pieces[j]
                let overlap = min(piece.y1, other.y1) - max(piece.y0, other.y0) + 1
                guard overlap * 2 >= min(piece.height, other.height) else { continue }
                let gap = piece.x0 - other.x1 - 1
                guard CGFloat(gap) <= Tune.wordGap * CGFloat(max(piece.height, other.height)) else { continue }
                let (a, b) = (root(i), root(j))
                if a != b { group[max(a, b)] = min(a, b) }
            }
            open.append(i)
            reach = max(reach, span)
        }
        var groups: [Int: [Piece]] = [:]
        for i in pieces.indices { groups[root(i), default: []].append(pieces[i]) }
        return groups.keys.sorted().map { groups[$0]! }
    }

    /// Cut the areas so that none overlap: each is what the ones before it left of its rectangle.
    private static func apart(_ areas: [ColorMap.TextArea]) -> [ColorMap.TextArea] {
        struct Rect { var x0: Int, y0: Int, x1: Int, y1: Int }
        var kept: [(Rect, SIMD3<UInt8>)] = []
        // By rows of a coarse grid, so each area is only compared with those near it
        var near: [Int: [Int]] = [:]
        let band = 64
        for area in areas {
            var pieces = [Rect(x0: area.x, y0: area.y, x1: area.x + area.width - 1, y1: area.y + area.height - 1)]
            let bands = (area.y / band)...((area.y + area.height - 1) / band)
            var seen = Set<Int>()
            for b in bands {
                for index in near[b] ?? [] where seen.insert(index).inserted {
                    let cut = kept[index].0
                    pieces = pieces.flatMap { piece -> [Rect] in
                        guard piece.x0 <= cut.x1, cut.x0 <= piece.x1, piece.y0 <= cut.y1, cut.y0 <= piece.y1 else { return [piece] }
                        var left: [Rect] = []
                        if cut.y0 > piece.y0 { left.append(Rect(x0: piece.x0, y0: piece.y0, x1: piece.x1, y1: cut.y0 - 1)) }
                        if cut.y1 < piece.y1 { left.append(Rect(x0: piece.x0, y0: cut.y1 + 1, x1: piece.x1, y1: piece.y1)) }
                        let top = max(piece.y0, cut.y0), bottom = min(piece.y1, cut.y1)
                        if cut.x0 > piece.x0 { left.append(Rect(x0: piece.x0, y0: top, x1: cut.x0 - 1, y1: bottom)) }
                        if cut.x1 < piece.x1 { left.append(Rect(x0: cut.x1 + 1, y0: top, x1: piece.x1, y1: bottom)) }
                        return left
                    }
                }
            }
            for piece in pieces {
                for b in (piece.y0 / band)...(piece.y1 / band) { near[b, default: []].append(kept.count) }
                kept.append((piece, area.ground))
            }
        }
        return kept.map { ColorMap.TextArea(x: $0.0.x0, y: $0.0.y0, width: $0.0.x1 - $0.0.x0 + 1, height: $0.0.y1 - $0.0.y0 + 1, ground: $0.1) }
    }

    /// Take the ink in a box the text finder found. The box only says where to look: Vision draws
    /// it a few pixels loose or tight, through an icon beside the text or the end of a pill around
    /// it. The ground is the area most of the box is. Whatever else starts in the box and ends
    /// within reach of it is the text's ink: its letters at any size, an underline. What runs on
    /// past that isn't: the box's own border, the icon's button, the card beyond.
    private func take(_ box: CGRect, into ink: inout Bits, _ pieces: inout [Piece]) {
        guard box.minX.isFinite, box.minY.isFinite, box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0,
              box.maxX > 0, box.maxY > 0, box.minX < CGFloat(width), box.minY < CGFloat(height),
              box.height <= Tune.tallestLine * pixels.scale else { return }
        let bx0 = Int(max(box.minX.rounded(.down), 0)), by0 = Int(max(box.minY.rounded(.down), 0))
        let bx1 = Int(min(box.maxX.rounded(.up), CGFloat(width))) - 1, by1 = Int(min(box.maxY.rounded(.up), CGFloat(height))) - 1
        guard bx0 <= bx1, by0 <= by1 else { return }

        // The ground: counted in runs, since most of a row is one area
        var counts: [Int32: Int] = [:]
        for y in by0...by1 {
            let line = area + y * width
            var run = line[bx0], start = bx0
            for x in (bx0 + 1)...max(bx1, bx0 + 1) where x <= bx1 && line[x] != run {
                counts[run, default: 0] += x - start
                (run, start) = (line[x], x)
            }
            counts[run, default: 0] += bx1 + 1 - start
        }
        guard let (ground, most) = counts.max(by: { $0.value < $1.value }),
              Double(most) >= Double((bx1 - bx0 + 1) * (by1 - by0 + 1)) * Tune.groundShare else { return }

        let reach = Int((max(Tune.reach * box.height, Tune.reachLeast * pixels.scale)).rounded(.up))
        let rx0 = max(bx0 - reach, 0), ry0 = max(by0 - reach, 0)
        let rx1 = min(bx1 + reach, width - 1), ry1 = min(by1 + reach, height - 1)
        let rw = rx1 - rx0 + 1, rh = ry1 - ry0 + 1
        var seen = [Bool](repeating: false, count: rw * rh)
        var stack: [Int32] = []
        var found: [Int32] = []
        for sy in by0...by1 {
            for sx in bx0...bx1 where area[sy * width + sx] != ground && !seen[(sy - ry0) * rw + (sx - rx0)] && !ink.has(sx, sy) {
                // Everything that isn't ground and hangs together with this pixel
                found.removeAll(keepingCapacity: true)
                stack.append(Int32((sy - ry0) * rw + (sx - rx0)))
                seen[(sy - ry0) * rw + (sx - rx0)] = true
                var runsOn = false
                var piece = Piece(x0: sx, y0: sy, x1: sx, y1: sy, ground: ground)
                while let local = stack.popLast() {
                    let lx = Int(local) % rw, ly = Int(local) / rw
                    let x = lx + rx0, y = ly + ry0
                    found.append(local)
                    if lx == 0 || ly == 0 || lx == rw - 1 || ly == rh - 1 { runsOn = true }
                    piece.x0 = min(piece.x0, x); piece.x1 = max(piece.x1, x)
                    piece.y0 = min(piece.y0, y); piece.y1 = max(piece.y1, y)
                    for ny in max(ly - 1, 0)...min(ly + 1, rh - 1) {
                        for nx in max(lx - 1, 0)...min(lx + 1, rw - 1) {
                            let n = ny * rw + nx
                            guard !seen[n], area[(ny + ry0) * width + nx + rx0] != ground else { continue }
                            seen[n] = true
                            stack.append(Int32(n))
                        }
                    }
                }
                guard !runsOn else { continue }
                for local in found { ink.set(Int(local) % rw + rx0, Int(local) / rw + ry0) }
                pieces.append(piece)
            }
        }
    }
}
