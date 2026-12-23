import CoreGraphics

/// Where `t` is between `from` and `to`, 0...1, shaped by `curve`.
public func phase(_ t: CGFloat, _ from: CGFloat, _ to: CGFloat, _ curve: (CGFloat) -> CGFloat = Ease.out) -> CGFloat {
    curve(min(1, max(0, (t - from) / (to - from))))
}

public enum Ease {
    public static func out(_ t: CGFloat) -> CGFloat { 1 - pow(1 - t, 3) }
    public static func inOut(_ t: CGFloat) -> CGFloat { t < 0.5 ? 2 * t * t : 1 - pow(2 - 2 * t, 2) / 2 }
    /// Slow, then all at once, then slow: things snapping into place.
    public static func snap(_ t: CGFloat) -> CGFloat { t < 0.5 ? 8 * pow(t, 4) : 1 - pow(2 - 2 * t, 4) / 2 }
    public static func outExpo(_ t: CGFloat) -> CGFloat { t >= 1 ? 1 : 1 - pow(2, -10 * t) }
}
