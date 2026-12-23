import AppKit
import QuartzCore

extension CATransaction {
    /// Execute a block with all implicit animations disabled.
    package static func instant(_ body: () -> Void) {
        begin()
        setDisableActions(true)
        body()
        commit()
    }

    /// Execute a block with explicit animation duration and optional timing function.
    /// Defaults to easeOut timing when no timing function is provided.
    package static func animated(duration: CFTimeInterval, timing: CAMediaTimingFunctionName = .easeOut, _ body: () -> Void) {
        begin()
        setAnimationDuration(duration)
        setAnimationTimingFunction(CAMediaTimingFunction(name: timing))
        body()
        commit()
    }
}

extension CAShapeLayer {
    private static let pathAnimation = "setPath"

    /// Set the path, morphing to it from what's on screen: Core Animation doesn't animate `path` by
    /// itself, not even inside `CATransaction.animated`. Both paths need the same elements.
    /// Without a duration, or with Reduce Motion, it changes at once and any running morph stops.
    package func setPath(_ newPath: CGPath?, duration: CFTimeInterval? = nil, timing: CAMediaTimingFunctionName = .easeOut) {
        let isMorphing = animation(forKey: Self.pathAnimation) != nil
        let old = isMorphing ? presentation()?.path ?? path : path
        CATransaction.instant { path = newPath }
        if isMorphing { removeAnimation(forKey: Self.pathAnimation) }
        guard let duration, duration > 0, let old, let newPath,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let animation = CABasicAnimation(keyPath: "path")
        animation.fromValue = old
        animation.toValue = newPath
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: timing)
        add(animation, forKey: Self.pathAnimation)
    }
}
