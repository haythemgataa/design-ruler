import AppKit
import QuartzCore

/// A tool's launch animation: a small drawing around the cursor that puts together the tool's own
/// instrument, then hands over to it. Every tool has its own (`BarrelLaunch`, `SnapLaunch`); they share
/// the duration, the thin white lines and the tiny labels, so they read as one family. A subclass adds
/// its layers in `build` and says when the tool's live drawing takes over.
///
/// Core Animation only: `build` bakes every curve into keyframes, and the render server plays them.
/// Nothing runs on the main thread per frame except following the mouse.
package class LaunchAnimation {
    /// The live drawing (crosshair, guide pill) should come in now, over `duration`. 0 means at once.
    package var onReveal: ((_ duration: CFTimeInterval) -> Void)?
    /// It's over: the tool draws everything itself from here.
    package var onFinish: (() -> Void)?

    /// Zero-sized, at the cursor; a subclass draws around its origin, y up. It inverts what's under
    /// it, as one drawing: lines that cross in it don't cancel out.
    let root = CALayer()
    let scale: CGFloat
    /// Thinnest line the screen can draw.
    var hairline: CGFloat { 1 / max(scale, 1) }

    private let origin: CGPoint
    private var isRunning = false
    private var isRevealed = false
    private var revealWorkItem: DispatchWorkItem?

    /// Moving further than this from where it started finishes the launch. Less is a hand settling on
    /// the mouse after a keyboard shortcut.
    private static let slack: CGFloat = 24

    init(cursor: CGPoint, scale: CGFloat) {
        origin = cursor
        self.scale = scale
    }

    // MARK: - For subclasses

    /// Progress (0...1 of the launch duration) at which the live drawing comes in, and when it's there.
    var reveal: (from: CGFloat, to: CGFloat) { fatalError("Subclasses must override reveal") }
    /// Progress at which the animation has nothing left to show.
    var end: CGFloat { 1 }
    /// Add layers and animations to `root`. Runs inside the launch's transaction.
    func build() { fatalError("Subclasses must override build()") }

    /// Animate `keyPath` through `value` at every 60th of a second from the start to `end`. The layer's
    /// own value should be the final one, so nothing jumps when the animation is removed.
    func animate(_ layer: CALayer, _ keyPath: String, _ value: (CGFloat) -> Any) {
        let steps = max(2, Int((length * 60).rounded()))
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = (0...steps).map { value(end * CGFloat($0) / CGFloat(steps)) }
        animation.duration = length
        animation.calculationMode = .linear
        layer.add(animation, forKey: keyPath)
    }

    /// Like `animate`, for values that can't be blended (images).
    func step(_ layer: CALayer, _ keyPath: String, _ value: (CGFloat) -> Any) {
        let steps = max(2, Int((length * 60).rounded()))
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = (0..<steps).map { value(end * CGFloat($0) / CGFloat(steps)) }
        animation.duration = length
        animation.calculationMode = .discrete
        layer.add(animation, forKey: keyPath)
    }

    private var length: CFTimeInterval { DesignTokens.Animation.launch * Double(end) }

    // MARK: - Running

    package func start(in parent: CALayer) {
        isRunning = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Set before any animation is added: it only waits for the ones added after it
        CATransaction.setCompletionBlock { [weak self] in self?.finish(fades: false) }
        root.position = origin
        root.compositingFilter = BlendMode.difference
        build()
        parent.insertSublayer(root, at: 0)  // under the pills
        CATransaction.commit()

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.reveal(over: DesignTokens.Animation.launch * Double(self.reveal.to - self.reveal.from))
        }
        revealWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + DesignTokens.Animation.launch * Double(reveal.from), execute: item)
    }

    /// Follow the cursor, or finish if the user has clearly moved on.
    package func cursorMoved(to point: CGPoint) {
        guard isRunning else { return }
        if hypot(point.x - origin.x, point.y - origin.y) > Self.slack {
            finish(fades: true)
        } else {
            CATransaction.instant { root.position = point }
        }
    }

    /// Hand over to the live drawing right away (a real move, a click, a key press).
    package func finish() { finish(fades: true) }

    /// Remove it without handing over (exit, the cursor left for another screen).
    package func cancel() {
        onReveal = nil
        onFinish = nil
        finish(fades: false)
    }

    private func reveal(over duration: CFTimeInterval) {
        guard !isRevealed else { return }
        isRevealed = true
        revealWorkItem?.cancel()
        onReveal?(duration)
    }

    private func finish(fades: Bool) {
        guard isRunning else { return }
        isRunning = false
        let root = root
        if fades {
            CATransaction.begin()
            CATransaction.setAnimationDuration(DesignTokens.Animation.fast)
            CATransaction.setCompletionBlock { root.removeFromSuperlayer() }
            root.opacity = 0
            CATransaction.commit()
        } else {
            CATransaction.instant { root.removeFromSuperlayer() }
        }
        reveal(over: 0)
        onFinish?()
    }
}

// MARK: - Drawing

extension LaunchAnimation {
    /// A white bar with its middle at the layer's position.
    func bar(_ size: CGSize, opacity: CGFloat = 1) -> CALayer {
        let layer = CALayer()
        layer.backgroundColor = CGColor(gray: 1, alpha: 1)
        layer.bounds.size = size
        layer.opacity = Float(opacity)
        layer.contentsScale = scale
        return layer
    }

    /// A tiny label, as an image: a text layer can't count while it moves.
    func label(_ text: String) -> CGImage? {
        let string = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 8, weight: .medium), .foregroundColor: NSColor.white,
        ])
        let size = LaunchAnimation.labelSize
        guard let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let measured = string.size()
        string.draw(at: CGPoint(x: (size.width - measured.width) / 2, y: (size.height - measured.height) / 2))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// Holds any label; the text is centered in it.
    static var labelSize: CGSize { CGSize(width: 32, height: 12) }

    func labelLayer(_ image: CGImage?) -> CALayer {
        let layer = CALayer()
        layer.bounds.size = Self.labelSize
        layer.contentsScale = scale
        layer.contents = image
        return layer
    }
}

/// Where `t` is between `from` and `to`, 0...1, shaped by `curve`.
func phase(_ t: CGFloat, _ from: CGFloat, _ to: CGFloat, _ curve: (CGFloat) -> CGFloat = Ease.out) -> CGFloat {
    curve(min(1, max(0, (t - from) / (to - from))))
}

enum Ease {
    static func out(_ t: CGFloat) -> CGFloat { 1 - pow(1 - t, 3) }
    static func inOut(_ t: CGFloat) -> CGFloat { t < 0.5 ? 2 * t * t : 1 - pow(2 - 2 * t, 2) / 2 }
    /// Slow, then all at once, then slow: things snapping into place.
    static func snap(_ t: CGFloat) -> CGFloat { t < 0.5 ? 8 * pow(t, 4) : 1 - pow(2 - 2 * t, 4) / 2 }
    static func outExpo(_ t: CGFloat) -> CGFloat { t >= 1 ? 1 : 1 - pow(2, -10 * t) }
}
