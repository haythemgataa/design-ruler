import AppKit
import QuartzCore

/// Measure's launch: one tick grows at the cursor and unrolls into a scale on each axis, as if engraved
/// around the loupe's barrel (the ticks bunch up toward its ends). The barrel rolls to rest, then the
/// ends of the scale slide onto the edges found around the cursor, where the crosshair's arms meet them.
package final class BarrelLaunch: LaunchAnimation {
    /// Distance from the cursor to the edge on each side. The labels at the ends of the scale say it too.
    package struct Reach: Equatable {
        let left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat
        package init(left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat) {
            (self.left, self.right, self.top, self.bottom) = (left, right, top, bottom)
        }
    }

    private enum Look {
        static let radius: (across: CGFloat, up: CGFloat) = (140, 101)  // of the barrel, on each axis
        static let tick: (minor: CGFloat, major: CGFloat) = (8, 14)
        static let width: (minor: CGFloat, major: CGFloat) = (1, 1.5)
        static let stagger: CGFloat = 0.07 // the vertical scale starts this much later
        static let labelGap: (across: CGFloat, up: CGFloat) = (16, 12)
    }

    private var reach: Reach

    package init(cursor: CGPoint, scale: CGFloat, reach: Reach) {
        self.reach = reach
        super.init(cursor: cursor, scale: scale)
    }

    /// The edges are somewhere else now (text was found, and the lines pass through it): land on
    /// them instead. Until its ends start to slide the scale looks the same wherever it is going,
    /// so it can change course unseen; after that it stays on its way, and fades out as it was.
    package func retarget(_ reach: Reach) {
        guard reach != self.reach, progress < BarrelScale.slideStart else { return }
        self.reach = reach
        rebuild()
    }

    override var reveal: (from: CGFloat, to: CGFloat) { BarrelScale.reveal }

    override func build() {
        add(BarrelScale(radius: Look.radius.across, low: reach.left, high: reach.right), vertical: false)
        add(BarrelScale(radius: Look.radius.up, low: reach.bottom, high: reach.top, delay: Look.stagger, skipsCenter: true), vertical: true)
    }

    private func add(_ barrel: BarrelScale, vertical: Bool) {
        let place = { (along: CGFloat) in vertical ? CGPoint(x: 0, y: along) : CGPoint(x: along, y: 0) }

        for i in BarrelScale.ticks {
            let isMajor = BarrelScale.isMajor(i)
            let height = isMajor ? Look.tick.major : Look.tick.minor
            let width = isMajor ? Look.width.major : Look.width.minor
            let tick = bar(vertical ? CGSize(width: height, height: width) : CGSize(width: width, height: height), opacity: 0)
            tick.position = place(barrel.position(of: i, at: 1))
            animate(tick, "position") { NSValue(point: place(barrel.position(of: i, at: $0))) }
            animate(tick, "opacity") { barrel.strength(of: i, at: $0) }
            animate(tick, vertical ? "transform.scale.x" : "transform.scale.y") { barrel.growth(at: $0) }
            root.addSublayer(tick)
        }

        for high in [false, true] {
            let layer = labelLayer(label(String(Int(high ? barrel.high : barrel.low))))
            let gap = vertical ? Look.labelGap.up : Look.labelGap.across
            let position = { (t: CGFloat) in place((barrel.length(high: high, at: t) + gap) * (high ? 1 : -1)) }
            layer.position = position(1)
            layer.opacity = 0
            animate(layer, "position") { NSValue(point: position($0)) }
            animate(layer, "opacity") { barrel.opening(at: $0) * (1 - phase($0, 0.6, 0.8)) * 0.75 }
            root.addSublayer(layer)
        }
    }
}

/// A scale engraved around a barrel seen from the side, over the launch's progress (0...1): it unrolls
/// from its middle, rolls to rest, then its ends slide to `low` and `high` and the rest clears away.
public struct BarrelScale {
    /// When what it measures should grow in to meet the ends.
    public static let reveal: (from: CGFloat, to: CGFloat) = (0.5, 0.86)

    private static let quarter = 6             // ticks from the middle to the end: a quarter turn
    private static let roll: CGFloat = 4       // ticks the barrel turns before it rests
    public static let ticks = -2 * quarter...2 * quarter
    public static func isMajor(_ i: Int) -> Bool { i % 3 == 0 }

    let radius: CGFloat, low: CGFloat, high: CGFloat, delay: CGFloat, skipsCenter: Bool

    /// `low` and `high` are where the ends slide to, from the middle. `skipsCenter` leaves out ticks
    /// near the middle, where another scale crosses.
    public init(radius: CGFloat, low: CGFloat, high: CGFloat, delay: CGFloat = 0, skipsCenter: Bool = false) {
        (self.radius, self.low, self.high, self.delay, self.skipsCenter) = (radius, low, high, delay, skipsCenter)
    }

    /// The first tick's height, 0...1.
    public func growth(at t: CGFloat) -> CGFloat { phase(t, delay, delay + 0.12) }
    func opening(at t: CGFloat) -> CGFloat { phase(t, delay + 0.08, delay + 0.5, Ease.outExpo) }
    /// When the ends of a scale with no delay start to slide. Nothing before shows where they are going.
    static let slideStart: CGFloat = 0.54
    private func slide(at t: CGFloat) -> CGFloat { phase(t, Self.slideStart + delay, 0.86 + delay, Ease.inOut) }

    /// Half the scale's length, on the low or the high side.
    func length(high isHigh: Bool, at t: CGFloat) -> CGFloat {
        radius + ((isHigh ? high : low) - radius) * slide(at: t)
    }

    /// The tick's angle around the barrel: a quarter turn puts it at the scale's end, more hides it.
    private func angle(of i: Int, at t: CGFloat) -> CGFloat {
        let rolled = CGFloat(i) - Self.roll * (1 - phase(t, delay + 0.1, delay + 0.62))
        return rolled * .pi / 2 / CGFloat(Self.quarter) * opening(at: t)
    }

    /// Where the tick is along the scale, from its middle.
    public func position(of i: Int, at t: CGFloat) -> CGFloat {
        let u = sin(min(.pi / 2, max(-.pi / 2, angle(of: i, at: t))))
        return u * length(high: u > 0, at: t)
    }

    /// How strongly the tick shows, 0...1.
    public func strength(of i: Int, at t: CGFloat) -> CGFloat {
        let angle = angle(of: i, at: t), u = abs(sin(angle)), cleared = slide(at: t)
        // Behind the barrel, cleared away from the middle as the ends slide out, or on the other scale
        if abs(angle) > .pi / 2 + 0.001 || (cleared > 0 && u < cleared - 0.001) || (skipsCenter && u < 0.12) { return 0 }
        return (0.55 + 0.45 * cos(angle)) * (1 - phase(t, 0.86, 1))
    }
}
