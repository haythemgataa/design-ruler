import AppKit
import QuartzCore

/// Alignment Guides' launch: short lines shoot out from the cursor, scattered beside where the guide
/// will be, then snap into place and become it. A few say how far off they are, counting down to zero
/// on the way in. The scatter is different every time.
package final class SnapLaunch: LaunchAnimation {
    private enum Look {
        static let size: CGFloat = 140           // how far from the cursor most of it happens
        static let labels = 5
        static let labelGap: (across: CGFloat, up: CGFloat) = (16, 9)
        static let overrun: CGFloat = 40         // past the screen's edges: it follows the cursor a little
    }

    private let direction: Direction
    private let color: CGColor?
    private let room: (low: CGFloat, high: CGFloat)

    /// `color` is the guide's, or nil for the one that inverts what's under it. `room` is how far the
    /// screen goes on from the cursor along the guide, below or left and above or right.
    package init(cursor: CGPoint, scale: CGFloat, direction: Direction, color: CGColor?, room: (low: CGFloat, high: CGFloat)) {
        self.direction = direction
        self.color = color
        self.room = room
        super.init(cursor: cursor, scale: scale)
    }

    override var reveal: (from: CGFloat, to: CGFloat) { (0.62, 0.76) }
    override var end: CGFloat { SnapLine.end }

    override func build() {
        // A colored guide isn't inverted, so its pieces aren't either; the labels always are
        let lines: CALayer
        if color != nil {
            root.compositingFilter = nil
            lines = CALayer()
            root.addSublayer(lines)
        } else {
            lines = root
        }
        let marks = CALayer()
        if color != nil { marks.compositingFilter = BlendMode.difference }
        root.addSublayer(marks)

        let line = SnapLine(low: room.low + Look.overrun, high: room.high + Look.overrun, size: Look.size, hairline: hairline)
        for piece in line.pieces { add(piece, to: lines) }
        let near = line.pieces.filter { abs($0.middle) < Look.size }.sorted { abs($0.off) > abs($1.off) }
        for piece in near.prefix(Look.labels) { addLabel(piece, to: marks) }
    }

    private func place(along: CGFloat, off: CGFloat) -> CGPoint {
        direction == .vertical ? CGPoint(x: off, y: along) : CGPoint(x: along, y: off)
    }

    private func size(along: CGFloat, across: CGFloat) -> CGSize {
        direction == .vertical ? CGSize(width: across, height: along) : CGSize(width: along, height: across)
    }

    private func add(_ piece: SnapLine.Piece, to parent: CALayer) {
        let position = { (t: CGFloat) in
            let stroke = piece.stroke(at: t)
            return self.place(along: (stroke.from + stroke.to) / 2, off: stroke.off)
        }
        let size = { (t: CGFloat) in
            let stroke = piece.stroke(at: t)
            return self.size(along: abs(stroke.to - stroke.from), across: stroke.width)
        }
        let line = bar(size(end), opacity: piece.stroke(at: end).strength)
        if let color { line.backgroundColor = color }
        line.position = position(end)
        animate(line, "position") { NSValue(point: position($0)) }
        animate(line, "bounds.size") { NSValue(size: size($0)) }
        animate(line, "opacity") { piece.stroke(at: $0).strength }
        parent.addSublayer(line)
    }

    /// The distance on the far side of the piece, and a hairline toward the guide it belongs to.
    private func addLabel(_ piece: SnapLine.Piece, to parent: CALayer) {
        let side: CGFloat = piece.off < 0 ? -1 : 1
        let gap = direction == .vertical ? Look.labelGap.across : Look.labelGap.up
        let along = piece.scatteredMiddle
        let shown = { (t: CGFloat) in
            phase(t, piece.appears + 0.1, piece.appears + 0.22) * (1 - phase(piece.snapped(at: t), 0.75, 1))
        }
        var images: [Int: CGImage] = [:]
        let number = labelLayer(nil)
        number.opacity = 0
        animate(number, "position") { NSValue(point: self.place(along: along, off: piece.offset(at: $0) + side * gap)) }
        animate(number, "opacity") { shown($0) * 0.8 }
        step(number, "contents") { t in
            let value = Int(piece.offset(at: t).rounded())
            if let image = images[value] { return image }
            let image = self.label((side < 0 ? "\u{2212}" : "+") + String(abs(value)))
            images[value] = image
            return image as Any
        }
        parent.addSublayer(number)

        let leader = bar(.zero, opacity: 0)
        animate(leader, "position") { NSValue(point: self.place(along: along, off: (piece.offset(at: $0) - side) / 2)) }
        animate(leader, "bounds.size") { NSValue(size: self.size(along: self.hairline, across: max(0, abs(piece.offset(at: $0)) - 5))) }
        animate(leader, "opacity") { shown($0) * 0.35 }
        parent.addSublayer(leader)
    }
}

