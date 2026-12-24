import AppKit
import SwiftUI
import QuartzCore

/// Thin NSView wrapper that hosts the SwiftUI hint bar (`HintBarGlassRoot`, Liquid Glass).
/// Handles frame positioning and slide animation; all rendering is in HintBarContent.swift.
package final class HintBarView: NSView {
    // MARK: - Public key identifiers

    package enum KeyID: Hashable, CaseIterable {
        case up, down, left, right, shift, esc, tab, space, zoom, text
    }

    package enum BarState {
        case expanded   // full text + keycaps (default, shown on launch)
        case collapsed  // keycaps only, two separate bars
    }

    // MARK: - State & hosting

    private let state = HintBarState()

    /// One SwiftUI view for both states: its GlassEffectContainer morphs the bar into two
    private var hostingView: NSHostingView<HintBarGlassRoot>?

    package private(set) var currentBarState: BarState = .expanded

    // MARK: - Animation

    private let barMargin: CGFloat = 24
    private let topMargin: CGFloat = 56
    private var isAtBottom = true
    private var isAnimating = false
    private var isAnimatingCollapse = false

    // MARK: - Adaptive appearance

    private var bottomIsLight = false
    private var topIsLight = false

    // MARK: - Init

    override package init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupHostingView()
    }

    package required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        setupHostingView()
    }

    private func setupHostingView() {
        let hosting = NSHostingView(rootView: HintBarGlassRoot(state: state))
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
        hostingView = hosting
    }

    // MARK: - Hit testing (pass all events through to the window)

    override package func hitTest(_ point: NSPoint) -> NSView? { nil }

    override package func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            applyAppearance(isLight: isAtBottom ? bottomIsLight : topIsLight)
        }
    }

    // MARK: - Public API: key press/release

    package func pressKey(_ key: KeyID) { state.pressedKeys.insert(key) }
    package func releaseKey(_ key: KeyID) { state.pressedKeys.remove(key) }

    // MARK: - Public API: zoom flash

    package func flashZoom(_ zoom: CGFloat) {
        state.flashZoom(zoom)
    }

    // MARK: - Public API: mode setting

    /// Call before `configure()`: the mode decides how wide the bar is, and `configure()` samples
    /// the screenshot behind that width.
    package func setMode(_ mode: HintBarMode) {
        state.mode = mode
    }

    // MARK: - Public API: bar state

    package func setBarState(_ newState: BarState) {
        guard newState != currentBarState else { return }
        currentBarState = newState
        state.isCollapsed = (newState == .collapsed)
    }

    // MARK: - Public API: collapse animation

    /// Animate from expanded to collapsed: the glass morphs from one bar into two.
    package func animateToCollapsed() {
        guard currentBarState == .expanded else { return }
        guard !isAnimatingCollapse else { return }
        isAnimatingCollapse = true

        // Accessibility: instant toggle if reduce motion is enabled
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            setBarState(.collapsed)
            isAnimatingCollapse = false
            return
        }

        currentBarState = .collapsed
        withAnimation(.bouncy(duration: 0.6)) {
            state.isCollapsed = true
        } completion: { [weak self] in
            self?.isAnimatingCollapse = false
        }
    }

    // MARK: - Launch entrance animation

    /// Animate the hint bar in with scale + slide up + fade.
    package func animateEntrance() {
        guard let layer = self.layer else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return }

        let scaleAnim = CABasicAnimation(keyPath: "transform")
        let cx = layer.bounds.width / 2
        let cy = layer.bounds.height / 2
        let s: CGFloat = 0.92
        var fromTransform = CATransform3DIdentity
        fromTransform = CATransform3DTranslate(fromTransform, cx, cy, 0)
        fromTransform = CATransform3DScale(fromTransform, s, s, 1)
        fromTransform = CATransform3DTranslate(fromTransform, -cx, -cy, 0)
        scaleAnim.fromValue = NSValue(caTransform3D: fromTransform)

        let slideAnim = CABasicAnimation(keyPath: "position.y")
        slideAnim.fromValue = layer.position.y - 15

        let fadeAnim = CABasicAnimation(keyPath: "opacity")
        fadeAnim.fromValue = 0

        let group = CAAnimationGroup()
        group.animations = [scaleAnim, slideAnim, fadeAnim]
        group.duration = DesignTokens.Animation.collapse
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
        group.isRemovedOnCompletion = true

        layer.add(group, forKey: "hintBarEntrance")
    }

    // MARK: - Position & animation

    /// Compute layout and set initial frame at bottom center.
    package func configure(screenWidth: CGFloat, screenHeight: CGFloat, screenshot: CGImage? = nil) {
        guard let hosting = hostingView else { return }
        let contentHeight: CGFloat = 48

        frame = NSRect(x: 0, y: barMargin, width: screenWidth, height: contentHeight)
        hosting.frame = bounds

        isAtBottom = true

        // Sample brightness at both bar positions
        if let image = screenshot {
            let contentSize = hosting.fittingSize
            let scale = CGFloat(image.width) / screenWidth
            let sampleW = contentSize.width * scale
            let sampleH = contentHeight * scale
            let sampleX = floor(CGFloat(image.width - Int(sampleW)) / 2)

            // Bottom position (CG coords: y increases downward, bottom of screen = large y)
            let bottomY = CGFloat(image.height) - (barMargin + contentHeight) * scale
            bottomIsLight = regionIsLight(image, x: sampleX, y: bottomY, w: sampleW, h: sampleH)

            // Top position (CG coords: top of screen = small y)
            let topY = topMargin * scale
            topIsLight = regionIsLight(image, x: sampleX, y: topY, w: sampleW, h: sampleH)
        }

        applyAppearance(isLight: bottomIsLight)
    }

    package func updatePosition(cursorY: CGFloat, screenHeight: CGFloat) {
        // Block position updates during collapse animation to prevent overlap
        guard !isAnimatingCollapse else { return }

        let viewH = bounds.height
        let nearBottom = cursorY < viewH + barMargin * 3
        let shouldBeAtTop = nearBottom

        if shouldBeAtTop && !isAtBottom { return }
        if !shouldBeAtTop && isAtBottom { return }
        guard !isAnimating else { return }

        let finalY: CGFloat
        if shouldBeAtTop {
            finalY = screenHeight - viewH - topMargin
            isAtBottom = false
            applyAppearance(isLight: topIsLight)
        } else {
            finalY = barMargin
            isAtBottom = true
            applyAppearance(isLight: bottomIsLight)
        }
        animateSlide(to: finalY, screenHeight: screenHeight, exitDown: shouldBeAtTop)
    }

    // MARK: - Adaptive appearance

    private func applyAppearance(isLight: Bool) {
        state.isOnLightBackground = isLight
        // The glass adapts by itself; the appearance picks its light or dark material
        hostingView?.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
    }

    // MARK: - Brightness sampling

    private func regionIsLight(_ image: CGImage, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> Bool {
        let rect = CGRect(
            x: max(0, x), y: max(0, y),
            width: min(w, CGFloat(image.width) - max(0, x)),
            height: min(h, CGFloat(image.height) - max(0, y))
        )
        guard rect.width > 0, rect.height > 0,
              let cropped = image.cropping(to: rect) else { return false }

        // Downsample to small size for fast averaging
        let sw = min(cropped.width, 64)
        let sh = min(cropped.height, 16)
        guard let ctx = CGContext(
            data: nil, width: sw, height: sh,
            bitsPerComponent: 8, bytesPerRow: sw * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }

        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: sw, height: sh))
        guard let data = ctx.data else { return false }

        let ptr = data.bindMemory(to: UInt8.self, capacity: sw * sh * 4)
        var total: Double = 0
        let count = sw * sh
        for i in 0..<count {
            let r = Double(ptr[i * 4]) / 255.0
            let g = Double(ptr[i * 4 + 1]) / 255.0
            let b = Double(ptr[i * 4 + 2]) / 255.0
            total += 0.299 * r + 0.587 * g + 0.114 * b
        }
        return (total / Double(count)) > 0.5
    }

    // MARK: - Slide animation

    private func animateSlide(to finalY: CGFloat, screenHeight: CGFloat, exitDown: Bool) {
        guard let layer = self.layer else {
            frame.origin.y = finalY
            return
        }

        let viewH = bounds.height
        isAnimating = true
        let currentPos = layer.position.y
        let offscreenExit = exitDown ? -viewH : screenHeight + viewH
        let offscreenEntry = exitDown ? screenHeight + viewH : -viewH

        let anim = CAKeyframeAnimation(keyPath: "position.y")
        anim.values = [currentPos, offscreenExit, offscreenEntry, finalY]
        anim.keyTimes = [0, 0.3, 0.3001, 1]
        anim.timingFunctions = [
            CAMediaTimingFunction(name: .easeIn),
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
        ]
        anim.duration = DesignTokens.Animation.slow
        anim.isRemovedOnCompletion = true

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            self?.isAnimating = false
        }
        frame.origin.y = finalY
        layer.add(anim, forKey: "hintBarSlide")
        CATransaction.commit()
    }
}
