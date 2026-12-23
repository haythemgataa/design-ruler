import QuartzCore

/// Measure's launch: one tick grows at the cursor and unrolls into a scale on each axis, as if engraved
/// around the loupe's barrel (the ticks bunch up toward its ends). The barrel rolls to rest, then the
/// ends of the scale slide onto the edges found around the cursor, where the crosshair's arms meet them.
package final class BarrelLaunch: LaunchAnimation {
    /// Distance from the cursor to the edge on each side. The labels at the ends of the scale say it too.
    package struct Reach {
        let left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat
        package init(left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat) {
            (self.left, self.right, self.top, self.bottom) = (left, right, top, bottom)
        }
    }

    private enum Look {
        static let radius: (across: CGFloat, up: CGFloat) = (140, 101)  // of the barrel, on each axis
        static let quarter = 6             // ticks from the middle of the scale to its end
        static let roll: CGFloat = 4       // ticks the barrel turns before it rests
        static let tick: (minor: CGFloat, major: CGFloat) = (8, 14)
        static let width: (minor: CGFloat, major: CGFloat) = (1, 1.5)
        static let majorEvery = 3
        static let stagger: CGFloat = 0.07 // the vertical scale starts this much later
        static let labelGap: (across: CGFloat, up: CGFloat) = (16, 12)
    }

    private let reach: Reach

    package init(cursor: CGPoint, scale: CGFloat, reach: Reach) {
        self.reach = reach
        super.init(cursor: cursor, scale: scale)
    }

    override var reveal: (from: CGFloat, to: CGFloat) { (0.5, 0.86) }

    override func build() {
        addScale(vertical: false, ends: (reach.left, reach.right))
        addScale(vertical: true, ends: (reach.bottom, reach.top))
    }

    private func addScale(vertical: Bool, ends: (low: CGFloat, high: CGFloat)) {
        let d = vertical ? Look.stagger : 0
        let radius = vertical ? Look.radius.up : Look.radius.across
        let open = { (t: CGFloat) in phase(t, d + 0.08, d + 0.5, Ease.outExpo) }
        let slide = { (t: CGFloat) in phase(t, 0.54 + d, 0.86 + d, Ease.inOut) }
        /// Half the scale's length on the low or high side
        let length = { (t: CGFloat, high: Bool) in radius + ((high ? ends.high : ends.low) - radius) * slide(t) }
        let place = { (along: CGFloat) in vertical ? CGPoint(x: 0, y: along) : CGPoint(x: along, y: 0) }

        for i in -2 * Look.quarter...2 * Look.quarter {
            let isMajor = i % Look.majorEvery == 0
            let height = isMajor ? Look.tick.major : Look.tick.minor
            let width = isMajor ? Look.width.major : Look.width.minor
            /// The tick's angle around the barrel: a quarter turn puts it at the scale's end, more hides it
            let angle = { (t: CGFloat) in
                let rolled = CGFloat(i) - Look.roll * (1 - phase(t, d + 0.1, d + 0.62))
                return rolled * .pi / 2 / CGFloat(Look.quarter) * open(t)
            }
            let position = { (t: CGFloat) -> NSValue in
                let u = sin(min(.pi / 2, max(-.pi / 2, angle(t))))
                return NSValue(point: place(u * length(t, u > 0)))
            }
            let opacity = { (t: CGFloat) -> CGFloat in
                let a = angle(t), u = abs(sin(a)), out = slide(t)
                // Behind the barrel, cleared away from the middle as the ends slide out, or on the
                // other scale's middle tick
                if abs(a) > .pi / 2 + 0.001 || (out > 0 && u < out - 0.001) || (vertical && u < 0.12) { return 0 }
                return (0.55 + 0.45 * cos(a)) * (1 - phase(t, 0.86, 1))
            }
            let tick = bar(vertical ? CGSize(width: height, height: width) : CGSize(width: width, height: height), opacity: 0)
            tick.position = position(1).pointValue
            animate(tick, "position") { position($0) }
            animate(tick, "opacity") { opacity($0) }
            animate(tick, vertical ? "transform.scale.x" : "transform.scale.y") { phase($0, d, d + 0.12) }
            root.addSublayer(tick)
        }

        for high in [false, true] {
            let layer = labelLayer(label(String(Int(high ? ends.high : ends.low))))
            let gap = vertical ? Look.labelGap.up : Look.labelGap.across
            let position = { (t: CGFloat) in place((length(t, high) + gap) * (high ? 1 : -1)) }
            layer.position = position(1)
            layer.opacity = 0
            animate(layer, "position") { NSValue(point: position($0)) }
            animate(layer, "opacity") { open($0) * (1 - phase($0, 0.6, 0.8)) * 0.75 }
            root.addSublayer(layer)
        }
    }
}