/// A line cut into pieces, over the launch's progress (0...1): they shoot out from a point on it,
/// scattered to both sides, then snap in and make it whole at `end`. Random every time.
public struct SnapLine {
    /// Progress at which the pieces are the line.
    public static let end: CGFloat = 0.84

    private static let spread: CGFloat = 0.32        // furthest off the line, in sizes
    private static let firstPiece: CGFloat = 17      // pt; each piece is `growth` longer than the last
    private static let growth: CGFloat = 1.25

    public let pieces: [Piece]

    /// Runs `low` and `high` from its starting point. Most of the scatter is within `size` of it.
    public init(low: CGFloat, high: CGFloat, size: CGFloat, hairline: CGFloat) {
        pieces = Self.cut(high, side: 1, size: size, hairline: hairline) + Self.cut(low, side: -1, size: size, hairline: hairline)
    }

    /// One side of the line in pieces: short near the start, longer further out.
    private static func cut(_ total: CGFloat, side: CGFloat, size: CGFloat, hairline: CGFloat) -> [Piece] {
        var pieces: [Piece] = [], from: CGFloat = 0, length = firstPiece
        while from < total {
            var piece = length * .random(in: 0.7...1.4)
            if total - from - piece < 14 { piece = total - from }
            let middle = from + piece / 2, distance = min(1, middle / (size * 2.6))
            let amplitude = size * spread * exp(-middle / (size * 1.5)) + 4
            let scattered = piece * .random(in: 0.45...0.8)
            pieces.append(Piece(
                side: side, near: from, far: from + piece,
                start: from + (piece - scattered) * .random(in: 0.2...0.8), length: scattered,
                off: amplitude * .random(in: 0.25...1) * (Bool.random() ? 1 : -1),
                width: [1.5, 1, hairline][Int.random(in: 0...2)], alpha: .random(in: 0.6...1),
                // From the start outward, both growing and snapping
                appears: 0.2 * pow(distance, 0.8) + .random(in: 0...0.05),
                snaps: 0.46 + 0.13 * distance + .random(in: 0...0.035)
            ))
            from += piece
            length *= growth
        }
        return pieces
    }

    /// What to draw of a piece: a stroke parallel to the line, `off` it.
    public struct Stroke {
        public let from: CGFloat, to: CGFloat, off: CGFloat, width: CGFloat, strength: CGFloat
    }

    /// From `near` to `far` along the line (`side` says which way), first scattered `off` to one side.
    public struct Piece {
        let side: CGFloat
        let near: CGFloat, far: CGFloat          // in the line
        let start: CGFloat, length: CGFloat      // scattered
        let off: CGFloat, width: CGFloat, alpha: CGFloat
        let appears: CGFloat, snaps: CGFloat

        var middle: CGFloat { side * (near + far) / 2 }
        var scatteredMiddle: CGFloat { side * (start + length / 2) }

        func snapped(at t: CGFloat) -> CGFloat { phase(t, snaps, snaps + 0.17, Ease.snap) }

        /// How far off the line it is: drifting a little further out until it snaps in.
        func offset(at t: CGFloat) -> CGFloat {
            off * (1 + 0.1 * phase(t, appears + 0.1, snaps)) * (1 - snapped(at: t))
        }

        public func stroke(at t: CGFloat) -> Stroke {
            let k = snapped(at: t)
            // The near end stays put while the far one shoots away from the start
            let grown = start + length * phase(t, appears, appears + 0.2, Ease.outExpo)
            // It lands with a brief thickening
            let hit = phase(t, snaps + 0.12, snaps + 0.16) * (1 - phase(t, snaps + 0.17, min(SnapLine.end, snaps + 0.27)))
            return Stroke(
                from: side * (start + (near - start) * k), to: side * (grown + (far - grown) * k), off: offset(at: t),
                width: width + (1 - width) * k + 0.8 * hit, strength: t < appears ? 0 : alpha + (1 - alpha) * k
            )
        }
    }
}
