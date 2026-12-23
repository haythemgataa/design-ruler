import QuartzCore

/// Alignment Guides' launch: short lines shoot out from the cursor, scattered beside where the guide
/// will be, then snap into place and become it. A few say how far off they are, counting down to zero
/// on the way in. The scatter is different every time.
package final class SnapLaunch: LaunchAnimation {
    private enum Look {
        static let size: CGFloat = 140           // how far from the cursor most of it happens
        static let spread: CGFloat = 0.32        // furthest off the line, in sizes
        static let firstPiece: CGFloat = 17      // pt; each piece is `growth` longer than the last
        static let growth: CGFloat = 1.25
        static let labels = 5
        static let labelGap: (across: CGFloat, up: CGFloat) = (16, 9)
        static let overrun: CGFloat = 40         // past the screen's edges: it follows the cursor a little
    }

    /// A piece of the guide, along it from `near` to `far` (measured from the cursor, `side` says which
    /// way), first scattered `off` to one side.
    private struct Piece {
        let side: CGFloat
        let near: CGFloat, far: CGFloat          // in the line
        let start: CGFloat, length: CGFloat      // scattered
        let off: CGFloat, width: CGFloat, alpha: CGFloat
        let appears: CGFloat, snaps: CGFloat
        var middle: CGFloat { side * (near + far) / 2 }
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
    override var end: CGFloat { 0.84 }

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

        let pieces = cut(room.high, side: 1) + cut(room.low, side: -1)
        for piece in pieces { add(piece, to: lines) }
        let labeled = pieces.filter { abs($0.middle) < Look.size }.sorted { abs($0.off) > abs($1.off) }.prefix(Look.labels)
        for piece in labeled { addLabel(piece, to: marks) }
    }

    /// The guide from the cursor to the screen's edge, in pieces: short near the cursor, longer further out.
    private func cut(_ room: CGFloat, side: CGFloat) -> [Piece] {
        let total = room + Look.overrun
        var pieces: [Piece] = [], from: CGFloat = 0, length = Look.firstPiece
        while from < total {
            var piece = length * .random(in: 0.7...1.4)
            if total - from - piece < 14 { piece = total - from }
            let middle = from + piece / 2, distance = min(1, middle / (Look.size * 2.6))
            let amplitude = Look.size * Look.spread * exp(-middle / (Look.size * 1.5)) + 4
            let scattered = piece * .random(in: 0.45...0.8)
            pieces.append(Piece(
                side: side, near: from, far: from + piece,
                start: from + (piece - scattered) * .random(in: 0.2...0.8), length: scattered,
                off: amplitude * .random(in: 0.25...1) * (Bool.random() ? 1 : -1),
                width: [1.5, 1, hairline][Int.random(in: 0...2)], alpha: .random(in: 0.6...1),
                // From the cursor outward, both growing and snapping
                appears: 0.2 * pow(distance, 0.8) + .random(in: 0...0.05),
                snaps: 0.46 + 0.13 * distance + .random(in: 0...0.035)
            ))
            from += piece
            length *= Look.growth
        }
        return pieces
    }

    private func place(along: CGFloat, off: CGFloat) -> CGPoint {
        direction == .vertical ? CGPoint(x: off, y: along) : CGPoint(x: along, y: off)
    }

    private func snapped(_ piece: Piece, _ t: CGFloat) -> CGFloat { phase(t, piece.snaps, piece.snaps + 0.17, Ease.snap) }

    /// How far off the line a piece is: drifting a little further out until it snaps in.
    private func offset(_ piece: Piece, _ t: CGFloat) -> CGFloat {
        piece.off * (1 + 0.1 * phase(t, piece.appears + 0.1, piece.snaps)) * (1 - snapped(piece, t))
    }

    private func add(_ piece: Piece, to parent: CALayer) {
        /// Its two ends: the near one stays put while the far one shoots away from the cursor
        func ends(_ t: CGFloat) -> (near: CGFloat, far: CGFloat) {
            let grown = piece.start + piece.length * phase(t, piece.appears, piece.appears + 0.2, Ease.outExpo), k = snapped(piece, t)
            return (piece.start + (piece.near - piece.start) * k, grown + (piece.far - grown) * k)
        }
        func position(_ t: CGFloat) -> CGPoint {
            let (near, far) = ends(t)
            return place(along: piece.side * (near + far) / 2, off: offset(piece, t))
        }
        func size(_ t: CGFloat) -> CGSize {
            let (near, far) = ends(t), k = snapped(piece, t)
            // It lands with a brief thickening
            let hit = phase(t, piece.snaps + 0.12, piece.snaps + 0.16) * (1 - phase(t, piece.snaps + 0.17, min(end, piece.snaps + 0.27)))
            let width = piece.width + (1 - piece.width) * k + 0.8 * hit
            return direction == .vertical ? CGSize(width: width, height: far - near) : CGSize(width: far - near, height: width)
        }
        func opacity(_ t: CGFloat) -> CGFloat {
            t < piece.appears ? 0 : piece.alpha + (1 - piece.alpha) * snapped(piece, t)
        }
        let line = bar(size(end), opacity: opacity(end))
        if let color { line.backgroundColor = color }
        line.position = position(end)
        animate(line, "position") { NSValue(point: position($0)) }
        animate(line, "bounds.size") { NSValue(size: size($0)) }
        animate(line, "opacity") { opacity($0) }
        parent.addSublayer(line)
    }

    /// The distance on the far side of the piece, and a hairline toward the guide it belongs to.
    private func addLabel(_ piece: Piece, to parent: CALayer) {
        let side: CGFloat = piece.off < 0 ? -1 : 1
        let gap = direction == .vertical ? Look.labelGap.across : Look.labelGap.up
        let along = piece.side * (piece.start + piece.length / 2)
        let shown = { (t: CGFloat) in
            phase(t, piece.appears + 0.1, piece.appears + 0.22) * (1 - phase(self.snapped(piece, t), 0.75, 1))
        }
        var images: [Int: CGImage] = [:]
        let number = labelLayer(nil)
        number.opacity = 0
        animate(number, "position") { NSValue(point: self.place(along: along, off: self.offset(piece, $0) + side * gap)) }
        animate(number, "opacity") { shown($0) * 0.8 }
        step(number, "contents") { t in
            let value = Int(self.offset(piece, t).rounded())
            if let image = images[value] { return image }
            let image = self.label((side < 0 ? "\u{2212}" : "+") + String(abs(value)))
            images[value] = image
            return image as Any
        }
        parent.addSublayer(number)

        let leader = bar(.zero, opacity: 0)
        func middle(_ t: CGFloat) -> CGPoint { place(along: along, off: (offset(piece, t) - side) / 2) }
        func size(_ t: CGFloat) -> CGSize {
            let length = max(0, abs(offset(piece, t)) - 5)
            return direction == .vertical ? CGSize(width: length, height: hairline) : CGSize(width: hairline, height: length)
        }
        animate(leader, "position") { NSValue(point: middle($0)) }
        animate(leader, "bounds.size") { NSValue(size: size($0)) }
        animate(leader, "opacity") { shown($0) * 0.35 }
        parent.addSublayer(leader)
    }
}
